import Foundation
import SwiftUI

struct DisplayPopoverView: View {
    @ObservedObject var store: DisplayStore
    @ObservedObject var dimmingStore: DimmingStore
    @ObservedObject var scalingStore: DisplayScalingStore
    @ObservedObject var hardwareStore: DisplayHardwareStore
    @ObservedObject var hotKeyStore: HotKeyStore
    @ObservedObject var displayNameStore: DisplayNameStore
    @ObservedObject var inputSwitchStore: InputSwitchStore
    @ObservedObject var multiOutputAudioStore: MultiOutputAudioStore = .shared
    @ObservedObject var alwaysAwakeStore: AlwaysAwakeStore
    @ObservedObject var workspaceProfileStore: WorkspaceProfileStore
    @ObservedObject var windowRecoveryStore: WindowRecoveryStore
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    @ObservedObject var windowSwitcherStore: WindowSwitcherStore
    @ObservedObject var automationStore: AutomationStore
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var privacyGuardStore: PrivacyGuardStore
    @ObservedObject var extensionPlatformStore: ExtensionPlatformStore
    @ObservedObject var commercialStateStore: CommercialStateStore
    let targetDisplayID: () -> UInt32?
    let onOpenDisplayArrangement: () -> Void
    let onOpenSettings: () -> Void
    let onOpenWindowSettings: () -> Void
    let onOpenExtensionSettings: () -> Void
    let onOpenLicenseSettings: () -> Void
    let onDismiss: () -> Void
    let onQuit: () -> Void
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State var expandedSections = PopoverSectionID.defaultExpandedSections
    @State var selectedMonitorID: String?
    @State var showsClosedLidOptions = false

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    statusLine

                    if !commercialStateStore.allowsProductActions {
                        productAccessNotice
                    }

                    if showsDisplayQuickActions {
                        Group {
                            displayMonitorStrip
                            selectedMonitorDetail
                        }
                        .disabled(!commercialStateStore.allowsProductActions)
                    }

                    if showsQuickActionBar {
                        quickActionBar
                            .disabled(!commercialStateStore.allowsProductActions)
                        if showsClosedLidOptions && showsAlwaysAwakeQuickAction {
                            closedLidOptionsPanel
                                .disabled(!commercialStateStore.allowsProductActions)
                        }
                    }

                    Group {
                        if isFeatureEnabled(.displayControl) {
                            AccordionSection(
                                title: L10n.string("popover.displays", "Displays"),
                                systemImage: "rectangle.3.group",
                                isExpanded: sectionBinding(.displays)
                            ) {
                                presetSection
                            }

                            AccordionSection(
                                title: L10n.string("popover.resolutionAndScaling", "Auflösung & Skalierung"),
                                systemImage: "slider.horizontal.3",
                                isExpanded: sectionBinding(.scaling)
                            ) {
                                scalingSection
                            }

                            AccordionSection(
                                title: L10n.string("popover.brightness", "Helligkeit"),
                                systemImage: "sun.max",
                                isExpanded: sectionBinding(.brightness)
                            ) {
                                brightnessSection
                            }
                        }

                        if isFeatureEnabled(.inputProfiles) {
                            AccordionSection(
                                title: L10n.string("popover.inputs", "Inputs"),
                                systemImage: "cable.connector",
                                isExpanded: sectionBinding(.inputs)
                            ) {
                                inputSection
                            }
                        }

                        if isFeatureEnabled(.appVolume), let appVolumeStore = AppVolumeStore.shared {
                            AccordionSection(
                                title: L10n.string("popover.appVolume", "Lautstärke"),
                                systemImage: "slider.vertical.3",
                                isExpanded: sectionBinding(.appVolume)
                            ) {
                                AppVolumeMixerView(store: appVolumeStore) {
                                    NSWorkspace.shared.open(URL(string: "displaypilot://settings/audio")!)
                                }
                            }
                        }

                        if isFeatureEnabled(.multiOutputAudio) {
                            AccordionSection(
                                title: L10n.string("popover.audioOutput", "Audioausgabe"),
                                systemImage: "hifispeaker.2",
                                isExpanded: sectionBinding(.audio)
                            ) {
                                DisplayPopoverAudioOutputSection(store: multiOutputAudioStore)
                            }
                        }

                        if isFeatureEnabled(.windowManagement) {
                            AccordionSection(
                                title: L10n.string("windows.title", "Fenster"),
                                systemImage: "rectangle.on.rectangle",
                                isExpanded: sectionBinding(.windows)
                            ) {
                                actionSection
                            }
                        }
                    }
                    .disabled(!commercialStateStore.allowsProductActions)

                    if !privacyGuardStore.isPresentationModeActive, showsExtensionSection {
                        AccordionSection(
                            title: L10n.string("settings.section.extensions", "Funktionsbaukasten"),
                            systemImage: "puzzlepiece.extension",
                            isExpanded: sectionBinding(.extensions)
                        ) {
                            extensionQuickActionSection
                        }
                    }

                    footer
                }
                .padding(14)
                .frame(width: DisplayPopoverMetrics.width, alignment: .topLeading)
            }
            .frame(width: DisplayPopoverMetrics.width)
            .frame(maxHeight: DisplayPopoverMetrics.maximumHeight)
            .glassPanel()
        }
        .onAppear {
            preparePopoverState()
        }
        .task {
            if isFeatureEnabled(.alwaysAwake) {
                await alwaysAwakeStore.refreshClosedDisplayReadiness()
            }
            if isExtensionFeatureEnabled(.finderCutPaste) {
                await extensionPlatformStore.refreshFinderCutPasteActivity()
            }
        }
        .onReceive(Timer.publish(every: 0.75, on: .main, in: .common).autoconnect()) { _ in
            if (isFeatureEnabled(.focusedBrightnessKeys) &&
                dimmingStore.followsFocusedDisplayForBrightnessKeys) ||
                (isFeatureEnabled(.focusedVolumeKeys) &&
                 inputSwitchStore.followsFocusedDisplayForVolumeKeys) {
                dimmingStore.refreshFocusedDisplay()
            }
            if isExtensionFeatureEnabled(.finderCutPaste) {
                Task { @MainActor in
                    await extensionPlatformStore.refreshFinderCutPasteActivity()
                }
            }
        }
    }

    var isWindowControlMode: Bool {
        isFeatureEnabled(.windowManagement) && expandedSections.contains(.windows)
    }

    var showsDisplayQuickActions: Bool {
        !isWindowControlMode && isFeatureEnabled(.displayControl)
    }

    var showsAlwaysAwakeQuickAction: Bool {
        isFeatureEnabled(.alwaysAwake)
    }

    var showsQuickActionBar: Bool {
        showsDisplayQuickActions || showsAlwaysAwakeQuickAction
    }

    func isFeatureEnabled(_ id: DisplayPilotFeatureID) -> Bool {
        guard commercialStateStore.allowsApplicationRuntime,
              commercialStateStore.allowsProductActions
        else { return false }
        return DisplayPilotFeatureCatalog.hasRuntimeAccess(
            id,
            settings: settingsStore.settings
        ) { descriptor in
            commercialStateStore.featureAccessState(for: descriptor).isAllowed
        }
    }

    func isExtensionFeatureEnabled(_ id: DisplayPilotExtensionID) -> Bool {
        isFeatureEnabled(.extensionFeature(id))
    }

}
