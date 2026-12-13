import Foundation

enum RecorderProjectDerivativeError: LocalizedError {
    case unsafeCacheDirectory
    case proxyUnavailable
    case proxyExportFailed
    case waveformUnavailable

    var errorDescription: String? {
        switch self {
        case .unsafeCacheDirectory:
            L10n.string(
                "recorder.derivatives.cacheUnsafe",
                "Der Projektcache ist kein sicherer lokaler Ordner."
            )
        case .proxyUnavailable:
            L10n.string(
                "recorder.derivatives.proxyUnavailable",
                "Für dieses Projekt konnte keine Proxydatei vorbereitet werden."
            )
        case .proxyExportFailed:
            L10n.string(
                "recorder.derivatives.proxyFailed",
                "Die Proxydatei konnte nicht fertiggestellt werden."
            )
        case .waveformUnavailable:
            L10n.string(
                "recorder.derivatives.waveformFailed",
                "Eine Audio-Wellenform konnte nicht erzeugt werden."
            )
        }
    }
}
