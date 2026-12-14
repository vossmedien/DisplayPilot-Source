import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class DisplayPilotCalculatorCommandProvider: DisplayPilotCommandProviding {
    let id = "calculator"
    private let calculator = SafeCommandCalculator()

    func commands(for context: DisplayPilotCommandSearchContext) async -> [DisplayPilotCommand] {
        guard let result = calculator.calculate(context.query) else { return [] }
        return [DisplayPilotCommand(
            id: "calculator.\(result.kind)",
            title: "\(result.displayInput) = \(result.formattedValue)",
            subtitle: L10n.string(
                "commandPalette.calculator.local",
                "Sicher lokal berechnet · Enter kopiert nur das Ergebnis"
            ),
            systemImage: "function",
            group: .calculations,
            keywords: ["calculator", "rechner", "convert", "umrechnen"],
            request: .copyGeneratedText(
                text: result.formattedValue,
                title: L10n.string("commandPalette.calculator.copyTitle", "Berechnung")
            ),
            confirmationMessage: nil,
            providerID: id
        )]
    }
}

struct SafeCommandCalculationResult: Equatable, Sendable {
    var kind: String
    var displayInput: String
    var formattedValue: String
}

struct SafeCommandCalculator: Sendable {
    func calculate(_ rawInput: String) -> SafeCommandCalculationResult? {
        let input = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...128).contains(input.count), !input.contains(where: { $0.isNewline }) else { return nil }
        if let conversion = convert(input) { return conversion }
        guard input.contains(where: { "+-*/^×÷()".contains($0) }),
              let value = evaluate(input),
              value.isFinite,
              abs(value) <= 1e100
        else { return nil }
        return .init(
            kind: "arithmetic",
            displayInput: input,
            formattedValue: formatted(value)
        )
    }

    private func evaluate(_ input: String) -> Double? {
        guard var parser = try? SafeArithmeticParser(input) else { return nil }
        return try? parser.parse()
    }

    private func convert(_ input: String) -> SafeCommandCalculationResult? {
        let pattern = #"^\s*(-?\d+(?:[.,]\d+)?)\s*([A-Za-z°]+)\s+(?:in|to|nach)\s+([A-Za-z°]+)\s*$"#
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = expression.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)),
              let valueRange = Range(match.range(at: 1), in: input),
              let sourceRange = Range(match.range(at: 2), in: input),
              let targetRange = Range(match.range(at: 3), in: input),
              let value = Double(input[valueRange].replacingOccurrences(of: ",", with: "."))
        else { return nil }
        let source = String(input[sourceRange])
        let target = String(input[targetRange])
        guard let converted = UnitTable.convert(value, from: source, to: target), converted.isFinite else { return nil }
        return .init(
            kind: "conversion",
            displayInput: input,
            formattedValue: "\(formatted(converted)) \(target)"
        )
    }

    private func formatted(_ value: Double) -> String {
        if value == 0 { return "0" }
        if abs(value) >= 1e12 || abs(value) < 1e-8 {
            return String(format: "%.8g", value)
        }
        var result = String(format: "%.10f", value)
        while result.last == "0" { result.removeLast() }
        if result.last == "." { result.removeLast() }
        return result
    }
}

