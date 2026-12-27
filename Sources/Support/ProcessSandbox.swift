import Foundation

/// Search has no shell, user environment, network, or workspace writes.
enum ProcessSandbox {
    static func searchProfile(root: URL, executable: URL) -> String {
        func quote(_ path: String) -> String {
            path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        }
        let helper = quote(executable.resolvingSymlinksInPath().path)
        let directory = PathContainment.kernelPath(root)
        return """
        (version 1)
        (deny default)
        (import "system.sb")
        (allow file-map-executable (literal "\(helper)") (subpath "/opt/homebrew/Cellar"))
        (allow sysctl-read file-read-metadata)
        (allow process-exec (literal "\(helper)"))
        (allow file-read* (literal "\(helper)") (subpath "\(quote(directory))")
            (subpath "/usr/lib") (subpath "/System/Library") (subpath "/opt/homebrew/Cellar")
            (literal "/dev/null") (literal "/dev/urandom") (literal "/dev/random"))
        (deny network*)
        """
    }
}
