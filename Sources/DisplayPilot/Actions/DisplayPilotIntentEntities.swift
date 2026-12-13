import AppIntents
import Foundation

private func actionSnapshots(
    kind: DisplayPilotActionEntitySnapshot.Kind
) async -> [DisplayPilotActionEntitySnapshot] {
    await MainActor.run { DisplayPilotActionRuntime.shared.entities(kind: kind) }
}

struct DisplayPilotWorkspaceEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Workspace")
    static let defaultQuery = DisplayPilotWorkspaceQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct DisplayPilotWorkspaceQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [DisplayPilotWorkspaceEntity] {
        await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async -> [DisplayPilotWorkspaceEntity] {
        await actionSnapshots(kind: .workspace).map { .init(id: $0.id, name: $0.title) }
    }
}

struct DisplayPilotDisplayPresetEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Display-Preset")
    static let defaultQuery = DisplayPilotDisplayPresetQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct DisplayPilotDisplayPresetQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [DisplayPilotDisplayPresetEntity] {
        await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async -> [DisplayPilotDisplayPresetEntity] {
        DisplayPreset.all.map { .init(id: $0.id, name: $0.title) }
    }
}

struct DisplayPilotWindowLayoutEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Fensterlayout")
    static let defaultQuery = DisplayPilotWindowLayoutQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct DisplayPilotWindowLayoutQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [DisplayPilotWindowLayoutEntity] {
        await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async -> [DisplayPilotWindowLayoutEntity] {
        await actionSnapshots(kind: .windowLayout).map { .init(id: $0.id, name: $0.title) }
    }
}

struct DisplayPilotWindowEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Fenster")
    static let defaultQuery = DisplayPilotWindowQuery()
    let id: String
    let name: String
    let applicationName: String?
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: applicationName.map { "\($0)" })
    }
}

struct DisplayPilotWindowQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [DisplayPilotWindowEntity] {
        await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async -> [DisplayPilotWindowEntity] {
        await actionSnapshots(kind: .window).map {
            .init(id: $0.id, name: $0.title, applicationName: $0.subtitle)
        }
    }
}

struct DisplayPilotAutomationEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Automation")
    static let defaultQuery = DisplayPilotAutomationQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct DisplayPilotAutomationQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [DisplayPilotAutomationEntity] {
        await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async -> [DisplayPilotAutomationEntity] {
        await actionSnapshots(kind: .automation).map { .init(id: $0.id, name: $0.title) }
    }
}

struct DisplayPilotInputProfileEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Monitor-Input")
    static let defaultQuery = DisplayPilotInputProfileQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct DisplayPilotInputProfileQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [DisplayPilotInputProfileEntity] {
        await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async -> [DisplayPilotInputProfileEntity] {
        await actionSnapshots(kind: .inputProfile).map { .init(id: $0.id, name: $0.title) }
    }
}
