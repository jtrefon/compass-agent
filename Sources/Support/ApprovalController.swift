import Foundation

struct ApprovalRequest: Sendable {
    let toolName: String
    let tier: PermissionTier
    let summary: String
}

/// Injected by `AppContainer`; the UI supplies the interactive approval handler.
/// No global instance — tests inject an automatic deny/allow handler.
actor ApprovalController {
    typealias Handler = @Sendable (ApprovalRequest) async -> Bool

    private var handler: Handler?

    func setHandler(_ handler: @escaping Handler) {
        self.handler = handler
    }

    func authorize(_ request: ApprovalRequest) async -> Bool {
        switch request.tier {
        case .readOnly, .workspaceWrite:
            return true
        case .shell:
            guard let handler else { return false }
            return await handler(request)
        }
    }
}
