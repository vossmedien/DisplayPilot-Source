import SwiftUI

extension WindowSwitcherOverlayView {
    var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "rectangle.on.rectangle")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("windowSwitcher.title", "Fenster wechseln"))
                    .font(.headline.weight(.semibold))

                Text(headerSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 5) {
                    ForEach(state.scopeBadges) { badge in
                        Label(badge.title, systemImage: badge.systemImage)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            if !state.searchQuery.isEmpty {
                Text(state.searchQuery)
                    .font(.caption.monospaced())
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(.regularMaterial, in: Capsule())
            }
        }
    }

    var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                footerLeadingContent
                Spacer(minLength: 8)
                footerActionHelp
            }

            VStack(alignment: .leading, spacing: 3) {
                footerLeadingContent
                footerActionHelp
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var footerLeadingContent: some View {
        HStack(spacing: 8) {
            Label(state.settings.primaryShortcut.displayTitle, systemImage: "keyboard")
                .lineLimit(1)

            if !state.hasLivePreviewPermission, state.settings.appearanceStyle == .thumbnails {
                Label(
                    L10n.string("windowSwitcher.previewFallback", "Vorschauen benötigen Bildschirmaufnahme"),
                    systemImage: "lock"
                )
                .lineLimit(1)
            }
        }
    }

    private var footerActionHelp: some View {
        Text(L10n.string("windowSwitcher.footer", "Enter fokussiert, Esc bricht ab"))
            .lineLimit(1)
    }

    @ViewBuilder
    var compactSearch: some View {
        if !state.searchQuery.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption2.weight(.semibold))
                Text(state.searchQuery)
                    .font(.caption.monospaced())
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
            .help(L10n.string("windowSwitcher.search.query.help", "Aktuelle Suche im Fensterwechsler."))
        }
    }

    func emptyState(
        thumbnailLayout: WindowSwitcherThumbnailLayout
    ) -> some View {
        VStack(spacing: 8) {
            if state.isLoading {
                ProgressView()
                    .controlSize(.regular)
                    .accessibilityLabel(
                        L10n.string("windowSwitcher.loading", "Fenster werden geladen …")
                    )
                Text(L10n.string("windowSwitcher.loading", "Fenster werden geladen …"))
                    .font(.subheadline.weight(.medium))
                Text(
                    L10n.string(
                        "windowSwitcher.loading.detail",
                        "DisplayPilot ordnet Fenster und Displays zuverlässig zu."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Image(systemName: "rectangle.dashed")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(L10n.string("windowSwitcher.empty", "Keine passenden Fenster gefunden."))
                    .font(.subheadline.weight(.medium))
                if let error = state.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: state.isLoading ? 112 : 180)
    }

    var overlayWidth: CGFloat {
        WindowSwitcherPanelLayout.overlayWidth(
            for: state.settings,
            itemCount: state.layoutItemCount,
            thumbnailItemFrames: state.items.map(\.layoutFrame)
        )
    }

    private var headerSubtitle: String {
        if state.isLoading {
            return L10n.string("windowSwitcher.loading.short", "Fenster werden vorbereitet")
        }
        let count = state.items.count
        return L10n.plural(
            "windowSwitcher.subtitle",
            count: count,
            zero: "Keine Fenster verfügbar",
            one: "Ein Fenster verfügbar",
            other: "%d Fenster verfügbar"
        )
    }

    var showsFooterActionBar: Bool {
        actionBarPresentation.showsFooterBar
    }

    var showsRowActionBar: Bool {
        actionBarPresentation.showsRowBar
    }

    var showsDetachedSelectedActionBar: Bool {
        actionBarPresentation.showsDetachedSelectedBar
    }

    private var actionBarPresentation: WindowSwitcherActionBarPresentation {
        WindowSwitcherActionBarPresentation(settings: state.settings)
    }

}
