import Foundation

/// Generates a per-invocation Seatbelt profile for approved shell commands.
/// Workspace is read/write; everything else is read-only; network is denied by default.
enum ProcessSandbox {
    static let cleanEnvironmentKeys: Set<String> = ["PATH", "HOME", "TERM", "LANG", "LC_ALL", "TMPDIR"]

    static func profile(workspaceRoot: URL, allowNetwork: Bool = false) -> String {
        let escaped = workspaceRoot.path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let networkRule = allowNetwork ? "" : "\n  (deny network*)\n"
        return """
        (version 1)
        (deny default)
        (allow process* (subpath "/usr/bin") (subpath "/bin") (subpath "/usr/sbin") (subpath "/sbin"))
        (allow sysctl-read)
        (allow mach-lookup (global-name "com.apple.system.opendirectoryd.api"))
        (allow file-read*)
        (allow file-write* (subpath "\(escaped)") (subpath "/private/var/folders"))
        (allow process-exec)
        \(networkRule)
        )
        """
    }

    static func cleanEnvironment() -> [String: String] {
        let env = ProcessInfo.processInfo.environment
        return cleanEnvironmentKeys.reduce(into: [:]) { result, key in
            if let value = env[key] { result[key] = value }
        }
    }
}
