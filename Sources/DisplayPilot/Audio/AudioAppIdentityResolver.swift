import Darwin
import Foundation

/// Resolves audio helpers without relying on their Launch Services registration.
/// Process and bundle reads run on the monitor's utility queue.
enum AudioAppIdentityResolver {
    static func resolve(processIdentifier: pid_t, responsibleProcessIdentifier: pid_t) -> AudioAppIdentity? {
        let paths = [processIdentifier, responsibleProcessIdentifier]
            .filter { $0 > 0 }
            .compactMap(executablePath(for:))
        for path in paths {
            if let appURL = enclosingApplication(of: path),
               let bundle = Bundle(url: appURL), let identifier = bundle.bundleIdentifier {
                let info = bundle.localizedInfoDictionary ?? [:]
                let name = info["CFBundleDisplayName"] as? String
                    ?? info["CFBundleName"] as? String
                    ?? bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                    ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                    ?? appURL.deletingPathExtension().lastPathComponent
                return AudioAppIdentity(
                    bundleIdentifier: identifier, name: name,
                    isRegularApp: bundle.object(forInfoDictionaryKey: "LSUIElement") as? Bool != true
                        && bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true
                )
            }
        }
        // Simulator audio may originate in a runtime extension with a generic
        // SimulatorTrampoline responsibility host, even with its window closed.
        if paths.contains(where: isSimulatorExecutable) {
            return AudioAppIdentity(bundleIdentifier: "com.apple.iphonesimulator", name: "Simulator", isRegularApp: false)
        }
        return nil
    }

    static func enclosingApplication(of executablePath: String) -> URL? {
        let components = URL(fileURLWithPath: executablePath).standardizedFileURL.pathComponents
        guard let index = components.indices.first(where: {
            components[$0].hasSuffix(".app") && $0 + 1 < components.count && components[$0 + 1] == "Contents"
        }) else { return nil }
        return URL(fileURLWithPath: NSString.path(withComponents: Array(components.prefix(index + 1))))
    }

    static func isSimulatorExecutable(_ path: String) -> Bool {
        let components = URL(fileURLWithPath: path).pathComponents
        return components.contains("CoreSimulator.framework")
            || components.contains("CoreSimulator") && components.contains(where: { $0.hasSuffix(".simruntime") })
    }

    private static func executablePath(for pid: pid_t) -> String? {
        // PROC_PIDPATHINFO_MAXSIZE is 4 * MAXPATHLEN; its SDK macro is not
        // imported into Swift because MAXPATHLEN is a C expression.
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(decoding: buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
