import Foundation

/// Shared path components. The same globs are passed to ripgrep as exclusions.
enum WorkspacePolicy {
    static let ignored = [".git", ".build", "node_modules", "DerivedData"]
    static let sensitive = [
        ".env*", ".ssh", ".aws", ".azure", ".kube", ".gnupg", ".docker", "gcloud", ".config",
        ".netrc", ".npmrc", ".pypirc", ".git-credentials", "credentials", "id_*", "*.pem", "*.key",
        "*.p12", "*.pfx", "*.keychain*", "Keychains", "Safari", "Firefox", "Chrome", "Chromium",
        "BraveSoftware", "Microsoft Edge", "Cookies", "Login Data", "Local State", "Profiles"
    ]

    static func protected(_ path: String) -> Bool {
        path.split(separator: "/").contains { component in
            let lower = component.lowercased()
            return sensitive.contains { fnmatch($0.lowercased(), lower, 0) == 0 }
        }
    }
}
