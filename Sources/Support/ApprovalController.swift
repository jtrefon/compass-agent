import Foundation

struct ApprovalRequest: Sendable {
    let toolName: String
    let tier: PermissionTier
    let summary: String
    var sensitive = false
}

/// Injected by `AppContainer`; the UI supplies the interactive approval handler.
/// No global instance — tests inject an automatic deny/allow handler.
actor ApprovalController {
    typealias Handler = @Sendable (ApprovalRequest) async -> Bool

    private var handler: Handler?

    init(handler: Handler? = nil) { self.handler = handler }

    func setHandler(_ handler: @escaping Handler) {
        self.handler = handler
    }

    func authorize(_ request: ApprovalRequest) async -> Bool {
        if request.sensitive { return await handler?(request) ?? false }
        switch request.tier {
        case .readOnly, .workspaceWrite:
            return true
        case .shell:
            guard let handler else { return false }
            return await handler(request)
        }
    }
}
