@testable import CompassAgent
import Foundation
import Synchronization
import Testing

private actor FakeFileDownloader: ModelFileDownloading {
    struct Request: Sendable, Equatable {
        let url: URL
    }

    private(set) var requests: [Request] = []
    private let payloads: [String: Data]
    private var truncateOnce: Set<String>
    private let alwaysTruncate: Set<String>

    init(payloads: [String: Data], truncateOnce: Set<String> = [], alwaysTruncate: Set<String> = []) {
        self.payloads = payloads
        self.truncateOnce = truncateOnce
        self.alwaysTruncate = alwaysTruncate
    }

    func download(
        from url: URL,
        to destination: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> Int64 {
        requests.append(Request(url: url))
        onProgress(0.25)
        let name = url.lastPathComponent
        var data = payloads[name] ?? Data()
        if alwaysTruncate.contains(name) {
            data = data.dropLast(1)
        } else if truncateOnce.contains(name) {
            truncateOnce.remove(name)
            data = data.dropLast(1)
        }
        try data.write(to: destination)
        onProgress(1.0)
        return Int64(data.count)
    }
}

private final class ProgressRecorder: Sendable {
    private let events = Mutex<[ModelFileProgress]>([])

    func append(_ event: ModelFileProgress) {
        events.withLock { $0.append(event) }
    }

    var values: [ModelFileProgress] {
        events.withLock { $0 }
    }
}

@Suite("ModelStore")
struct ModelStoreTests {
    private func payloads(for spec: ModelSpec) -> [String: Data] {
        var result: [String: Data] = [:]
        for file in spec.requiredFiles {
            result[file.name] = Data(repeating: 7, count: Int(file.minimumBytes))
        }
        return result
    }

    // spec: SPEC-006-AC1
    @Test("default catalog spec is pinned and validated")
    func defaultCatalogSpec() {
        let spec = ModelCatalog.default
        #expect(spec.id == "mlx-community/Qwen3.5-4B-MLX-4bit")
        #expect(spec.storageName == "mlx-community_Qwen3.5-4B-MLX-4bit")
        #expect(spec.displayName == "Qwen3.5 4B")
        #expect(spec.contextLength == 32768)
        #expect(spec.toolCallFormat == .qwen35)

        let names = spec.requiredFiles.map(\.name)
        let requiredNames = [
            "config.json", "tokenizer.json", "tokenizer_config.json", "chat_template.jinja",
            "model.safetensors", "model.safetensors.index.json"
        ]
        for required in requiredNames {
            #expect(names.contains(required))
        }
        let weights = spec.requiredFiles.first { $0.name == "model.safetensors" }
        #expect((weights?.minimumBytes ?? 0) > 1_000_000_000)
        #expect(ModelCatalog.modelsDirectory().path.hasSuffix("Compass Agent/models"))
    }

    // spec: SPEC-006-AC1
    @Test("empty directory reports every required file as missing")
    func missingFilesReported() {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-store-\(UUID().uuidString)", isDirectory: true)
        let spec = makeTinyModelSpec()
        let store = ModelStore(spec: spec, baseDirectory: base, downloader: NoopModelFileDownloader())
        let state = store.state()
        #expect(!state.isInstalled)
        #expect(state.missingFiles == spec.requiredFiles.map(\.name))
        #expect(state.weightsBytes == 0)
    }

    // spec: SPEC-006-AC2
    @Test("missing files download into the model directory with progress")
    func downloadsMissingFiles() async throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-store-\(UUID().uuidString)", isDirectory: true)
        let spec = makeTinyModelSpec()
        let downloader = FakeFileDownloader(payloads: payloads(for: spec))
        let store = ModelStore(spec: spec, baseDirectory: base, downloader: downloader)
        let recorder = ProgressRecorder()

        let state = try await store.ensureAvailable { event in recorder.append(event) }

        #expect(state.isInstalled)
        #expect(state.missingFiles.isEmpty)
        #expect(state.weightsBytes == 16)
        let requests = await downloader.requests
        #expect(requests.count == 3)
        #expect(requests.first?.url.absoluteString == "https://huggingface.co/org/tiny/resolve/main/config.json")
        for file in spec.requiredFiles {
            #expect(FileManager.default.fileExists(atPath: store.directory.appendingPathComponent(file.name).path))
        }
        let events = recorder.values
        #expect(events.contains { $0.file == "config.json" })
        #expect(events.last?.completedFiles == 3)
        #expect(events.last?.totalFiles == 3)
        #expect(events.last?.fileFraction == 1.0)
    }

    // spec: SPEC-006-AC3
    @Test("complete cache loads offline without touching the downloader")
    func cachedModelIsOffline() async throws {
        let (store, _) = try makeInstalledStore()
        #expect(store.state().isInstalled)

        let state = try await store.ensureAvailable()

        #expect(state.isInstalled)
        #expect(state.weightsBytes == 64)
    }

    // spec: SPEC-006-AC3
    @Test("truncated file is re-fetched once, persistent corruption surfaces an error")
    func corruptFileRefetch() async throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-store-\(UUID().uuidString)", isDirectory: true)
        let spec = makeTinyModelSpec()
        let healthy = payloads(for: spec)
        let flaky = FakeFileDownloader(payloads: healthy, truncateOnce: ["weights.safetensors"])
        let flakyStore = ModelStore(spec: spec, baseDirectory: base, downloader: flaky)

        let recovered = try await flakyStore.ensureAvailable()
        #expect(recovered.isInstalled)
        let flakyRequests = await flaky.requests.filter { $0.url.lastPathComponent == "weights.safetensors" }
        #expect(flakyRequests.count == 2)

        let base2 = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-store-\(UUID().uuidString)", isDirectory: true)
        let broken = FakeFileDownloader(payloads: healthy, alwaysTruncate: ["weights.safetensors"])
        let brokenStore = ModelStore(spec: spec, baseDirectory: base2, downloader: broken)
        do {
            _ = try await brokenStore.ensureAvailable()
            Issue.record("expected invalidFile error")
        } catch let error as ModelDownloadError {
            #expect(error == .invalidFile(file: "weights.safetensors", minimumBytes: 16, actualBytes: 15))
            #expect(error.errorDescription?.contains("weights.safetensors") == true)
        }
        #expect(!brokenStore.state().isInstalled)
    }

    // spec: SPEC-006-AC4
    @Test("all model storage stays under the configured base directory")
    func storageStaysInBaseDirectory() async throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-store-\(UUID().uuidString)", isDirectory: true)
        let spec = makeTinyModelSpec()
        let downloader = FakeFileDownloader(payloads: payloads(for: spec))
        let store = ModelStore(spec: spec, baseDirectory: base, downloader: downloader)

        _ = try await store.ensureAvailable()

        #expect(store.directory.deletingLastPathComponent().standardizedFileURL == base.standardizedFileURL)
        #expect(!store.directory.appendingPathComponent("weights.safetensors.part").exists)
        let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)
        var allPaths: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            allPaths.append(url.standardizedFileURL.path)
        }
        #expect(!allPaths.isEmpty)
        for path in allPaths {
            #expect(path.hasPrefix(base.standardizedFileURL.path))
        }
        let defaultDirectory = ModelStore().directory
        #expect(defaultDirectory.path.hasPrefix(ModelCatalog.modelsDirectory().path))
    }
}

