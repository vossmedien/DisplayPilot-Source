import Foundation

public enum RecorderProjectLayout {
    public static let bundleExtension = "displaypilotproject"
    public static let manifest = "project.json"
    public static let transcript = "transcript.json"
    public static let chapters = "chapters.json"
    public static let cursorEvents = "cursor-events.json"
    public static let zoomKeyframes = "zoom-keyframes.json"
    public static let recovery = "autosave/recovery.json"
    public static let metadataDirectory = "autosave/metadata"
    public static let metadataGenerationsDirectory = "autosave/metadata/generations"
    public static let metadataCommit = "autosave/metadata/current.json"
    public static let proxyDirectory = "proxies"
    public static let waveformDirectory = "waveforms"

    public static let directories = [
        "autosave",
        metadataGenerationsDirectory,
        "media/screen",
        "media/system-audio",
        "media/microphone",
        "media/webcam",
        proxyDirectory,
        waveformDirectory
    ]
}
