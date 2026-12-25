import Foundation

/// One pinned default model for MVP. No model marketplace or provider sprawl.
enum ModelCatalog {
    static let `default` = ModelSpec(
        id: "mlx-community/Qwen3.5-4B-MLX-4bit",
        displayName: "Qwen3.5 4B (4-bit)",
        contextLength: 32_768,
        toolCallFormat: "qwen3"
    )

    struct ModelSpec: Sendable {
        let id: String
        let displayName: String
        let contextLength: Int
        let toolCallFormat: String
    }

    static func modelsDirectory() -> URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Compass Agent/models", isDirectory: true)
    }
}
