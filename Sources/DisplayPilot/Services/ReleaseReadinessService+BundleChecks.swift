import Foundation

extension ReleaseReadinessService {
    func codesignDetails(for bundleURL: URL) -> String {
        do {
            let result = try processRunner.run(
                executable: "/usr/bin/codesign",
                arguments: ["-dv", "--verbose=2", bundleURL.path]
            )
            return [result.output, result.error].joined(separator: "\n")
        } catch {
            return ""
        }
    }

    func gatekeeperState(for bundleURL: URL) -> String {
        do {
            let result = try processRunner.run(
                executable: "/usr/sbin/spctl",
                arguments: ["-a", "-vv", bundleURL.path]
            )
            return result.succeeded ? "accepted" : "rejected"
        } catch {
            return "unknown"
        }
    }

    static func bundleLocation(for path: String) -> String {
        if path == "/Applications/DisplayPilot.app" {
            return "applications"
        }
        if path.hasPrefix("/Applications/") {
            return "applicationsOther"
        }
        if path.contains("/dist/") {
            return "localDist"
        }
        if path.contains("/.build/") {
            return "swiftPMBuild"
        }
        if path.hasSuffix(".app") {
            return "appBundle"
        }
        return "other"
    }
}
