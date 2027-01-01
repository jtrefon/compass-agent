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
        ],
        pin: ModelPin(
            revision: "32f3e8ecf65426fc3306969496342d504bfa13f3",
            digests: Dictionary(uniqueKeysWithValues: [
                ("f3efc81b2ea8d96a45301037d3ccccbcccdef44a961845c87f286aaddbc6eaaa", "config.json"),
                ("87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4", "tokenizer.json"),
                ("e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182", "tokenizer_config.json"),
                ("a4aee8afcf2e0711942cf848899be66016f8d14a889ff9ede07bca099c28f715", "chat_template.jinja"),
                ("ce99b4cb2983d118806ce0a8b777a35b093e2000a503ebde25853284c9dfa003", "vocab.json"),
                ("27225450ac9c6529872ee1924fcb0962ff5634834f817040f444118116f4e516", "preprocessor_config.json"),
                ("14932921ca485d458a04dafd8069fbb0a4505622a48208d19ed247115801385b", "processor_config.json"),
                ("52e534c41f7b97708329c85f762e5882bf48bd5955a422c6ae74eba321e6048a", "model.safetensors.index.json"),
                ("5fb9acd0246866381cf8c5c354c6db1019f6498eec4ccb4f5edcc71ffeacb2db", "model.safetensors")
            ].map { ($0.1, $0.0) })
        )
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
    var pin: ModelPin?

    struct RequiredFile: Sendable, Equatable {
        let name: String
        let minimumBytes: Int64
    }
}

enum ModelToolFormat: String, Sendable, Equatable {
    case qwen35
}

struct ModelPin: Sendable, Equatable {
    let revision: String
    let digests: [String: String]
}
