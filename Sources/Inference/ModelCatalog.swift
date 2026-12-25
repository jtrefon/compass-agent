import Foundation

/// One pinned local model for MVP. No marketplace, no provider sprawl.
enum ModelCatalog {
    private typealias RequiredFile = ModelSpec.RequiredFile

    static let `default` = ModelSpec(
        id: "mlx-community/Qwen3.5-4B-MLX-4bit",
        storageName: "mlx-community_Qwen3.5-4B-MLX-4bit",
        displayName: "Qwen3.5 4B",
        contextLength: 32768,
        toolCallFormat: .qwen35,
        requiredFiles: [
            RequiredFile(name: "config.json", minimumBytes: 100),
            RequiredFile(name: "tokenizer.json", minimumBytes: 100_000),
            RequiredFile(name: "tokenizer_config.json", minimumBytes: 100),
            RequiredFile(name: "chat_template.jinja", minimumBytes: 100),
            RequiredFile(name: "vocab.json", minimumBytes: 10000),
            RequiredFile(name: "preprocessor_config.json", minimumBytes: 10),
            RequiredFile(name: "processor_config.json", minimumBytes: 10),
            RequiredFile(name: "model.safetensors.index.json", minimumBytes: 100),
            RequiredFile(name: "model.safetensors", minimumBytes: 2_500_000_000)
        ]
    )

    static func modelsDirectory() -> URL {
        AppSupport.directory("models")
    }
}

struct ModelSpec: Sendable, Equatable {
    let id: String
    let storageName: String
    let displayName: String
    let contextLength: Int
    let toolCallFormat: ModelToolFormat
    let requiredFiles: [RequiredFile]

    struct RequiredFile: Sendable, Equatable {
        let name: String
        let minimumBytes: Int64
    }
}

enum ModelToolFormat: String, Sendable, Equatable {
    case qwen35
}
