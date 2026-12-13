import AppKit
import SwiftUI

@MainActor
final class ColorSamplerHUDModel: ObservableObject {
    struct State {
        var previewImage: NSImage?
        var previewPixelSize: CGSize
        var color: ColorValue
        var formattedValue: String
        var colorSpaceName: String
        var errorMessage: String?

        static var initial: State {
            State(
                previewImage: nil,
                previewPixelSize: .zero,
                color: ColorValue(red: 0, green: 0, blue: 0),
                formattedValue: "",
                colorSpaceName: "",
                errorMessage: nil
            )
        }
    }

    @Published private(set) var state = State.initial

    func prepare() {
        state = State(
            previewImage: nil,
            previewPixelSize: .zero,
            color: state.color,
            formattedValue: "",
            colorSpaceName: L10n.string("extension.colorSampler.hud.ready", "Pixel auswählen"),
            errorMessage: nil
        )
    }

    func update(sample: ScreenColorSample, formattedValue: String) {
        state = State(
            previewImage: NSImage(
                cgImage: sample.previewImage,
                size: NSSize(width: sample.previewImage.width, height: sample.previewImage.height)
            ),
            previewPixelSize: CGSize(
                width: sample.previewImage.width,
                height: sample.previewImage.height
            ),
            color: sample.color,
            formattedValue: formattedValue,
            colorSpaceName: sample.color.sourceColorSpace,
            errorMessage: nil
        )
    }

    func show(error: Error) {
        state.errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
    }
}

struct ColorSamplerHUDView: View {
    @ObservedObject var model: ColorSamplerHUDModel

    var body: some View {
        let state = model.state
        HStack(spacing: 12) {
            ZStack {
                if let previewImage = state.previewImage {
                    Image(nsImage: previewImage)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFill()

                    ColorSamplerPixelGrid(pixelSize: state.previewPixelSize)
                } else {
                    Color.black.opacity(0.2)
                }

                Rectangle()
                    .stroke(.white.opacity(0.9), lineWidth: 1)
                    .frame(width: 13, height: 13)

                Rectangle()
                    .stroke(.black.opacity(0.8), lineWidth: 1)
                    .frame(width: 15, height: 15)
            }
            .frame(width: 106, height: 106)
            .clipped()
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(.white.opacity(0.2), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(Color(
                            red: state.color.clamped.red,
                            green: state.color.clamped.green,
                            blue: state.color.clamped.blue,
                            opacity: state.color.alpha
                        ))
                        .frame(width: 18, height: 18)
                        .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))

                    Text(state.formattedValue.isEmpty ? "…" : state.formattedValue)
                        .font(.system(.body, design: .monospaced, weight: .semibold))
                        .lineLimit(2)
                        .textSelection(.disabled)
                }

                Text(state.errorMessage ?? state.colorSpaceName)
                    .font(.caption)
                    .foregroundStyle(state.errorMessage == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                    .lineLimit(2)

                Text(L10n.string("extension.colorSampler.hud.help", "Klicken oder Return zum Kopieren · Esc zum Abbrechen"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .frame(width: 330, height: 126)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.white.opacity(0.18), lineWidth: 1)
        }
        .environment(\.colorScheme, .dark)
    }
}

private struct ColorSamplerPixelGrid: View {
    let pixelSize: CGSize

    var body: some View {
        let sampledPixelSize = pixelSize
        Canvas { @Sendable context, size in
            let columns = min(max(Int(sampledPixelSize.width.rounded()), 1), 64)
            let rows = min(max(Int(sampledPixelSize.height.rounded()), 1), 64)
            var path = Path()
            for column in 1..<columns {
                let x = size.width * CGFloat(column) / CGFloat(columns)
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
            for row in 1..<rows {
                let y = size.height * CGFloat(row) / CGFloat(rows)
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.white.opacity(0.18)), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@MainActor
final class ColorSamplerHUDPanelController {
    let model = ColorSamplerHUDModel()
    private let panel: NSPanel

    init() {
        panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 330, height: 126),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.setAccessibilityLabel(L10n.string("extension.colorSampler.hud.accessibility", "Farbpipette"))
        panel.contentView = NSHostingView(rootView: ColorSamplerHUDView(model: model))
    }

    func show(near coreGraphicsPoint: CGPoint) {
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let appKitPoint = ScreenCoordinateMapper.appKitPoint(
            fromCoreGraphics: coreGraphicsPoint,
            mainDisplayHeight: mainHeight
        )
        let screen = NSScreen.screens.first(where: { $0.frame.contains(appKitPoint) }) ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1_440, height: 900)
        var origin = CGPoint(x: appKitPoint.x + 22, y: appKitPoint.y - panel.frame.height - 22)
        if origin.x + panel.frame.width > visibleFrame.maxX { origin.x = appKitPoint.x - panel.frame.width - 22 }
        if origin.y < visibleFrame.minY { origin.y = appKitPoint.y + 22 }
        origin.x = min(max(origin.x, visibleFrame.minX + 8), visibleFrame.maxX - panel.frame.width - 8)
        origin.y = min(max(origin.y, visibleFrame.minY + 8), visibleFrame.maxY - panel.frame.height - 8)
        if hypot(panel.frame.minX - origin.x, panel.frame.minY - origin.y) >= 0.5 {
            panel.setFrameOrigin(origin)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    func hide() {
        panel.orderOut(nil)
    }
}
