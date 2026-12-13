import AppKit
import Foundation
import RecorderCore

enum DisplayPilotLaunchRequest: Equatable {
    private static let screenshotTargetPIDPrefix = "--ui-qa-screenshot-target-pid="
    case settings(SettingsSection)
    case popover
    case windowSwitcher
    case clipboardShelf
    case commandPalette
    case cleanURL
    case quickPanel
    case clipboardHygieneAssessmentQA
    case screenshotEditorQA
    case recorderLibraryQA
    case recorderSetupQA
    case recorderEditorQA
    case recorderTranscriptQA
    case recorderExportQA
    case recorderHubQA
    case windowTabSeedQA(bundleIdentifier: String)
    case windowTabNextQA(groupID: String)
    case windowTabLayoutRoundtripQA(groupID: String)
    case windowShakeHUDQA(bundleIdentifier: String)
    case windowLayoutRestoreQA
    case shakeReplayQA

    static func parse(arguments: [String]) -> DisplayPilotLaunchRequest? {
        if arguments.contains("--open-window-switcher") {
            return .windowSwitcher
        }
        if arguments.contains("--open-clipboard-shelf") {
            return .clipboardShelf
        }
        if arguments.contains("--open-popover") {
            return .popover
        }
        if arguments.contains("--open-command-palette") {
            return .commandPalette
        }
        if arguments.contains("--open-clean-url") {
            return .cleanURL
        }
        if arguments.contains("--open-quick-panel") {
            return .quickPanel
        }
        if arguments.contains("--run-clipboard-hygiene-assessment-qa") {
            return .clipboardHygieneAssessmentQA
        }
        if arguments.contains("--open-screenshot-editor-qa") {
            return .screenshotEditorQA
        }
        if arguments.contains("--open-recorder-editor-qa") {
            return .recorderEditorQA
        }
        if arguments.contains("--open-recorder-library-qa") {
            return .recorderLibraryQA
        }
        if arguments.contains("--open-recorder-setup-qa") {
            return .recorderSetupQA
        }
        if arguments.contains("--open-recorder-transcript-qa") {
            return .recorderTranscriptQA
        }
        if arguments.contains("--open-recorder-export-qa") {
            return .recorderExportQA
        }
        if arguments.contains("--open-recorder-hub-qa") {
            return .recorderHubQA
        }
        if arguments.contains("--ui-qa-window-layout-restore") {
            return .windowLayoutRestoreQA
        }
        if arguments.contains("--ui-qa-shake-replay") {
            return .shakeReplayQA
        }
        if let windowUIQARequest = parseWindowUIQA(arguments: arguments) {
            return windowUIQARequest
        }
        guard let argument = arguments.first(where: { $0.hasPrefix("--open-settings=") }) else {
            return nil
        }
        let rawSection = String(argument.dropFirst("--open-settings=".count))
        return SettingsNavigationPolicy.resolveDeepLink(rawSection).map(DisplayPilotLaunchRequest.settings)
    }

    static func screenshotTargetPIDForUIQA(arguments: [String]) -> pid_t? {
        arguments
            .first(where: { $0.hasPrefix(screenshotTargetPIDPrefix) })
            .flatMap { pid_t(String($0.dropFirst(screenshotTargetPIDPrefix.count))) }
    }
}
