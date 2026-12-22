import SwiftUI

/// One app in the mixer: icon, name, live level, slider, output, mute and reset.
struct AppVolumeMixerRow: View {
    @ObservedObject var store: AppVolumeStore
    let entry: AppVolumeEntry
    let isCompact: Bool

    private var percent: Int { Int((entry.level * 100).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                AppIconView(bundleIdentifier: entry.bundleIdentifier, size: isCompact ? 20 : 26, fallbackSystemImage: "app")
                    .opacity(entry.isRunning ? 1 : 0.55)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name)
                        .font(isCompact ? .caption.weight(.medium) : .callout.weight(.medium))
                        .lineLimit(1)
                    if let status {
                        Text(status)
                            .font(.caption2)
                            .foregroundStyle(isWarning ? .orange : .secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Text(entry.isMuted
                    ? L10n.string("appVolume.muted", "Stumm")
                    : L10n.format("appVolume.percent", "%d %%", percent))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(entry.isAdjusted ? .primary : .secondary)
                    .frame(minWidth: 40, alignment: .trailing)
                AppVolumeOutputMenu(store: store, entry: entry)
                muteButton
                if entry.isAdjusted { resetButton }
            }
            Slider(
                value: Binding(
                    get: { entry.isMuted ? 0 : entry.level },
                    set: { store.setLevel($0, for: entry.bundleIdentifier, name: entry.name) }
                ),
                in: 0...store.settings.maximumLevel
            )
            .controlSize(isCompact ? .mini : .small)
            .accessibilityLabel(L10n.format("appVolume.sliderFor", "Lautstärke für %@", entry.name))
            .accessibilityValue(accessibilityValue)
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? AppVolumeStore.keyStep : -AppVolumeStore.keyStep
                store.setLevel(
                    min(max(entry.level + step, 0), store.settings.maximumLevel),
                    for: entry.bundleIdentifier, name: entry.name
                )
            }
            .accessibilityIdentifier("app-volume-slider-\(entry.bundleIdentifier)")
            if entry.isPlaying { AppVolumeMeter(level: store.peaks[entry.bundleIdentifier] ?? -1) }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
    }

    private var isWarning: Bool {
        if entry.isUnavailable { return true }
        switch store.outputState(for: entry) {
        case .missing, .failed: return true
        case .system, .chosen, .paused: return false
        }
    }

    private var status: String? {
        if entry.isUnavailable {
            return L10n.string("appVolume.status.unavailable", "Kann gerade nicht geregelt werden")
        }
        switch store.outputState(for: entry) {
        case .missing(let device):
            return L10n.format("appVolume.status.outputMissing", "%@ nicht verbunden · Systemausgabe", device)
        case .failed(let device):
            return L10n.format("appVolume.status.outputFailed", "%@ nicht nutzbar · Systemausgabe", device)
        case .paused(let device):
            return L10n.format("appVolume.status.outputPaused", "%@ pausiert · spielt auf mehreren Geräten", device)
        case .chosen(let device):
            return [activity, device].compactMap { $0 }.joined(separator: " · ")
        case .system:
            return activity
        }
    }

    private var activity: String? {
        if entry.isPlaying { return L10n.string("appVolume.status.playing", "Spielt gerade") }
        if !entry.isRunning { return L10n.string("appVolume.status.notRunning", "Nicht geöffnet · gemerkt") }
        if isCompact { return nil }
        return entry.isAdjusted || entry.outputDeviceUID != nil
            ? L10n.string("appVolume.status.silent", "Still · gemerkt")
            : L10n.string("appVolume.status.ready", "Gerade still")
    }

    private var accessibilityValue: String {
        entry.isMuted
            ? L10n.string("appVolume.muted", "Stumm")
            : L10n.format("appVolume.percentSpoken", "%d Prozent", percent)
    }

    private var muteButton: some View {
        Button {
            store.toggleMute(entry.bundleIdentifier, name: entry.name)
        } label: {
            Image(systemName: entry.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .frame(width: 16)
                .foregroundStyle(entry.isMuted ? .orange : .secondary)
        }
        .buttonStyle(.borderless)
        .help(entry.isMuted
            ? L10n.string("appVolume.unmute", "Ton wieder an")
            : L10n.string("appVolume.mute", "Stumm schalten"))
        .accessibilityLabel(L10n.format(
            entry.isMuted ? "appVolume.unmuteFor" : "appVolume.muteFor",
            entry.isMuted ? "Ton für %@ wieder an" : "%@ stumm schalten",
            entry.name
        ))
        .accessibilityIdentifier("app-volume-mute-\(entry.bundleIdentifier)")
    }

    private var resetButton: some View {
        Button {
            store.reset(entry.bundleIdentifier)
        } label: {
            Image(systemName: "arrow.uturn.backward")
                .frame(width: 14)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help(L10n.string("appVolume.reset", "Zurücksetzen (100 %)"))
        .accessibilityLabel(L10n.format("appVolume.resetFor", "%@ auf 100 Prozent zurücksetzen", entry.name))
        .accessibilityIdentifier("app-volume-reset-\(entry.bundleIdentifier)")
    }
}

/// Thin live level bar. A negative level means "playing, level not measured"
/// (the app is untouched and plays natively), shown as a calm activity bar.
struct AppVolumeMeter: View {
    let level: Float

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                if level >= 0 {
                    Capsule()
                        .fill(level > 0.9 ? Color.orange : Color.accentColor)
                        .frame(width: proxy.size.width * CGFloat(min(sqrt(max(level, 0)), 1)))
                } else {
                    Capsule().fill(Color.accentColor.opacity(0.35)).frame(width: proxy.size.width * 0.2)
                }
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
        .animation(.linear(duration: 0.07), value: level)
    }
}
