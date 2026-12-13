import Foundation
import Security

enum ClipboardCloudEntitlementReader {
    private static let containerKey = "com.apple.developer.icloud-container-identifiers"
    private static let servicesKey = "com.apple.developer.icloud-services"

    static func allowsCloudKit(containerIdentifier: String) -> Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let containers = entitlementValues(for: containerKey, task: task)
        let services = entitlementValues(for: servicesKey, task: task)
        return allowsCloudKit(
            containerIdentifier: containerIdentifier,
            containerIdentifiers: containers,
            services: services
        )
    }

    static func allowsCloudKit(
        containerIdentifier: String,
        containerIdentifiers: [String],
        services: [String]
    ) -> Bool {
        containerIdentifiers.contains(containerIdentifier)
            && (services.contains("CloudKit") || services.contains("*"))
    }

    private static func entitlementValues(for key: String, task: SecTask) -> [String] {
        var error: Unmanaged<CFError>?
        return SecTaskCopyValueForEntitlement(task, key as CFString, &error) as? [String] ?? []
    }
}
