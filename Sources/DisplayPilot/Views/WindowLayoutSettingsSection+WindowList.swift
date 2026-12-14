import SwiftUI

extension WindowLayoutSettingsSection {
    func windowList(for snapshot: WindowLayoutSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(snapshot.windows.prefix(8)) { item in
                HStack(spacing: 8) {
                    Image(systemName: "app.window")
                        .frame(width: 16)
                    Text(item.appName ?? item.appBundleIdentifier)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Text(L10n.format(
                        "windows.layout.windowSlot",
                        "Fenster %d",
                        (item.appWindowSlotIndex ?? 0) + 1
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    if let spaceReference = item.spaceReference {
                        Label(spaceReference.displayName, systemImage: "square.stack.3d.up")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                            .help(spaceReference.displayName)
                    }
                    if let displayID = item.displayID {
                        Text(displayID.shortenedLayoutDisplayID)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .help(L10n.format("windows.layout.displayID", "Display-ID: %@", displayID))
                    }
                }
            }

            if snapshot.windows.count > 8 {
                Text(L10n.plural(
                    "windows.layout.moreWindows",
                    count: snapshot.windows.count - 8,
                    zero: "",
                    one: "+ ein weiteres Fenster",
                    other: "+ %d weitere Fenster"
                ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

