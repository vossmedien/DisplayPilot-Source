import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class DisplayPilotApplicationMenuCommandProvider: DisplayPilotCommandProviding {
    let id = "application-menu"
    private let permissionChecker: any PermissionChecking
    private let service: ApplicationMenuCommandService
    private var discoveryTask: Task<[ApplicationMenuCommandDescriptor], Never>?
    private var discoveryGeneration: UUID?

    init(permissionChecker: any PermissionChecking = SystemPermissionChecker()) {
        self.permissionChecker = permissionChecker
        service = ApplicationMenuCommandService(permissionChecker: permissionChecker)
    }

    func commands(for context: DisplayPilotCommandSearchContext) async -> [DisplayPilotCommand] {
        cancel()
        guard let application = context.targetApplication else { return [] }
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else {
            return [DisplayPilotCommand(
                id: "application-menu.permission",
                title: L10n.string("commandPalette.menu.permission.title", "Menübefehle aktivieren"),
                subtitle: L10n.string(
                    "commandPalette.menu.permission.detail",
                    "Bedienungshilfen-Zugriff fehlt; DisplayPilot öffnet die passende Übersicht."
                ),
                systemImage: "hand.raised",
                group: .applicationMenus,
                keywords: ["menu", "permission", "berechtigung"],
                request: .openSettings(.permissions),
                confirmationMessage: nil,
                providerID: id,
                availability: .requiresPermission(L10n.string(
                    "commandPalette.menu.permission.short",
                    "Bedienungshilfen erforderlich"
                ))
            )]
        }

        let generation = UUID()
        let task = Task.detached(priority: .userInitiated) { [service] in
            service.discover(in: application)
        }
        discoveryGeneration = generation
        discoveryTask = task
        let descriptors = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard !Task.isCancelled, discoveryGeneration == generation else { return [] }
        discoveryTask = nil
        discoveryGeneration = nil
        let needle = context.query.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: .current
        ).lowercased()
        return descriptors.filter { descriptor in
            needle.isEmpty || descriptor.path.joined(separator: " ").folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: .current
            ).lowercased().contains(needle)
        }.prefix(32).map { descriptor in
            let parentPath = descriptor.path.dropLast().joined(separator: " › ")
            return DisplayPilotCommand(
                id: "application-menu.\(application.bundleIdentifier).\(descriptor.id)",
                title: descriptor.title,
                subtitle: parentPath.isEmpty ? application.name : "\(application.name) · \(parentPath)",
                systemImage: "menubar.rectangle",
                group: .applicationMenus,
                keywords: descriptor.path,
                request: .performApplicationMenuCommand(ApplicationMenuCommandTarget(
                    processIdentifier: application.processIdentifier,
                    bundleIdentifier: application.bundleIdentifier,
                    menuPath: descriptor.path
                )),
                confirmationMessage: descriptor.isDestructive
                    ? L10n.format(
                        "commandPalette.menu.confirm",
                        "Menübefehl „%@“ in %@ wirklich ausführen?",
                        descriptor.title,
                        application.name
                    )
                    : nil,
                providerID: id
            )
        }
    }

    func cancel() {
        discoveryTask?.cancel()
        discoveryTask = nil
        discoveryGeneration = nil
    }
}

