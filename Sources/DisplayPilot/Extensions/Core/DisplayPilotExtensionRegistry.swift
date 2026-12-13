import Foundation

actor DisplayPilotExtensionRegistry {
    typealias Factory = @Sendable () -> any DisplayPilotExtension

    private struct Registration: Sendable {
        let descriptor: DisplayPilotExtensionDescriptor
        let factory: Factory
    }

    private var registrations: [DisplayPilotExtensionID: Registration] = [:]

    func register(
        descriptor: DisplayPilotExtensionDescriptor,
        factory: @escaping Factory
    ) throws {
        guard Self.isValid(descriptor) else { throw DisplayPilotExtensionError.invalidDescriptor }
        guard registrations[descriptor.id] == nil else {
            throw DisplayPilotExtensionError.duplicateRegistration(descriptor.id)
        }
        registrations[descriptor.id] = Registration(descriptor: descriptor, factory: factory)
    }

    func descriptors() -> [DisplayPilotExtensionDescriptor] {
        registrations.values.map(\.descriptor).sorted {
            ($0.category.rawValue, $0.id.rawValue) < ($1.category.rawValue, $1.id.rawValue)
        }
    }

    func descriptor(id: DisplayPilotExtensionID) -> DisplayPilotExtensionDescriptor? {
        registrations[id]?.descriptor
    }

    func makeExtension(id: DisplayPilotExtensionID) throws -> any DisplayPilotExtension {
        guard let registration = registrations[id] else {
            throw DisplayPilotExtensionError.unavailable(id)
        }
        return registration.factory()
    }

    func removeAll() {
        registrations.removeAll(keepingCapacity: false)
    }

    static func isValid(_ descriptor: DisplayPilotExtensionDescriptor) -> Bool {
        let id = descriptor.id.rawValue
        guard descriptor.schemaVersion > 0,
              id.count <= 256,
              id.range(of: #"^[a-z0-9][a-z0-9.-]+$"#, options: .regularExpression) != nil,
              !descriptor.titleKey.isEmpty,
              !descriptor.summaryKey.isEmpty,
              !descriptor.commands.isEmpty,
              Set(descriptor.commands.map(\.id)).count == descriptor.commands.count,
              descriptor.commands.allSatisfy({ command in
                  let rawID = command.id.rawValue
                  return !rawID.isEmpty && rawID.count <= 128 &&
                      rawID.range(of: #"^[a-z0-9][a-z0-9-]+$"#, options: .regularExpression) != nil
              })
        else {
            return false
        }
        // Network is a declared capability, not proof that every extension
        // operation requires macOS Local Network access. The Recorder can open,
        // edit, and export local projects without a Hub, and HTTPS providers do
        // not use that permission at all. Conversely, asking for Local Network
        // access without declaring network capability is always invalid.
        return !descriptor.requiredPermissions.contains(.localNetwork)
            || descriptor.capabilities.contains(.network)
    }
}
