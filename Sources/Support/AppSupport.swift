import Foundation

/// Canonical location for app-owned state: `~/Library/Application Support/Compass Agent/`.
/// Never write state into the user's workspace (ADR-007).
enum AppSupport {
    static func directory(_ components: String...) -> URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Compass Agent", isDirectory: true)
        return components.reduce(base) { $0.appendingPathComponent($1, isDirectory: true) }
    }
}
