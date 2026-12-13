import Foundation

private struct ProjectTemplateCatalogDocument: Codable {
    var version = 1
    var templates: [ProjectTemplateDefinition]
}

actor ProjectTemplateCatalogStore {
    private let fileManager = FileManager.default

    func load() throws -> [ProjectTemplateDefinition] {
        let url = try storageURL()
        guard fileManager.fileExists(atPath: url.path) else { return [] }
        let data = try ProjectTemplateBoundedFileReader.read(
            from: url,
            maximumByteCount: 16 * 1_024 * 1_024
        )
        guard let document = try? JSONDecoder().decode(ProjectTemplateCatalogDocument.self, from: data),
              document.version == 1, document.templates.count <= 24,
              Set(document.templates.map(\.id)).count == document.templates.count else {
            throw ProjectTemplateError.invalidTemplate
        }
        return document.templates
    }

    func save(_ templates: [ProjectTemplateDefinition]) throws {
        guard templates.count <= 24, Set(templates.map(\.id)).count == templates.count else {
            throw ProjectTemplateError.invalidTemplate
        }
        let url = try storageURL()
        let data = try JSONEncoder().encode(ProjectTemplateCatalogDocument(templates: templates))
        guard data.count <= 16 * 1_024 * 1_024 else { throw ProjectTemplateError.invalidTemplate }
        try data.write(to: url, options: [.atomic])
    }

    private func storageURL() throws -> URL {
        guard let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw ProjectTemplateError.destinationUnavailable
        }
        let directory = base.appendingPathComponent("DisplayPilot/Projects", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("project-templates.json")
    }
}
