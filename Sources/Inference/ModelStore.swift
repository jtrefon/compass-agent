import Foundation

struct ModelFileProgress: Sendable, Equatable {
    let file: String
    let completedFiles: Int
    let totalFiles: Int
    let fileFraction: Double
}

enum ModelDownloadError: Error, LocalizedError, Equatable, Sendable {
    case invalidFile(file: String, minimumBytes: Int64, actualBytes: Int64)

    var errorDescription: String? {
        switch self {
        case let .invalidFile(file, minimumBytes, actualBytes):
            "Model file \(file) is incomplete: expected at least \(minimumBytes) bytes, got \(actualBytes)."
        }
    }
}

/// Abstraction over HTTP so download behavior is tested without network access.
protocol ModelFileDownloading: Sendable {
    func download(
        from url: URL,
        to destination: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> Int64
}

struct ModelInstallState: Sendable, Equatable {
    let missingFiles: [String]
    let weightsBytes: Int64

    var isInstalled: Bool { missingFiles.isEmpty }
}

/// Manages the pinned model's files under Application Support. Never writes into a workspace.
struct ModelStore: Sendable {
    let spec: ModelSpec
    let baseDirectory: URL
    private let downloader: any ModelFileDownloading

    init(
        spec: ModelSpec = ModelCatalog.default,
        baseDirectory: URL? = nil,
        downloader: any ModelFileDownloading = URLSessionModelFileDownloader()
    ) {
        self.spec = spec
        self.baseDirectory = (baseDirectory ?? ModelCatalog.modelsDirectory()).standardizedFileURL
        self.downloader = downloader
    }

    var directory: URL {
        baseDirectory.appendingPathComponent(spec.storageName, isDirectory: true)
    }

    func state() -> ModelInstallState {
        var missing: [String] = []
        var weightsBytes: Int64 = 0
        for file in spec.requiredFiles {
            let size = fileSize(at: directory.appendingPathComponent(file.name))
            if size < file.minimumBytes {
                missing.append(file.name)
            }
            if file.name.hasSuffix(".safetensors") {
                weightsBytes += max(0, size)
            }
        }
        return ModelInstallState(missingFiles: missing, weightsBytes: weightsBytes)
    }

    /// Downloads any missing or undersized file into the model directory, retrying each file once.
    func ensureAvailable(
        progress: @escaping @Sendable (ModelFileProgress) -> Void = { _ in }
    ) async throws -> ModelInstallState {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let total = spec.requiredFiles.count
        var completed = 0

        for file in spec.requiredFiles {
            let destination = directory.appendingPathComponent(file.name)
            if fileSize(at: destination) >= file.minimumBytes {
                completed += 1
                continue
            }
            let part = directory.appendingPathComponent("\(file.name).part")
            let remote = remoteURL(for: file.name)
            var lastActual: Int64 = 0
            let completedBefore = completed

            for attempt in 0 ..< 2 {
                try? FileManager.default.removeItem(at: part)
                lastActual = try await downloader.download(from: remote, to: part) { fraction in
                    progress(
                        ModelFileProgress(
                            file: file.name,
                            completedFiles: completedBefore,
                            totalFiles: total,
                            fileFraction: fraction
                        )
                    )
                }
                let partSize = fileSize(at: part)
                if lastActual >= file.minimumBytes, partSize >= file.minimumBytes {
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.moveItem(at: part, to: destination)
                    completed += 1
                    progress(
                        ModelFileProgress(
                            file: file.name,
                            completedFiles: completed,
                            totalFiles: total,
                            fileFraction: 1.0
                        )
                    )
                    break
                }
                try? FileManager.default.removeItem(at: part)
                if attempt == 1 {
                    throw ModelDownloadError.invalidFile(
                        file: file.name,
                        minimumBytes: file.minimumBytes,
                        actualBytes: max(lastActual, partSize)
                    )
                }
            }
        }
        return state()
    }

    private func remoteURL(for file: String) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "huggingface.co"
        components.path = "/\(spec.id)/resolve/main/\(file)"
        // Scheme/host are fixed and path is percent-encoded by URLComponents, so a nil URL is impossible here.
        // swiftlint:disable:next force_unwrapping
        return components.url!
    }

    private func fileSize(at url: URL) -> Int64 {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber
        else {
            return 0
        }
        return size.int64Value
    }
}

/// Streams model files from Hugging Face into a destination file, reporting coarse progress.
struct URLSessionModelFileDownloader: ModelFileDownloading {
    func download(
        from url: URL,
        to destination: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> Int64 {
        onProgress(0)
        let (temporaryURL, response) = try await URLSession.shared.download(from: url)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
        let size = Int64((try? destination.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        onProgress(1)
        return size
    }
}
