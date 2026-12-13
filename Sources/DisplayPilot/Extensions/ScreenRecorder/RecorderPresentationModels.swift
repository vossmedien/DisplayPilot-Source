import Foundation
import RecorderCore

enum RecorderCanvasBackground: String, Codable, CaseIterable, Identifiable, Sendable {
    case transparent
    case graphite
    case midnight
    case paper
    case ocean

    var id: String { rawValue }
}

enum RecorderPreferredExportProfile: String, Codable, CaseIterable, Identifiable, Sendable {
    case mp4
    case mov
    case gif

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mp4: "MP4"
        case .mov: "MOV"
        case .gif: "GIF"
        }
    }
}

struct RecorderPresentationPreset: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var canvasBackground: RecorderCanvasBackground
    var paddingFraction: Double
    var cornerRadiusFraction: Double
    var shadowStrength: Double
    var webcamPositionX: Double
    var webcamPositionY: Double
    var webcamScale: Double
    var webcamCropTop: Double
    var webcamCropLeading: Double
    var webcamCropBottom: Double
    var webcamCropTrailing: Double
    var cursorHaloDiameter: Double
    var showsClickHighlight: Bool
    var baseZoomScale: Double
    var preferredExportProfile: RecorderPreferredExportProfile

    init(
        id: String = UUID().uuidString.lowercased(),
        name: String,
        canvasBackground: RecorderCanvasBackground = .transparent,
        paddingFraction: Double = 0,
        cornerRadiusFraction: Double = 0,
        shadowStrength: Double = 0,
        webcamPositionX: Double = 0.82,
        webcamPositionY: Double = 0.78,
        webcamScale: Double = 1,
        webcamCropTop: Double = 0,
        webcamCropLeading: Double = 0,
        webcamCropBottom: Double = 0,
        webcamCropTrailing: Double = 0,
        cursorHaloDiameter: Double = 38,
        showsClickHighlight: Bool = true,
        baseZoomScale: Double = 1,
        preferredExportProfile: RecorderPreferredExportProfile = .mp4
    ) {
        self.id = id
        self.name = name
        self.canvasBackground = canvasBackground
        self.paddingFraction = paddingFraction
        self.cornerRadiusFraction = cornerRadiusFraction
        self.shadowStrength = shadowStrength
        self.webcamPositionX = webcamPositionX
        self.webcamPositionY = webcamPositionY
        self.webcamScale = webcamScale
        self.webcamCropTop = webcamCropTop
        self.webcamCropLeading = webcamCropLeading
        self.webcamCropBottom = webcamCropBottom
        self.webcamCropTrailing = webcamCropTrailing
        self.cursorHaloDiameter = cursorHaloDiameter
        self.showsClickHighlight = showsClickHighlight
        self.baseZoomScale = baseZoomScale
        self.preferredExportProfile = preferredExportProfile
    }

    func normalized() -> Self {
        var result = self
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.id = Self.normalizedIdentifier(id)
        result.name = trimmedName.isEmpty ? L10n.string("recorder.preset.unnamed", "Unbenanntes Preset") : String(trimmedName.prefix(80))
        result.paddingFraction = Self.bounded(paddingFraction, 0 ... 0.18, fallback: 0)
        result.cornerRadiusFraction = Self.bounded(cornerRadiusFraction, 0 ... 0.08, fallback: 0)
        result.shadowStrength = Self.bounded(shadowStrength, 0 ... 1, fallback: 0)
        result.webcamPositionX = Self.bounded(webcamPositionX, 0 ... 1, fallback: 0.82)
        result.webcamPositionY = Self.bounded(webcamPositionY, 0 ... 1, fallback: 0.78)
        result.webcamScale = Self.bounded(webcamScale, 0.2 ... 3, fallback: 1)
        result.webcamCropTop = Self.bounded(webcamCropTop, 0 ... 0.45, fallback: 0)
        result.webcamCropLeading = Self.bounded(webcamCropLeading, 0 ... 0.45, fallback: 0)
        result.webcamCropBottom = Self.bounded(webcamCropBottom, 0 ... 0.45, fallback: 0)
        result.webcamCropTrailing = Self.bounded(webcamCropTrailing, 0 ... 0.45, fallback: 0)
        if result.webcamCropTop + result.webcamCropBottom >= 0.9 {
            result.webcamCropTop = 0
            result.webcamCropBottom = 0
        }
        if result.webcamCropLeading + result.webcamCropTrailing >= 0.9 {
            result.webcamCropLeading = 0
            result.webcamCropTrailing = 0
        }
        result.cursorHaloDiameter = Self.bounded(cursorHaloDiameter, 8 ... 160, fallback: 38)
        result.baseZoomScale = Self.bounded(baseZoomScale, 1 ... 2, fallback: 1)
        return result
    }

    private static func bounded(_ value: Double, _ range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    private static func normalizedIdentifier(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= 100,
              trimmed.unicodeScalars.allSatisfy(allowed.contains)
        else { return UUID().uuidString.lowercased() }
        return trimmed
    }

    static let originals = RecorderPresentationPreset(
        id: "displaypilot.original",
        name: L10n.string("recorder.preset.original", "Original"),
        preferredExportProfile: .mp4
    )

    static let focused = RecorderPresentationPreset(
        id: "displaypilot.focused",
        name: L10n.string("recorder.preset.focused", "Fokussiert"),
        canvasBackground: .graphite,
        paddingFraction: 0.045,
        cornerRadiusFraction: 0.022,
        shadowStrength: 0.42,
        cursorHaloDiameter: 42,
        baseZoomScale: 1.04,
        preferredExportProfile: .mp4
    )

    static let training = RecorderPresentationPreset(
        id: "displaypilot.training",
        name: L10n.string("recorder.preset.training", "Schulung"),
        canvasBackground: .ocean,
        paddingFraction: 0.055,
        cornerRadiusFraction: 0.028,
        shadowStrength: 0.5,
        webcamPositionX: 0.84,
        webcamPositionY: 0.76,
        webcamScale: 1.08,
        cursorHaloDiameter: 52,
        showsClickHighlight: true,
        baseZoomScale: 1.08,
        preferredExportProfile: .mp4
    )

    static let builtIns: [Self] = [.originals, .focused, .training]
}

