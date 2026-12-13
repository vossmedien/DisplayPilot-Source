import Foundation

struct ProjectTemplateRenderedEntry: Sendable {
    enum Kind: Sendable { case directory, textFile(String) }

    var relativePath: String
    var kind: Kind
}

enum ProjectTemplateRenderer {
    static func render(_ request: ProjectTemplateRequest) throws -> [ProjectTemplateRenderedEntry] {
        guard (1...ProjectTemplateDefinition.currentVersion).contains(request.template.version) else {
            throw ProjectTemplateError.unsupportedTemplateVersion(request.template.version)
        }
        guard !request.template.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !request.template.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProjectTemplateError.invalidTemplate
        }
        let projectName = try safeProjectName(request.values.projectName)
        let variables = try variables(for: request.values, requirements: request.template.variables, projectName: projectName)
        var directories = Set<String>()
        var files = [String: String]()
        var totalTextBytes = 0

        for path in request.template.directories {
            let rendered = try safeRelativePath(substitute(path, variables: variables, forPath: true))
            directories.insert(rendered)
        }
        for file in request.template.textFiles {
            let path = try safeRelativePath(substitute(file.path, variables: variables, forPath: true))
            guard files[path] == nil else { throw ProjectTemplateError.invalidTemplate }
            let contents = file.substitutesProjectValues
                ? try substitute(file.contents, variables: variables)
                : file.contents
            let byteCount = contents.lengthOfBytes(using: .utf8)
            totalTextBytes += byteCount
            guard byteCount <= 1_024 * 1_024, totalTextBytes <= 16 * 1_024 * 1_024 else {
                throw ProjectTemplateError.invalidTemplate
            }
            files[path] = contents
            addParentDirectories(of: path, to: &directories)
        }
        guard !files.isEmpty || !directories.isEmpty,
              files.count + directories.count <= 240 else { throw ProjectTemplateError.invalidTemplate }
        guard !files.keys.contains(where: directories.contains) else { throw ProjectTemplateError.invalidTemplate }
        for file in files.keys where directories.contains(where: { file.hasPrefix("\($0)/") }) {
            guard !files.keys.contains(where: { $0 != file && $0.hasPrefix("\(file)/") }) else {
                throw ProjectTemplateError.invalidTemplate
            }
        }

        let sortedDirectories = directories.sorted { pathDepth($0) == pathDepth($1) ? $0 < $1 : pathDepth($0) < pathDepth($1) }
        return sortedDirectories.map { ProjectTemplateRenderedEntry(relativePath: $0, kind: .directory) }
            + files.keys.sorted().compactMap { path in
                files[path].map { ProjectTemplateRenderedEntry(relativePath: path, kind: .textFile($0)) }
            }
    }

    static func safeProjectName(_ value: String) throws -> String {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count <= 120, isSafeComponent(name), name != ".", name != ".." else {
            throw ProjectTemplateError.invalidProjectName
        }
        return name
    }

    static func safeRelativePath(_ value: String) throws -> String {
        let components = value.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !components.isEmpty, components.count <= 16, value.utf8.count <= 1_024,
              components.allSatisfy(isSafeComponent) else {
            throw ProjectTemplateError.unsafePath(value)
        }
        return components.joined(separator: "/")
    }

    private static func variables(
        for values: ProjectTemplateValues,
        requirements: [ProjectTemplateVariable],
        projectName: String
    ) throws -> [String: String] {
        var result = [
            "PROJECT_NAME": projectName,
            "PROJECT_SLUG": slug(for: projectName)
        ]
        var requirementsByKey = [String: ProjectTemplateVariable]()
        for requirement in requirements {
            guard isSafeVariableName(requirement.key), !requirement.title.isEmpty,
                  result[requirement.key] == nil, requirementsByKey[requirement.key] == nil else {
                throw ProjectTemplateError.invalidTemplate
            }
            requirementsByKey[requirement.key] = requirement
        }
        for (key, value) in values.values {
            guard requirementsByKey[key] != nil, result[key] == nil, value.count <= 2_048,
                  !value.contains("\0") else {
                throw ProjectTemplateError.invalidVariable(key)
            }
            result[key] = value
        }
        for requirement in requirements where requirement.isRequired && result[requirement.key] == nil {
            throw ProjectTemplateError.missingVariable(requirement.key)
        }
        return result
    }

    private static func substitute(
        _ source: String,
        variables: [String: String],
        forPath: Bool = false
    ) throws -> String {
        var result = ""
        var remainder = source[...]
        while let start = remainder.range(of: "{{") {
            result += remainder[..<start.lowerBound]
            let afterStart = remainder[start.upperBound...]
            guard let end = afterStart.range(of: "}}") else { throw ProjectTemplateError.invalidTemplate }
            let key = String(afterStart[..<end.lowerBound])
            guard let value = variables[key] else { throw ProjectTemplateError.missingVariable(key) }
            guard !forPath || isSafeComponent(value) else { throw ProjectTemplateError.invalidVariable(key) }
            result += value
            remainder = afterStart[end.upperBound...]
        }
        result += remainder
        return result
    }

    private static func addParentDirectories(of path: String, to directories: inout Set<String>) {
        var components = path.split(separator: "/").map(String.init)
        _ = components.popLast()
        while !components.isEmpty {
            directories.insert(components.joined(separator: "/"))
            _ = components.popLast()
        }
    }

    private static func pathDepth(_ path: String) -> Int { path.split(separator: "/").count }

    private static func slug(for name: String) -> String {
        let parts = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        let value = parts.map(String.init).joined(separator: "-")
        return value.isEmpty ? "project" : String(value.prefix(80))
    }

    private static func isSafeComponent(_ value: String) -> Bool {
        !value.isEmpty && value != "." && value != ".." && value.count <= 120 &&
            !value.contains("/") && !value.contains("\\") && !value.contains("\0") &&
            !value.contains("\r") && !value.contains("\n")
    }

    private static func isSafeVariableName(_ value: String) -> Bool {
        guard value.count >= 2, value.count <= 64, value.first?.isLetter == true else { return false }
        return value.allSatisfy { $0.isUppercase || $0.isNumber || $0 == "_" }
    }
}
