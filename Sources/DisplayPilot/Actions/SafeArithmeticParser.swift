import AppKit
import Foundation
import UniformTypeIdentifiers

struct SafeArithmeticParser {
    private enum Token: Equatable {
        case number(Double), plus, minus, multiply, divide, power, left, right, end
    }

    private var tokens: [Token] = []
    private var index = 0

    init(_ input: String) throws {
        tokens = try Self.tokenize(input)
    }

    mutating func parse() throws -> Double {
        let value = try expression()
        guard current == .end else { throw ParseError.invalid }
        return value
    }

    private mutating func expression() throws -> Double {
        var value = try term()
        while current == .plus || current == .minus {
            let operation = consume()
            let rhs = try term()
            value = operation == .plus ? value + rhs : value - rhs
        }
        return value
    }

    private mutating func term() throws -> Double {
        var value = try power()
        while current == .multiply || current == .divide {
            let operation = consume()
            let rhs = try power()
            if operation == .divide, rhs == 0 { throw ParseError.invalid }
            value = operation == .multiply ? value * rhs : value / rhs
        }
        return value
    }

    private mutating func power() throws -> Double {
        var value = try unary()
        if current == .power {
            _ = consume()
            value = Foundation.pow(value, try power())
        }
        return value
    }

    private mutating func unary() throws -> Double {
        if current == .minus { _ = consume(); return -(try unary()) }
        if current == .plus { _ = consume(); return try unary() }
        return try primary()
    }

    private mutating func primary() throws -> Double {
        if case .number(let value) = current { _ = consume(); return value }
        guard current == .left else { throw ParseError.invalid }
        _ = consume()
        let value = try expression()
        guard current == .right else { throw ParseError.invalid }
        _ = consume()
        return value
    }

    private var current: Token { tokens[index] }
    @discardableResult private mutating func consume() -> Token {
        let value = current
        index += 1
        return value
    }

    private static func tokenize(_ input: String) throws -> [Token] {
        var result: [Token] = []
        var index = input.startIndex
        while index < input.endIndex {
            let character = input[index]
            if character.isWhitespace { index = input.index(after: index); continue }
            if character.isNumber || character == "." || character == "," {
                let start = index
                var sawSeparator = false
                while index < input.endIndex {
                    let candidate = input[index]
                    if candidate.isNumber { index = input.index(after: index); continue }
                    if candidate == "." || candidate == ",", !sawSeparator {
                        sawSeparator = true
                        index = input.index(after: index)
                        continue
                    }
                    break
                }
                guard let number = Double(input[start..<index].replacingOccurrences(of: ",", with: ".")) else {
                    throw ParseError.invalid
                }
                result.append(.number(number))
                continue
            }
            let token: Token = switch character {
            case "+": .plus
            case "-": .minus
            case "*", "×": .multiply
            case "/", "÷": .divide
            case "^": .power
            case "(": .left
            case ")": .right
            default: throw ParseError.invalid
            }
            result.append(token)
            index = input.index(after: index)
        }
        guard result.count <= 128 else { throw ParseError.invalid }
        result.append(.end)
        return result
    }

    private enum ParseError: Error { case invalid }
}
