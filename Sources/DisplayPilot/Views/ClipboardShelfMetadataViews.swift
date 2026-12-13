import SwiftUI

struct ClipboardShelfSourceIcon: View {
    let bundleIdentifier: String?
    let applicationName: String?
    let confidence: ClipboardSourceConfidence

    var body: some View {
        Group {
            if let descriptor = ClipboardSourceIconDescriptor.resolve(bundleIdentifier: bundleIdentifier) {
                Image(systemName: descriptor.systemImage)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(descriptor.tint)
                    .frame(width: 18, height: 18)
                    .background(descriptor.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 5))
            } else {
                AppIconView(bundleIdentifier: bundleIdentifier, size: 18)
            }
        }
            .frame(width: 18, height: 18)
            .fixedSize()
            .help(help)
            .accessibilityHidden(true)
    }

    private var help: String {
        let sourceName = applicationName
            ?? L10n.string("clipboard.source.unknown", "Unbekannte App")
        var components = [L10n.format("clipboard.shelf.card.source", "Quelle: %@", sourceName)]
        if applicationName != nil, !confidence.isVerifiedForPresentation {
            components.append(confidence.localizedPresentationDetail)
        }
        return components.joined(separator: "\n")
    }
}

struct ClipboardSourceIconDescriptor {
    var systemImage: String
    var tint: Color

    static func resolve(bundleIdentifier: String?) -> ClipboardSourceIconDescriptor? {
        guard let bundleIdentifier = bundleIdentifier?.lowercased() else { return nil }
        if bundleIdentifier.contains("color-sampler") {
            return ClipboardSourceIconDescriptor(systemImage: "eyedropper.halffull", tint: .orange)
        }
        if bundleIdentifier.contains("screen-text-capture") {
            return ClipboardSourceIconDescriptor(systemImage: "text.viewfinder", tint: .blue)
        }
        if bundleIdentifier.contains("screenshot-clipper") {
            return ClipboardSourceIconDescriptor(systemImage: "rectangle.dashed", tint: .cyan)
        }
        return nil
    }
}

struct ClipboardShelfMetadataBadge: View {
    let title: String
    let systemImage: String
    let help: String
    @State private var isHovered = false

    var body: some View {
        Label(title, systemImage: systemImage)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 5)
            .frame(height: 20)
            .background(.white.opacity(isHovered ? 0.13 : 0.06), in: RoundedRectangle(cornerRadius: 5))
            .help(help)
            .onHover { isHovered = $0 }
    }
}
