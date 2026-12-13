import Foundation

extension DisplayHardwareStore {
    static func displayKey(for display: DimmableDisplay) -> String {
        display.persistentID ?? "display-\(display.id)"
    }

    static func controlID(_ feature: DDCVCPFeature, display: DimmableDisplay) -> String {
        "\(displayKey(for: display))-\(feature.rawValue)"
    }

    static func nativeBrightnessControlID(display: DimmableDisplay) -> String {
        "\(displayKey(for: display))-native-brightness"
    }

    static func cacheSignature(
        displays: [DimmableDisplay],
        scalingStore: DisplayScalingStore,
        ddcControlStatesByDisplayID: [String: [DDCControlState]]
    ) -> [String] {
        displays.map { display in
            let frame = display.frame
            let frameSignature = [
                Int(frame.origin.x.rounded()),
                Int(frame.origin.y.rounded()),
                Int(frame.width.rounded()),
                Int(frame.height.rounded())
            ]
            .map(String.init)
            .joined(separator: "x")
            let options = scalingStore.options(for: display)
            let scalingSignature = options
                .map { option in
                    [
                        option.id,
                        option.isCurrent ? "current" : "available",
                        String(Int(option.refreshRate.rounded()))
                    ].joined(separator: ":")
                }
                .joined(separator: ",")
            let ddcSignature = (ddcControlStatesByDisplayID[displayKey(for: display)] ?? [])
                .map { state in
                    [
                        String(state.feature.rawValue),
                        state.state.rawValue,
                        String(state.currentValue ?? 0),
                        String(state.maximumValue ?? 0)
                    ].joined(separator: ":")
                }
                .sorted()
                .joined(separator: ",")

            return [
                String(display.id),
                display.persistentID ?? "-",
                display.name,
                display.isBuiltIn ? "builtIn" : "external",
                frameSignature,
                scalingSignature,
                ddcSignature
            ].joined(separator: "|")
        }
        .sorted()
    }
}
