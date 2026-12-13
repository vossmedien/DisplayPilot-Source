import AppKit
import CryptoKit
import Foundation

extension MoomPreferenceImporter {
    static func normalizedWindowFrame(_ windowFrame: CGRect, in screenFrame: CGRect) -> CodableRect {
        let width = windowFrame.width / screenFrame.width
        let height = windowFrame.height / screenFrame.height
        let x = (windowFrame.minX - screenFrame.minX) / screenFrame.width
        let y = (windowFrame.minY - screenFrame.minY) / screenFrame.height
        return normalizedRect(x: x, y: y, width: width, height: height)
    }

    static func normalizedRect(x: Double, y: Double, width: Double, height: Double) -> CodableRect {
        let safeWidth = min(max(width, 0.01), 1)
        let safeHeight = min(max(height, 0.01), 1)
        return CodableRect(
            x: min(max(x, 0), 1 - safeWidth),
            y: min(max(y, 0), 1 - safeHeight),
            width: safeWidth,
            height: safeHeight
        )
    }

    static func parseRect(_ value: Any?) -> CGRect? {
        guard let rawValue = cleanString(value) else {
            return nil
        }

        let rect = NSRectFromString(rawValue)
        guard rect.origin.x.isFinite,
              rect.origin.y.isFinite,
              rect.size.width.isFinite,
              rect.size.height.isFinite
        else {
            return nil
        }

        return rect
    }

    static func isUsableRelativeRect(_ rect: CGRect) -> Bool {
        isUsableWindowRect(rect) &&
            rect.width <= 1.2 &&
            rect.height <= 1.2 &&
            rect.minX < 1 &&
            rect.minY < 1
    }

    static func isUsableScreenRect(_ rect: CGRect) -> Bool {
        rect.width > 0 && rect.height > 0
    }

    static func isUsableWindowRect(_ rect: CGRect) -> Bool {
        rect.width > 0 && rect.height > 0
    }

    static func controlTitle(in control: [String: Any], fallbackIndex: Int) -> String {
        cleanString(control["Title"]) ?? L10n.format("migration.moom.presetFallbackName", "Moom Position %d", fallbackIndex + 1)
    }

    static func snapshotTitle(in control: [String: Any], fallbackIndex: Int) -> String {
        if let title = cleanString(control["Title"]) {
            return L10n.format("migration.moom.layoutName", "%@ Layout", title)
        }

        return L10n.format("migration.moom.layoutFallbackName", "Moom Layout %d", fallbackIndex + 1)
    }

    static func cleanString(_ value: Any?) -> String? {
        guard let value = value as? String else {
            return nil
        }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func stableTitleHash(_ title: String) -> String {
        let digest = SHA256.hash(data: Data(title.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func installedVersion() -> String? {
        let url = URL(fileURLWithPath: "/Applications/Moom.app/Contents/Info.plist")
        guard
            let data = try? Data(contentsOf: url),
            let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
            let dictionary = plist as? [String: Any]
        else {
            return nil
        }

        return dictionary["CFBundleShortVersionString"] as? String
    }
}
