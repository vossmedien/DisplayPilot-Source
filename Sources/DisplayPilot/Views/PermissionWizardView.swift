import AppKit
import SwiftUI

struct PermissionWizardView: View {
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var inputSwitchStore: InputSwitchStore

    let plan: PermissionWizardPlan
    let onStatusChanged: () -> Void

    @Environment(\.dismiss) var dismiss
    @State var pageIndex = 0
    @State var lastStates: [PermissionKind: PermissionGrantState] = [:]

    init(
        permissionStore: PermissionStore,
        inputSwitchStore: InputSwitchStore,
        plan: PermissionWizardPlan = .allPermissions,
        onStatusChanged: @escaping () -> Void = {}
    ) {
        self.permissionStore = permissionStore
        self.inputSwitchStore = inputSwitchStore
        self.plan = plan
        self.onStatusChanged = onStatusChanged
    }

    var pages: [PermissionWizardPage] {
        plan.pages
    }

    var currentPage: PermissionWizardPage {
        pages[min(pageIndex, pages.count - 1)]
    }

    var progress: Double {
        guard pages.count > 1 else { return 1 }
        return Double(pageIndex) / Double(pages.count - 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            pageContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
        }
        .frame(minWidth: 620, idealWidth: 720, minHeight: 520, idealHeight: 640)
        .displayPilotAccessibleSurface(cornerRadius: 14)
        .accessibilityIdentifier("permission-wizard")
        .accessibilityLabel(L10n.string("permissions.wizard.title", "Berechtigungen einrichten"))
        .task {
            refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                refresh()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
        .onDisappear {
            onStatusChanged()
        }
    }
}
