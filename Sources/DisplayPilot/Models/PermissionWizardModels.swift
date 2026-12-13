import Foundation

enum PermissionWizardPage: Identifiable, Equatable, Sendable {
    case introduction
    case permission(PermissionKind)
    case summary

    var id: String {
        switch self {
        case .introduction:
            "introduction"
        case .permission(let kind):
            "permission-\(kind.rawValue)"
        case .summary:
            "summary"
        }
    }
}

struct PermissionWizardPlan: Equatable, Sendable {
    let permissions: [PermissionKind]
    let featureTitle: String?

    init(
        permissions: [PermissionKind] = PermissionKind.allCases,
        featureTitle: String? = nil
    ) {
        var seen = Set<PermissionKind>()
        self.permissions = permissions.filter { seen.insert($0).inserted }
        self.featureTitle = featureTitle
    }

    var pages: [PermissionWizardPage] {
        [.introduction] + permissions.map(PermissionWizardPage.permission) + [.summary]
    }

    static var allPermissions: PermissionWizardPlan {
        PermissionWizardPlan()
    }

    static var workspaceSetup: PermissionWizardPlan {
        PermissionWizardPlan(permissions: [
            .accessibility,
            .inputMonitoring,
            .screenRecording,
            .loginItems
        ])
    }
}

extension PermissionGrantState {
    var needsWizardAttention: Bool {
        switch self {
        case .missing, .needsApproval:
            true
        case .granted, .systemManaged, .unknown:
            false
        }
    }
}
