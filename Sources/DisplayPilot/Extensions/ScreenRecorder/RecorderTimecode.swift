import Foundation
import SwiftUI

enum RecorderTimecode {
    static func format(milliseconds: Int64) -> String {
        let value = max(milliseconds, 0)
        let hours = value / 3_600_000
        let minutes = (value % 3_600_000) / 60_000
        let seconds = (value % 60_000) / 1_000
        let remainder = value % 1_000
        if hours > 0 {
            return String(format: "%02lld:%02lld:%02lld.%03lld", hours, minutes, seconds, remainder)
        }
        return String(format: "%02lld:%02lld.%03lld", minutes, seconds, remainder)
    }

    static func parse(_ input: String) -> Int64? {
        let normalized = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        let components = normalized.split(separator: ":", omittingEmptySubsequences: false)
        guard components.count == 2 || components.count == 3 else { return nil }

        let hours: Int64
        let minutes: Int64
        let secondsComponent: Substring
        if components.count == 3 {
            guard let parsedHours = unsignedInteger(components[0]),
                  let parsedMinutes = unsignedInteger(components[1]),
                  parsedMinutes < 60
            else { return nil }
            hours = parsedHours
            minutes = parsedMinutes
            secondsComponent = components[2]
        } else {
            guard let parsedMinutes = unsignedInteger(components[0]) else { return nil }
            hours = 0
            minutes = parsedMinutes
            secondsComponent = components[1]
        }

        let secondsParts = secondsComponent.split(
            separator: ".",
            maxSplits: 1,
            omittingEmptySubsequences: false
        )
        guard let seconds = unsignedInteger(secondsParts[0]), seconds < 60 else { return nil }
        let milliseconds: Int64
        if secondsParts.count == 2 {
            let fraction = secondsParts[1]
            guard (1...3).contains(fraction.count),
                  let parsedFraction = unsignedInteger(fraction)
            else { return nil }
            switch fraction.count {
            case 1: milliseconds = parsedFraction * 100
            case 2: milliseconds = parsedFraction * 10
            default: milliseconds = parsedFraction
            }
        } else {
            milliseconds = 0
        }

        let (hourMilliseconds, hourOverflow) = hours.multipliedReportingOverflow(by: 3_600_000)
        let (minuteMilliseconds, minuteOverflow) = minutes.multipliedReportingOverflow(by: 60_000)
        let (secondMilliseconds, secondOverflow) = seconds.multipliedReportingOverflow(by: 1_000)
        guard !hourOverflow, !minuteOverflow, !secondOverflow else { return nil }
        let (hoursAndMinutes, firstAdditionOverflow) = hourMilliseconds.addingReportingOverflow(minuteMilliseconds)
        let (throughSeconds, secondAdditionOverflow) = hoursAndMinutes.addingReportingOverflow(secondMilliseconds)
        let (result, finalAdditionOverflow) = throughSeconds.addingReportingOverflow(milliseconds)
        guard !firstAdditionOverflow, !secondAdditionOverflow, !finalAdditionOverflow else { return nil }
        return result
    }

    private static func unsignedInteger(_ component: Substring) -> Int64? {
        guard !component.isEmpty, component.allSatisfy(\.isNumber),
              !component.contains(where: { !$0.isASCII })
        else { return nil }
        return Int64(component)
    }
}

struct RecorderTimecodeField: View {
    let label: String
    @Binding var milliseconds: Int64
    @Binding var isInputValid: Bool
    @State private var text: String
    @FocusState private var isFocused: Bool

    init(label: String, milliseconds: Binding<Int64>, isInputValid: Binding<Bool>) {
        self.label = label
        _milliseconds = milliseconds
        _isInputValid = isInputValid
        _text = State(initialValue: RecorderTimecode.format(milliseconds: milliseconds.wrappedValue))
    }

    var body: some View {
        TextField(label, text: $text)
            .frame(width: 116)
            .font(.body.monospacedDigit())
            .focused($isFocused)
            .textFieldStyle(.roundedBorder)
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .stroke(isInputValid ? Color.clear : Color.red, lineWidth: 1)
            }
            .accessibilityLabel(label)
            .help(L10n.string(
                "recorder.timecode.help",
                "Format: MM:SS.mmm oder HH:MM:SS.mmm"
            ))
            .onChange(of: text) { _, value in
                guard isFocused else { return }
                if let parsed = RecorderTimecode.parse(value) {
                    isInputValid = true
                    milliseconds = parsed
                } else {
                    isInputValid = false
                }
            }
            .onChange(of: milliseconds) { _, value in
                guard !isFocused else { return }
                text = RecorderTimecode.format(milliseconds: value)
                isInputValid = true
            }
            .onChange(of: isFocused) { _, focused in
                guard !focused else { return }
                if let parsed = RecorderTimecode.parse(text) {
                    milliseconds = parsed
                    text = RecorderTimecode.format(milliseconds: parsed)
                } else {
                    text = RecorderTimecode.format(milliseconds: milliseconds)
                }
                isInputValid = true
            }
    }
}