struct RecorderGIFSettings: Codable, Equatable, Sendable {
    var width: Int
    var framesPerSecond: Int
    var maximumDurationSeconds: Double
    var quality: Double

    init(width: Int = 960, framesPerSecond: Int = 12, maximumDurationSeconds: Double = 12, quality: Double = 0.75) {
        self.width = width
        self.framesPerSecond = framesPerSecond
        self.maximumDurationSeconds = maximumDurationSeconds
        self.quality = quality
    }

    func normalized() -> Self {
        var result = self
        result.width = min(max(width, 320), 1_920)
        result.framesPerSecond = min(max(framesPerSecond, 4), 30)
        result.maximumDurationSeconds = maximumDurationSeconds.isFinite
            ? min(max(maximumDurationSeconds, 1), 60)
            : 12
        result.quality = quality.isFinite ? min(max(quality, 0.2), 1) : 0.75
        return result
    }
}

struct RecorderProductSettings: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var presets: [RecorderPresentationPreset]
    var selectedPresetID: String
    var gif: RecorderGIFSettings

    init(
        schemaVersion: Int = currentSchemaVersion,
        presets: [RecorderPresentationPreset] = RecorderPresentationPreset.builtIns,
        selectedPresetID: String = RecorderPresentationPreset.focused.id,
        gif: RecorderGIFSettings = RecorderGIFSettings()
    ) {
        self.schemaVersion = schemaVersion
        self.presets = presets
        self.selectedPresetID = selectedPresetID
        self.gif = gif
    }

    var selectedPreset: RecorderPresentationPreset {
        presets.first(where: { $0.id == selectedPresetID }) ?? RecorderPresentationPreset.focused
    }

    func normalized() -> Self {
        var result = self
        result.schemaVersion = Self.currentSchemaVersion
        var seen = Set<String>()
        var normalizedPresets: [RecorderPresentationPreset] = []
        for preset in presets.map({ $0.normalized() }) where seen.insert(preset.id).inserted {
            normalizedPresets.append(preset)
        }
        for builtIn in RecorderPresentationPreset.builtIns where !seen.contains(builtIn.id) {
            normalizedPresets.append(builtIn)
        }
        result.presets = Array(normalizedPresets.prefix(40))
        if !result.presets.contains(where: { $0.id == selectedPresetID }) {
            result.selectedPresetID = RecorderPresentationPreset.focused.id
        }
        result.gif = gif.normalized()
        return result
    }
}

enum RecorderPresentationMetadataKey {
    static let presetID = "displaypilot.presentation.preset-id"
    static let background = "displaypilot.presentation.background"
    static let paddingFraction = "displaypilot.presentation.padding-fraction"
    static let cornerRadiusFraction = "displaypilot.presentation.corner-radius-fraction"
    static let shadowStrength = "displaypilot.presentation.shadow-strength"
}

extension RecorderPresentationPreset {
    var screenTrackMetadata: [String: String] {
        [
            RecorderPresentationMetadataKey.presetID: id,
            RecorderPresentationMetadataKey.background: canvasBackground.rawValue,
            RecorderPresentationMetadataKey.paddingFraction: String(paddingFraction),
            RecorderPresentationMetadataKey.cornerRadiusFraction: String(cornerRadiusFraction),
            RecorderPresentationMetadataKey.shadowStrength: String(shadowStrength)
        ]
    }

    var webcamTransform: TimelineTransform {
        TimelineTransform(
            positionX: webcamPositionX,
            positionY: webcamPositionY,
            scale: webcamScale,
            cropTop: webcamCropTop,
            cropLeading: webcamCropLeading,
            cropBottom: webcamCropBottom,
            cropTrailing: webcamCropTrailing
        )
    }

    var cursorPresentation: RecorderCursorPresentation {
        RecorderCursorPresentation(
            haloDiameter: cursorHaloDiameter,
            showsClickHighlight: showsClickHighlight
        )
    }
}
