import AppKit
import SwiftUI

struct FeatureSetupView: View {
    @ObservedObject var store: FeatureSetupStore
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var commercialStore: CommercialStateStore
    let inputSwitchStore: InputSwitchStore
    let onClose: () -> Void
    let onOpenSettings: (SettingsSection) -> Void
    @State var showsPermissionWizard = false
    @State var previewFeature: DisplayPilotFeatureDescriptor?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                header
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            pageContent
                        }
                        .padding(28)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id("page-top")
                    }
                    .onChange(of: store.draft.page) {
                        proxy.scrollTo("page-top", anchor: .top)
                    }
                }
                Divider()
                footer
            }
        }
        .tint(.purple)
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 840, idealWidth: 1000, minHeight: 650, idealHeight: 760)
        .sheet(isPresented: $showsPermissionWizard) {
            PermissionWizardView(
                permissionStore: permissionStore, inputSwitchStore: inputSwitchStore,
                plan: PermissionWizardPlan(permissions: store.draft.requiredPermissions)
            )
        }
        .sheet(item: $previewFeature) { descriptor in
            FeatureSetupPreview(descriptor: descriptor) { previewFeature = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permissionStore.refresh(inputSwitchStore: inputSwitchStore, force: true)
        }
        .task { permissionStore.refresh(inputSwitchStore: inputSwitchStore, force: true) }
        .onChange(of: store.draft) { store.saveForLater() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "display.2")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(.purple.gradient)
                    .padding(14)
                    .background(.purple.opacity(0.09), in: RoundedRectangle(cornerRadius: 18))
                    .accessibilityHidden(true)
                Text("DisplayPilot").font(.title2.bold())
                Text(L10n.string("onboarding.sidebar.tagline", "Dein Mac. Deine Werkzeuge."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(FeatureSetupPage.allCases) { page in
                    Button { store.move(to: page) } label: {
                        HStack(spacing: 10) {
                            Text("\(page.index + 1)")
                                .font(.caption.weight(.semibold))
                                .frame(width: 26, height: 26)
                                .background(store.draft.page == page ? Color.purple : Color.secondary.opacity(0.1), in: Circle())
                                .foregroundStyle(store.draft.page == page ? Color.white : Color.primary)
                            Text(page.title).font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(8)
                        .background(store.draft.page == page ? Color.purple.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("feature-setup-step-\(page.rawValue)")
                    .accessibilityAddTraits(store.draft.page == page ? [.isSelected] : [])
                }
            }
            Spacer(minLength: 10)
            Label(L10n.string("onboarding.sidebar.local", "Bewusst gewählt. Jederzeit änderbar."), systemImage: "slider.horizontal.3")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(22)
        .frame(width: 220)
        .background(.purple.opacity(0.025))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(L10n.format("onboarding.progress", "Schritt %d von %d", store.draft.page.index + 1, FeatureSetupPage.allCases.count))
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(store.draft.page.headline).font(.system(size: 26, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("feature-setup-wizard")
                .fixedSize(horizontal: false, vertical: true)
            Text(store.draft.page.detail).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ProgressView(value: Double(store.draft.page.index + 1), total: Double(FeatureSetupPage.allCases.count))
                .accessibilityLabel(L10n.string("onboarding.progress.label", "Einrichtungsfortschritt"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(28)
        .padding(.bottom, -12)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button(L10n.string("onboarding.skip", "Später einrichten")) { store.skip(); onClose() }
                .buttonStyle(.plain).foregroundStyle(.purple)
                .disabled(!store.canConfigure)
                .accessibilityIdentifier("feature-setup-skip")
            Spacer(minLength: 8)
            Button(L10n.string("common.back", "Zurück")) {
                store.move(to: FeatureSetupPage.allCases[max(0, store.draft.page.index - 1)])
            }
            .disabled(store.draft.page == .welcome)
            .accessibilityIdentifier("feature-setup-back")
            Button(store.draft.page == .summary
                   ? L10n.string("onboarding.finish", "Auswahl übernehmen")
                   : L10n.string("common.continue", "Weiter")) {
                if store.draft.page == .summary {
                    if store.finish() { onClose(); onOpenSettings(.extensions) }
                } else {
                    store.move(to: FeatureSetupPage.allCases[store.draft.page.index + 1])
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(store.draft.page == .summary && !store.canFinish)
            .accessibilityIdentifier("feature-setup-continue")
        }
        .controlSize(.large)
        .padding(20)
    }
}
