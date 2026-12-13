import SwiftUI

/// The app mixer, shared by the popover (compact) and Settings → Audio.
struct AppVolumeMixerView: View {
    @ObservedObject var store: AppVolumeStore
    var isCompact = true
    var onOpenSettings: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 6 : 10) {
            if !store.isAvailable {
                disabledNotice
            } else {
                let playing = store.playingEntries
                if playing.isEmpty {
                    Label(
                        L10n.string("appVolume.empty", "Gerade gibt keine App Ton aus. Starte Musik oder ein Video, um es hier zu regeln."),
                        systemImage: "speaker.zzz"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else {
                    ForEach(playing) { entry in
                        AppVolumeMixerRow(store: store, entry: entry, isCompact: isCompact)
                    }
                }

                let remembered = store.rememberedSilentEntries
                if !remembered.isEmpty {
                    Text(L10n.string("appVolume.remembered", "Gemerkte Apps"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(isCompact ? Array(remembered.prefix(4)) : remembered) { entry in
                        AppVolumeMixerRow(store: store, entry: entry, isCompact: isCompact)
                    }
                }

                if !isCompact, !store.otherSilentEntries.isEmpty {
                    Text(L10n.string("appVolume.otherApps", "Weitere Audio-Apps"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(store.otherSilentEntries) { entry in
                        AppVolumeMixerRow(store: store, entry: entry, isCompact: false)
                    }
                }

                footer
            }
        }
        .onAppear { store.beginMetering() }
        .onDisappear { store.endMetering() }
    }

    private var disabledNotice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.string("appVolume.disabled", "Lautstärke pro App ist ausgeschaltet."))
                .font(.caption)
                .foregroundStyle(.secondary)
            if !store.isEnabledByUser {
                Button(L10n.string("appVolume.enable", "Einschalten")) { store.setEnabled(true) }
                    .controlSize(.small)
                    .accessibilityIdentifier("app-volume-enable")
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "keyboard")
                .foregroundStyle(.secondary)
            Text(L10n.string(
                "appVolume.shortcutHint",
                "⌥⇧ + Lautstärketasten regeln die App im Vordergrund."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let onOpenSettings {
                Button(L10n.string("appVolume.openSettings", "Alle Apps …"), action: onOpenSettings)
                    .buttonStyle(.link)
                    .font(.caption2)
                    .accessibilityIdentifier("app-volume-open-settings")
            }
        }
        .padding(.top, 2)
    }
}
