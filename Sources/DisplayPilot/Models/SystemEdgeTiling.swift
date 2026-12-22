import Foundation

/// macOS Sequoia's own window tiling, which reacts to the same drag as Drag to Edge.
enum SystemEdgeTiling {
    static func isEnabled(
        preference: (String) -> Any? = { CFPreferencesCopyAppValue($0 as CFString, "com.apple.WindowManager" as CFString) }
    ) -> Bool {
        guard #available(macOS 15, *) else { return false }
        // An absent key means the macOS default, which is on.
        return ["EnableTilingByEdgeDrag", "EnableTopTilingByEdgeDrag"].contains { preference($0) as? Bool ?? true }
    }
}
