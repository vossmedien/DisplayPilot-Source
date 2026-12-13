import SwiftUI

/// Synthetic examples only. Never resolves a display, window or clipboard payload.
struct FeatureSetupIllustration: View {
    let page: FeatureSetupPage
    var feature: DisplayPilotFeatureDescriptor? = nil

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 22)
                    .fill(LinearGradient(colors: [.purple.opacity(0.16), .blue.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing))
                illustration.padding(20)
            }
            .frame(height: 158)
            .accessibilityHidden(true)
            Text(L10n.string("onboarding.illustration.example", "Schematische Vorschau · Beispieldaten"))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var illustration: some View {
        switch page {
        case .welcome, .displays:
            HStack(alignment: .bottom, spacing: 16) {
                monitor(symbol: feature?.systemImage ?? "sun.max.fill", width: 125, height: 80)
                monitor(symbol: "slider.vertical.3", width: 156, height: 100)
                monitor(symbol: "speaker.wave.2.fill", width: 82, height: 100)
            }
        case .windows:
            ZStack(alignment: .bottom) {
                HStack(spacing: 8) {
                    exampleWindow(color: .purple, symbol: feature?.systemImage ?? "doc.text", width: 145)
                    exampleWindow(color: .blue, symbol: "chart.bar.xaxis", width: 145)
                }
                .padding(12)
                .background(.background, in: RoundedRectangle(cornerRadius: 12))
                HStack(spacing: 8) {
                    ForEach(0..<3) { index in
                        RoundedRectangle(cornerRadius: 5).fill(index == 1 ? Color.purple : Color.blue.opacity(0.4))
                            .frame(width: 32, height: 22)
                    }
                }
                .padding(9)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
                .offset(y: 12)
            }
        case .clipboard:
            HStack(spacing: 10) {
                exampleWindow(color: .purple, symbol: feature?.systemImage ?? "text.alignleft", width: 100)
                exampleWindow(color: .blue, symbol: "photo", width: 100)
                exampleWindow(color: .purple, symbol: "link", width: 100)
            }
        case .tools:
            HStack(spacing: 12) {
                ForEach(Array([feature?.systemImage ?? "command", "record.circle", "eyedropper", "shield.lefthalf.filled"].enumerated()), id: \.offset) { _, symbol in
                    Image(systemName: symbol).font(.system(size: 27, weight: .medium))
                        .foregroundStyle(.purple)
                        .frame(width: 62, height: 62)
                        .background(.background, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        case .permissions, .summary:
            HStack(spacing: 24) {
                Image(systemName: page == .permissions ? "hand.raised.fill" : "checkmark.seal.fill")
                    .font(.system(size: 56, weight: .medium)).foregroundStyle(.purple.gradient)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(0..<3) { index in
                        HStack {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.purple)
                            Capsule().fill(Color.purple.opacity(0.18)).frame(width: CGFloat(140 - index * 22), height: 8)
                        }
                    }
                }
            }
        }
    }

    private func monitor(symbol: String, width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            Image(systemName: symbol).font(.system(size: 26, weight: .light))
                .foregroundStyle(.purple)
                .frame(width: width, height: height)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.purple.opacity(0.2), lineWidth: 3))
            Rectangle().fill(.purple.opacity(0.3)).frame(width: 9, height: 8)
            Capsule().fill(.purple.opacity(0.3)).frame(width: 46, height: 4)
        }
    }

    private func exampleWindow(color: Color, symbol: String, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 3) {
                ForEach(0..<3) { _ in Circle().fill(color.opacity(0.4)).frame(width: 4, height: 4) }
            }
            Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(color)
                .frame(maxWidth: .infinity)
            Capsule().fill(color.opacity(0.25)).frame(height: 4)
            Capsule().fill(color.opacity(0.15)).frame(width: width * 0.5, height: 4)
        }
        .padding(12).frame(width: width, height: 94)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(color.opacity(0.3)))
    }
}

struct FeatureSetupPreview: View {
    let descriptor: DisplayPilotFeatureDescriptor
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label(descriptor.title, systemImage: descriptor.systemImage).font(.title2.bold())
                .accessibilityIdentifier("feature-setup-preview")
            FeatureSetupIllustration(page: FeatureSetupPage.containing(descriptor), feature: descriptor)
            Text(descriptor.summary).fixedSize(horizontal: false, vertical: true)
            Label(descriptor.energyProfile.title, systemImage: descriptor.energyProfile.systemImage)
                .font(.callout).foregroundStyle(.secondary)
            if !descriptor.permissions.isEmpty {
                ForEach(descriptor.permissions.sorted { $0.kind.rawValue < $1.kind.rawValue }, id: \.self) { permission in
                    Text("\(permission.kind.title) · \(permission.scope.title)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                Button(L10n.string("common.close", "Schließen"), action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("feature-setup-preview-close")
            }
        }
        .padding(28).frame(width: 480)
    }
}
