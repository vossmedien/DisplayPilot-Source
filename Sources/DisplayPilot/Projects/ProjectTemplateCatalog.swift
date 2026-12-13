import Foundation

enum ProjectTemplateCatalog {
    static let websiteStarter = ProjectTemplateDefinition(
        id: "displaypilot.website-starter.v1",
        title: L10n.string("project.template.website.title", "Website"),
        summary: L10n.string("project.template.website.summary", "Eine kleine Website-Struktur mit neutralen Startertexten."),
        variables: [
            ProjectTemplateVariable(key: "CLIENT_NAME", title: L10n.string("project.template.variable.client", "Kunde")),
            ProjectTemplateVariable(key: "PROJECT_GOAL", title: L10n.string("project.template.variable.goal", "Projektziel"))
        ],
        directories: ["assets", "content", "public"],
        textFiles: [
            ProjectTemplateTextFile(
                path: "README.md",
                contents: L10n.string("project.template.website.readme", "# {{PROJECT_NAME}}\n\nProjektstart für {{CLIENT_NAME}}.\n")
            ),
            ProjectTemplateTextFile(
                path: "content/brief.md",
                contents: L10n.string("project.template.website.brief", "# Briefing\n\nKunde: {{CLIENT_NAME}}\nZiel: {{PROJECT_GOAL}}\n")
            ),
            ProjectTemplateTextFile(
                path: "public/index.html",
                contents: L10n.string("project.template.website.index", "<!doctype html>\n<html lang=\"de\"><head><meta charset=\"utf-8\"><title>{{PROJECT_NAME}}</title></head><body><main><h1>{{PROJECT_NAME}}</h1></main></body></html>\n")
            )
        ]
    )

    static let designStarter = ProjectTemplateDefinition(
        id: "displaypilot.design-starter.v1",
        title: L10n.string("project.template.design.title", "Design"),
        summary: L10n.string("project.template.design.summary", "Eine strukturierte Ablage für Design, Inhalte und Übergabe."),
        variables: [
            ProjectTemplateVariable(key: "CLIENT_NAME", title: L10n.string("project.template.variable.client", "Kunde")),
            ProjectTemplateVariable(key: "PROJECT_GOAL", title: L10n.string("project.template.variable.goal", "Projektziel"))
        ],
        directories: ["assets", "concept", "exports", "references"],
        textFiles: [
            ProjectTemplateTextFile(
                path: "README.md",
                contents: L10n.string("project.template.design.readme", "# {{PROJECT_NAME}}\n\nDesignprojekt für {{CLIENT_NAME}}.\n")
            ),
            ProjectTemplateTextFile(
                path: "concept/notes.md",
                contents: L10n.string("project.template.design.notes", "# Konzeptnotizen\n\nProjektziel: {{PROJECT_GOAL}}\n")
            ),
            ProjectTemplateTextFile(
                path: "exports/README.md",
                contents: L10n.string("project.template.design.exports", "Hier liegen freigegebene Übergaben.\n")
            )
        ]
    )

    static let starters = [websiteStarter, designStarter]
}
