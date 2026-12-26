@testable import CompassAgent
import Foundation
import Synchronization

/// Thread-safe mutable memory probe for governor and provider tests.
final class MutableProbe: MemoryProbing, Sendable {
    struct State: Sendable {
        var physicalBytes: Int64
        var availableBytes: Int64
        var rssBytes: Int64
    }

    private let state: Mutex<State>

    init(physicalBytes: Int64, availableBytes: Int64 = 0, rssBytes: Int64 = 0) {
        self.state = Mutex(State(physicalBytes: physicalBytes, availableBytes: availableBytes, rssBytes: rssBytes))
    }

    func snapshot() -> MemorySnapshot {
        state.withLock { MemorySnapshot(physicalBytes: $0.physicalBytes, availableBytes: $0.availableBytes, currentRSSBytes: $0.rssBytes) }
    }

    func currentRSSBytes() -> Int64 {
        state.withLock { $0.rssBytes }
    }

    func setRSS(_ bytes: Int64) {
        state.withLock { $0.rssBytes = bytes }
    }
}

/// Thread-safe ordered event recorder for concurrency assertions.
final class EventRecorder: Sendable {
    private let events = Mutex<[String]>([])

    func append(_ event: String) {
        events.withLock { $0.append(event) }
    }

    var values: [String] {
        events.withLock { $0 }
    }
}

/// Polls an async condition until it is true or the timeout elapses.
func waitUntil(
    timeout: Duration = .seconds(2),
    interval: Duration = .milliseconds(5),
    _ condition: @Sendable () async -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: interval)
    }
    return await condition()
}

/// A tiny model spec whose minimum file sizes are small enough for temp-directory fixtures.
func makeTinyModelSpec(storageName: String = "org_tiny") -> ModelSpec {
    ModelSpec(
        id: "org/tiny",
        storageName: storageName,
        displayName: "Tiny Test Model",
        contextLength: 4096,
        toolCallFormat: .qwen35,
        requiredFiles: [
            .init(name: "config.json", minimumBytes: 4),
            .init(name: "tokenizer.json", minimumBytes: 4),
            .init(name: "weights.safetensors", minimumBytes: 16)
        ]
    )
}

/// Creates an installed ModelStore in a temporary directory using a spec with small file floors.
func makeInstalledStore(
    spec: ModelSpec = makeTinyModelSpec(),
    fileContents: [String: Data]? = nil
) throws -> (store: ModelStore, directory: URL) {
    let base = FileManager.default.temporaryDirectory
        .appendingPathComponent("compass-agent-store-\(UUID().uuidString)", isDirectory: true)
    let directory = base.appendingPathComponent(spec.storageName, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let defaults: [String: Data] = [
        "config.json": Data("{\"ok\":1}".utf8),
        "tokenizer.json": Data("tok!".utf8),
        "weights.safetensors": Data(repeating: 1, count: 64)
    ]
    let contents = fileContents ?? defaults
    for file in spec.requiredFiles {
        guard let data = contents[file.name] else { continue }
        try data.write(to: directory.appendingPathComponent(file.name))
    }
    let store = ModelStore(spec: spec, baseDirectory: base, downloader: NoopModelFileDownloader())
    return (store, directory)
}

/// Downloader that fails a test if it is ever asked to download.
struct NoopModelFileDownloader: ModelFileDownloading {
    struct UnexpectedDownload: Error {}

    func download(
        from url: URL,
        to destination: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> Int64 {
        throw UnexpectedDownload()
    }
}

/// Deterministic gate for concurrency tests: waiters suspend until `open()` is called.
actor TestGate {
    private var open = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if open { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        open = true
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume() }
    }
}

@MainActor
func waitFor(timeout: Duration = .seconds(5), _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}