private extension URL {
    var exists: Bool {
        FileManager.default.fileExists(atPath: path)
    }
}

extension ModelStoreTests {
    // spec: SPEC-037-AC1
    @Test func atomicActivation() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let revision = String(repeating: "a", count: 40)
        let digest = "88d4266fd4e6338d13b845fcf289579d209c897823b9217da3e161936f031589"
        let spec = ModelSpec(
            id: "org/test",
            storageName: "test",
            displayName: "Pin",
            contextLength: 64,
            toolCallFormat: .qwen35,
            requiredFiles: [.init(name: "config.json", minimumBytes: 4)],
            pin: ModelPin(revision: revision, digests: ["config.json": digest])
        )
        let old = base.appendingPathComponent("test")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let file = old.appendingPathComponent("config.json")
        try Data("prev".utf8).write(to: file)
        let bad = FakeFileDownloader(payloads: ["config.json": Data("abcd!".utf8)])
        let rejected = ModelStore(spec: spec, baseDirectory: base, downloader: bad)
        await #expect(throws: ModelDownloadError.self) { try await rejected.ensureAvailable() }
        #expect(try String(contentsOf: file, encoding: .utf8) == "prev")
        let good = FakeFileDownloader(payloads: ["config.json": Data("abcd".utf8)])
        let store = ModelStore(spec: spec, baseDirectory: base, downloader: good)
        #expect(try await store.ensureAvailable().isInstalled)
        #expect(try String(contentsOf: file, encoding: .utf8) == "abcd")
        #expect(try String(contentsOf: base.appendingPathComponent("test.rollback/config.json"), encoding: .utf8) == "prev")
        #expect(try await store.ensureAvailable().isInstalled)
        let requests = await good.requests
        #expect(requests.count == 1)
        #expect(requests.first?.url.path.contains(revision) == true)
        let catalog = ModelCatalog.default
        let pin = try #require(catalog.pin)
        #expect(pin.revision.count == 40)
        #expect(Set(pin.digests.keys) == Set(catalog.requiredFiles.map(\.name)))
    }
}

@MainActor
extension ModelStoreTests {
    // spec: SPEC-037-AC1
    @Test func installAndRepair() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let bytes = Data("abcd".utf8)
        let names = ["config", "weights"]
        let digest = "88d4266fd4e6338d13b845fcf289579d209c897823b9217da3e161936f031589"
        let pin = ModelPin(
            revision: String(repeating: "b", count: 40),
            digests: Dictionary(uniqueKeysWithValues: names.map { ($0, digest) })
        )
        let spec = ModelSpec(
            id: "org/test",
            storageName: "tiny",
            displayName: "Fixture",
            contextLength: 128,
            toolCallFormat: .qwen35,
            requiredFiles: names.map { .init(name: $0, minimumBytes: 4) },
            pin: pin
        )
        let transport = FakeFileDownloader(payloads: ["config": bytes, "weights": bytes])
        let store = ModelStore(spec: spec, baseDirectory: base, downloader: transport)
        let app = AppContainer(modelStore: store)
        let chat = app.chatViewModel
        await chat.installModel(store)
        #expect(chat.errorMessage == nil)
        #expect(store.state().isInstalled)
        try Data("oops".utf8).write(to: store.directory.appendingPathComponent("config"))
        await chat.installModel(store)
        #expect(await transport.requests.map(\.url.lastPathComponent) == ["config", "weights", "config"])
        #expect(try Data(contentsOf: store.directory.appendingPathComponent("weights")) == bytes)
        let failed = ModelStore(
            spec: spec,
            baseDirectory: base.appendingPathComponent("failed"),
            downloader: FakeFileDownloader(payloads: ["config": Data("fail".utf8), "weights": bytes])
        )
        await chat.installModel(failed)
        #expect(chat.errorMessage?.contains("config") == true)
        #expect(!chat.loading)
    }
}
