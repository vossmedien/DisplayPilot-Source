import AppKit
import SwiftUI

struct AppIconView: View {
    let bundleIdentifier: String?
    let size: CGFloat
    let fallbackSystemImage: String?

    init(
        bundleIdentifier: String?,
        size: CGFloat,
        fallbackSystemImage: String? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.size = size
        self.fallbackSystemImage = fallbackSystemImage
    }

    @ViewBuilder
    var body: some View {
        if let icon = AppIconCache.shared.resolvedIcon(for: bundleIdentifier) {
            Image(nsImage: icon)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.10), radius: 2, x: 0, y: 1)
        } else if let fallbackSystemImage {
            Image(systemName: fallbackSystemImage)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: size * 0.23))
        } else {
            Image(nsImage: AppIconCache.shared.icon(for: bundleIdentifier))
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.10), radius: 2, x: 0, y: 1)
        }
    }
}

@MainActor
final class AppIconCache {
    static let shared = AppIconCache()

    private let cache = NSCache<NSString, NSImage>()
    private let fallbackIcon = NSWorkspace.shared.icon(for: .applicationBundle)

    private init() {
        cache.countLimit = 160
    }

    func icon(for bundleIdentifier: String?) -> NSImage {
        resolvedIcon(for: bundleIdentifier) ?? fallbackIcon
    }

    func resolvedIcon(for bundleIdentifier: String?) -> NSImage? {
        guard let bundleIdentifier = normalized(bundleIdentifier) else {
            return nil
        }

        let key = bundleIdentifier as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        guard let applicationURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: bundleIdentifier
        ) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: applicationURL.path)
        cache.setObject(icon, forKey: key)
        return icon
    }

    func prewarm(bundleIdentifiers: [String?]) {
        for bundleIdentifier in Set(bundleIdentifiers.compactMap(normalized)) {
            _ = icon(for: bundleIdentifier)
        }
    }

    private func normalized(_ bundleIdentifier: String?) -> String? {
        let value = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        return value?.isEmpty == false ? value : nil
    }
}
