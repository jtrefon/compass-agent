import Darwin
import Foundation

/// Point-in-time memory reading injected into the governor so tests are deterministic.
struct MemorySnapshot: Sendable, Equatable {
    let physicalBytes: Int64
    let availableBytes: Int64
    let currentRSSBytes: Int64
}

protocol MemoryProbing: Sendable {
    func snapshot() -> MemorySnapshot
    func currentRSSBytes() -> Int64
}

/// Load policy: a model may load only when weights + KV headroom fit inside a fraction of physical RAM,
/// and generation aborts before process RSS reaches its ceiling.
struct ResourceBudget: Sendable, Equatable {
    var modelLoadFraction: Double
    var kvHeadroomBytes: Int64
    var rssCeilingFraction: Double

    init(
        modelLoadFraction: Double = 0.5,
        kvHeadroomBytes: Int64 = 1_500_000_000,
        rssCeilingFraction: Double = 0.75
    ) {
        self.modelLoadFraction = modelLoadFraction
        self.kvHeadroomBytes = kvHeadroomBytes
        self.rssCeilingFraction = rssCeilingFraction
    }
}

enum ResourceError: Error, LocalizedError, Equatable, Sendable {
    case insufficientHeadroom(requestedBytes: Int64, budgetBytes: Int64)
    case rssCeilingExceeded(rssBytes: Int64, ceilingBytes: Int64)

    var errorDescription: String? {
        switch self {
        case let .insufficientHeadroom(requested, budget):
            "Not enough memory headroom to load this model safely: "
                + "needs \(Self.megabytes(requested)) MB, budget allows \(Self.megabytes(budget)) MB. "
                + "Close memory-heavy apps or choose a smaller model."
        case let .rssCeilingExceeded(rss, ceiling):
            "Generation stopped: process memory \(Self.megabytes(rss)) MB exceeded the "
                + "\(Self.megabytes(ceiling)) MB ceiling."
        }
    }

    private static func megabytes(_ bytes: Int64) -> Int64 {
        bytes / 1_000_000
    }
}

/// Owns load authorization, RSS ceiling checks, and the single-inference slot (FIFO).
actor ResourceGovernor {
    private let probe: any MemoryProbing
    private let budget: ResourceBudget
    private var slotBusy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    var waitingCount: Int { waiters.count }

    init(probe: any MemoryProbing, budget: ResourceBudget = ResourceBudget()) {
        self.probe = probe
        self.budget = budget
    }

    func authorizeLoad(weightsBytes: Int64) throws {
        let budgetBytes = Int64(Double(probe.snapshot().physicalBytes) * budget.modelLoadFraction)
        let requestedBytes = weightsBytes + budget.kvHeadroomBytes
        guard requestedBytes <= budgetBytes else {
            throw ResourceError.insufficientHeadroom(requestedBytes: requestedBytes, budgetBytes: budgetBytes)
        }
    }

    func currentRSSBytes() -> Int64 {
        probe.currentRSSBytes()
    }

    func rssCeilingBytes() -> Int64 {
        Int64(Double(probe.snapshot().physicalBytes) * budget.rssCeilingFraction)
    }

    func checkRSS() throws {
        let rss = probe.currentRSSBytes()
        let ceiling = rssCeilingBytes()
        guard rss <= ceiling else {
            throw ResourceError.rssCeilingExceeded(rssBytes: rss, ceilingBytes: ceiling)
        }
    }

    func acquireInferenceSlot() async {
        if !slotBusy {
            slotBusy = true
            return
        }
        await withCheckedContinuation { waiter in
            waiters.append(waiter)
        }
    }

    func releaseInferenceSlot() {
        if waitingCount == 0 {
            slotBusy = false
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }
}

/// Real memory probe: physical RAM, reclaimable host memory, and this process's physical footprint.
struct SystemMemoryProbe: MemoryProbing {
    func snapshot() -> MemorySnapshot {
        MemorySnapshot(
            physicalBytes: Int64(ProcessInfo.processInfo.physicalMemory),
            availableBytes: Self.availableBytes(),
            currentRSSBytes: currentRSSBytes()
        )
    }

    func currentRSSBytes() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Int64(info.phys_footprint)
    }

    private static func availableBytes() -> Int64 {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let pageSize = Int64(getpagesize())
        let pages = Int64(stats.free_count) + Int64(stats.inactive_count) + Int64(stats.speculative_count)
        return max(0, pages * pageSize)
    }
}
