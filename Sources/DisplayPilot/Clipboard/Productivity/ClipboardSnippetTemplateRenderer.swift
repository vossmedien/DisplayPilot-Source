import Foundation

actor ClipboardSnippetTemplateRenderer: ClipboardSnippetRendering {
    private static let placeholderExpression = try? NSRegularExpression(pattern: #"\{\{([^{}]+)\}\}"#)

    func render(
        template: String,
        context: ClipboardSnippetRenderContext
    ) -> ClipboardSnippetRenderResult {
        let source = template as NSString
        let matches = Self.placeholderExpression?.matches(
            in: template,
            range: NSRange(location: 0, length: source.length)
        ) ?? []
        var output = ""
        var cursorPosition: Int?
        var unresolvedPrompts: [String] = []
        var location = 0

        for match in matches {
            output += source.substring(with: NSRange(location: location, length: match.range.location - location))
            let token = source.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if token == "cursor" {
                if cursorPosition == nil { cursorPosition = output.count }
            } else {
                output += replacement(for: token, context: context, unresolvedPrompts: &unresolvedPrompts)
            }
            location = match.range.location + match.range.length
        }
        output += source.substring(from: location)
        let uniquePrompts = unresolvedPrompts.reduce(into: [String]()) { result, value in
            if !result.contains(value) { result.append(value) }
        }
        return ClipboardSnippetRenderResult(
            text: output,
            cursorOffsetFromEnd: cursorPosition.map { max(output.count - $0, 0) },
            unresolvedPrompts: uniquePrompts
        )
    }

    private func replacement(
        for token: String,
        context: ClipboardSnippetRenderContext,
        unresolvedPrompts: inout [String]
    ) -> String {
        switch token {
        case "date":
            return formatted(context.now, dateStyle: .medium, timeStyle: .none, context: context)
        case "time":
            return formatted(context.now, dateStyle: .none, timeStyle: .short, context: context)
        case "clipboard":
            return context.clipboardTexts.first ?? ""
        case "app.name":
            return context.applicationName ?? ""
        case "workspace.name":
            return context.workspaceName ?? ""
        default:
            if token.hasPrefix("clipboard:"),
               let index = Int(token.dropFirst("clipboard:".count)),
               context.clipboardTexts.indices.contains(index) {
                return context.clipboardTexts[index]
            }
            if token.hasPrefix("ask:") {
                let name = token.dropFirst("ask:".count).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return "" }
                if let answer = context.answers[name] { return answer }
                unresolvedPrompts.append(name)
                return ""
            }
            return "{{\(token)}}"
        }
    }

    private func formatted(
        _ date: Date,
        dateStyle: DateFormatter.Style,
        timeStyle: DateFormatter.Style,
        context: ClipboardSnippetRenderContext
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: context.localeIdentifier)
        formatter.timeZone = TimeZone(identifier: context.timeZoneIdentifier) ?? .current
        formatter.dateStyle = dateStyle
        formatter.timeStyle = timeStyle
        return formatter.string(from: date)
    }
}
