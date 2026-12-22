import Foundation

/// Restricts fixture, probe and other internal runtime entry points to builds
/// that are explicitly intended for local or QA use.
enum InternalRuntimeAccessPolicy {
    static func allows(profile: DistributionProfile = .current) -> Bool {
        profile.allowsRuntimeOverrides
    }
}
