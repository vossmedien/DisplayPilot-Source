import Foundation

/// Resolves the effective Clipboard feature state at the operation boundary.
/// The provider intentionally remains live so persisted Pro configuration does
/// not authorize work after a feature, tier or entitlement has been revoked.
typealias ClipboardFeatureRuntimeAccessProvider = @MainActor @Sendable (DisplayPilotFeatureID) -> Bool
