import AppKit
import ApplicationServices
import Foundation

@MainActor
extension SmartPasteCoordinator {
    var isCleanURLFeatureEnabled: Bool {
        featureRuntimeAccessProvider(.clipboardCleanURL)
    }

    var availableFormats: [SmartPasteFormat] {
        SmartPasteFormat.allCases.filter { isFormatAvailable($0) }
    }

    func isFormatAvailable(_ format: SmartPasteFormat) -> Bool {
        format != .cleanURL || isCleanURLFeatureEnabled
    }

    func cleanURLFeatureAvailabilityDidChange() {
        objectWillChange.send()
        guard !isCleanURLFeatureEnabled, selectedFormat == .cleanURL else { return }
        preparationTask?.cancel()
        preparationTask = nil
        restorePendingPasteboardIfNeeded()
        preview = nil
        isProcessing = false
        selectedFormat = .automatic
        error = SmartPasteError.cleanURLUnavailable.localizedDescription
    }

    func destinationForPresentation() -> PasteDestinationContext? {
        if let current = destinationCapture.captureBaseDestinationImmediately(),
           current.processIdentifier != ProcessInfo.processInfo.processIdentifier,
           !SmartPasteInvocationSurfacePolicy.preservesPreviousDestination(
               for: current.bundleIdentifier
           ) {
            rememberedDestination = current
            rememberedAt = Date()
            return current
        }
        guard let rememberedDestination,
              Date().timeIntervalSince(rememberedAt ?? .distantPast) <= 120 else { return nil }
        return rememberedDestination
    }

    func scheduleDestinationRefresh() {
        guard !isSessionSecuritySuspended else { return }
        destinationRefreshTask?.cancel()
        destinationRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            self?.rememberCurrentDestination()
        }
    }

    func activateDestinationForInspection(_ destination: PasteDestinationContext) -> Bool {
        guard let application = NSRunningApplication(processIdentifier: destination.processIdentifier),
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return false }
        application.unhide()
        let activated = application.activate(options: [])
        let applicationElement = AXUIElementCreateApplication(destination.processIdentifier)
        let frontmostResult = AXUIElementSetAttributeValue(
            applicationElement,
            kAXFrontmostAttribute as CFString,
            kCFBooleanTrue
        )
        DisplayPilotLog.clipboard.info(
            "Smart Paste activated destination bundle=\(destination.bundleIdentifier ?? "<unknown>", privacy: .public) appResult=\(activated, privacy: .public) axResult=\(frontmostResult.rawValue, privacy: .public)"
        )
        return activated || frontmostResult == .success
    }

    func suggestedFormat(for target: SmartPasteTargetKind, text: String) -> SmartPasteFormat {
        switch target {
        case .terminal: return .plainText
        case .ide:
            if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") { return .prettyJSON }
            if text.contains("https://") || text.contains("http://") { return .markdownLink }
            return .codeBlock
        case .mail: return .cleanWhitespace
        case .browserForm: return .plainText
        case .textEditor: return .cleanWhitespace
        case .spreadsheet: return .listTSV
        case .other: return .plainText
        }
    }

    func deterministicOperation(for format: SmartPasteFormat) throws -> ClipboardTransformationOperation {
        guard isFormatAvailable(format) else { throw SmartPasteError.cleanURLUnavailable }
        return switch format {
        case .automatic, .plainText: .plainText
        case .cleanWhitespace: .cleanWhitespace
        case .uppercase: .uppercase
        case .lowercase: .lowercase
        case .prettyJSON: .prettyJSON
        case .minifiedJSON: .minifiedJSON
        case .markdownLink: .markdownLink
        case .urlEncoded: .urlEncode
        case .cleanURL: .cleanURL(
            excludedDomains: settingsStore.settings.clipboard.hygiene.cleanURLExcludedDomains
        )
        case .joinLines: .join(separator: "\n")
        case .joinComma: .join(separator: ", ")
        case .joinTab: .join(separator: "\t")
        case .listCSV: .listToCSV
        case .listTSV: .listToTSV
        case .ocrTableTSV: .ocrTableToTSV
        case .codeBlock: .codeBlock(language: nil)
        case .translate, .shorten, .summarize, .professionalTone: .plainText
        }
    }

    func shouldWriteTabularText(for context: SmartPasteTargetContext) -> Bool {
        guard context.kind == .spreadsheet else { return false }
        switch selectedFormat {
        case .listTSV, .ocrTableTSV, .joinTab:
            return true
        default:
            return false
        }
    }
}

extension SmartPasteFormat {
    var localizedTitle: String {
        switch self {
        case .automatic: L10n.string("smartPaste.format.automatic", "Automatisch")
        case .plainText: L10n.string("smartPaste.format.plainText", "Reiner Text")
        case .cleanWhitespace: L10n.string("smartPaste.format.cleanWhitespace", "Whitespace bereinigen")
        case .uppercase: L10n.string("smartPaste.format.uppercase", "GROSSBUCHSTABEN")
        case .lowercase: L10n.string("smartPaste.format.lowercase", "kleinbuchstaben")
        case .prettyJSON: L10n.string("smartPaste.format.prettyJSON", "JSON formatieren")
        case .minifiedJSON: L10n.string("smartPaste.format.minifiedJSON", "JSON minimieren")
        case .markdownLink: L10n.string("smartPaste.format.markdownLink", "Markdown-Link")
        case .urlEncoded: L10n.string("smartPaste.format.urlEncoded", "URL-Encoding")
        case .cleanURL: L10n.string("smartPaste.format.cleanURL", "Clean URL")
        case .joinLines: L10n.string("smartPaste.format.joinLines", "Mit Zeilen verbinden")
        case .joinComma: L10n.string("smartPaste.format.joinComma", "Mit Komma verbinden")
        case .joinTab: L10n.string("smartPaste.format.joinTab", "Mit Tab verbinden")
        case .listCSV: L10n.string("smartPaste.format.listCSV", "Liste als CSV")
        case .listTSV: L10n.string("smartPaste.format.listTSV", "Liste als TSV")
        case .ocrTableTSV: L10n.string("smartPaste.format.ocrTableTSV", "OCR-Tabelle als TSV")
        case .codeBlock: L10n.string("smartPaste.format.codeBlock", "Codeblock")
        case .translate: L10n.string("smartPaste.format.translate", "Übersetzen")
        case .shorten: L10n.string("smartPaste.format.shorten", "Kürzen")
        case .summarize: L10n.string("smartPaste.format.summarize", "Zusammenfassen")
        case .professionalTone: L10n.string("smartPaste.format.professionalTone", "Professioneller Ton")
        }
    }
}
