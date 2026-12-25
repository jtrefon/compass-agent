@testable import CompassAgent
import Foundation
import Synchronization
import Testing

private actor FakeFileDownloader: ModelFileDownloading {
    struct Request: Sendable, Equatable {
        let url: URL
        let destination: URL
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
        requests.append(Request(url: url, destination: destination))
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
