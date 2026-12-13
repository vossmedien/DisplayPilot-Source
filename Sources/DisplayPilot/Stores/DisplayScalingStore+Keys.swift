import Foundation

extension DisplayScalingStore {
    static func profileKeys(for display: DimmableDisplay) -> [String] {
        var keys = [profileKey(for: display)]
        keys.append("display-\(display.id)")
        return Array(Set(keys))
    }

    static func cacheSignature(for displays: [DimmableDisplay]) -> [String] {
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

            return [
                String(display.id),
                display.persistentID ?? "-",
                display.isBuiltIn ? "builtIn" : "external",
                frameSignature
            ].joined(separator: "|")
        }
        .sorted()
    }
}
