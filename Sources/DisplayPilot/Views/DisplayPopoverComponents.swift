import SwiftUI

enum PopoverSectionID: Hashable, CaseIterable {
    case displays
    case scaling
    case inputs
    case appVolume
    case audio
    case windows
    case brightness
    case extensions

    static let dailySections: [PopoverSectionID] = [
        .windows, .displays, .scaling, .inputs, .appVolume, .audio, .brightness, .extensions
    ]
    static let defaultExpandedSections: Set<PopoverSectionID> = []
}

struct AccordionSection<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let systemImage: String
    @Binding var isExpanded: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: isExpanded ? 8 : 0) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.16)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 18)

                    Text(title)
                        .font(.caption.weight(.semibold))

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                content()
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .transition(.opacity)
            }
        }
        .padding(9)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(.primary.opacity(0.10), lineWidth: 1)
        }
        .clipped()
    }
}

struct ShortcutChip: View {
    let title: String
    let shortcut: AppHotKey

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            Text(shortcut.displayTitle)
                .font(.caption2.monospaced().weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(.thinMaterial, in: Capsule())
    }
}
