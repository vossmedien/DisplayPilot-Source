import Foundation
import SwiftUI

extension DisplayPopoverView {
    var scalableDisplays: [DimmableDisplay] {
        dimmingStore.displays.filter {
            !$0.isMirrorSecondary && !scalingOptions(for: $0).isEmpty
        }
    }

    var mirroredSecondaryDisplays: [DimmableDisplay] {
        dimmingStore.displays.filter(\.isMirrorSecondary)
    }

    var scalingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle(L10n.string("scaling.showExtended", "Erweiterte Auflösungen"), isOn: showsExtendedResolutionsBinding)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .help(L10n.string(
                        "scaling.showExtended.help",
                        "Zeigt auch Modi, die macOS in den Standard-Displays-Einstellungen normalerweise ausblendet."
                    ))

                Spacer()

                if scalingStore.isWorking {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if !mirroredSecondaryDisplays.isEmpty {
                Label(
                    L10n.string(
                        "scaling.mirror.notice",
                        "Gespiegelte Displays verwenden gemeinsam die Auflösung des Hauptdisplays."
                    ),
                    systemImage: "rectangle.on.rectangle"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            if scalableDisplays.isEmpty {
                Text(L10n.string("scaling.noModes", "Keine skalierbaren Modi für die aktuell sichtbaren Displays gefunden."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if scalableDisplays.count > 1 {
                    ScalingGroupSlider(
                        position: scalingStore.averageNormalizedScalePosition(
                            for: scalableDisplays,
                            includesExtendedResolutions: showsExtendedResolutions
                        ),
                        isDisabled: scalingStore.isWorking
                    ) { position in
                        scalingStore.applyNormalizedScale(
                            position,
                            to: scalableDisplays,
                            includesExtendedResolutions: showsExtendedResolutions
                        ) {
                            refreshAfterScaling()
                        }
                    }
                }

                VStack(spacing: 8) {
                    ForEach(scalableDisplays) { display in
                        ScalingDisplayRow(
                            display: display,
                            currentOption: scalingStore.currentOption(for: display),
                            options: scalingOptions(for: display),
                            diagnosticSummary: scalingStore.diagnosticSummary(
                                for: display,
                                includesExtendedResolutions: showsExtendedResolutions
                            ),
                            isDisabled: scalingStore.isWorking
                        ) { option in
                            scalingStore.apply(option, to: display) {
                                refreshAfterScaling()
                            }
                        }
                    }
                }
            }

            if let message = scalingStore.lastMessage {
                StatusMessageView(message: message, style: .info, showsCopyButton: false)
            }

            if let error = scalingStore.lastError {
                StatusMessageView(message: error, style: .error)
            }
        }
    }

    func scalingOptions(for display: DimmableDisplay) -> [DisplayScaleOption] {
        scalingStore.scaleOptions(for: display, includesExtendedResolutions: showsExtendedResolutions)
    }

    var showsExtendedResolutions: Bool {
        settingsStore.settings.showsExtendedResolutions
    }

    var showsExtendedResolutionsBinding: Binding<Bool> {
        Binding(
            get: { settingsStore.settings.showsExtendedResolutions },
            set: { settingsStore.setShowsExtendedResolutions($0) }
        )
    }
}
