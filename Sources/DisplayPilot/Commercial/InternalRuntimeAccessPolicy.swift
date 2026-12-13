import Foundation

/// Restricts fixture, probe and other internal runtime entry points to builds
/// that are explicitly intended for local or QA use.
enum InternalRuntimeAccessPolicy {
    static func allows(
        profile: DistributionProfile = .current,
        bundle: Bundle = .main
    ) -> Bool {
        if profile.allowsRuntimeOverrides {
            return true
        }

        #if DEBUG
        return profile.flavor == .direct &&
            bundle.object(forInfoDictionaryKey: "DisplayPilotLocalProductAccess") as? Bool == true
        #else
        return false
        #endif
    }
}
