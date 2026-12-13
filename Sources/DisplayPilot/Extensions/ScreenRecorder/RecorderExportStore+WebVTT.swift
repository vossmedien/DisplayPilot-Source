import RecorderCore
import UniformTypeIdentifiers

@MainActor
extension RecorderExportStore {
    func exportWebVTT(
        track: RecorderWebVTTTrack,
        document: RecorderProjectDocument,
        suggestedName: String
    ) async {
        guard beginDestinationSelection() else { return }
        defer { endDestinationSelection() }
        let baseName = track.suggestedName(projectName: suggestedName, language: language)
        guard let destination = await destinationURL(
            suggestedName: baseName,
            fileExtension: "vtt",
            contentType: UTType(filenameExtension: "vtt") ?? .plainText
        ) else { return }
        result = nil
        resultActionError = nil
        progressFraction = 0
        do {
            try RecorderWebVTTFileWriter.write(track: track, document: document, to: destination)
            let summary = try await artifactInspector.inspect(
                artifactURL: destination,
                resultURL: destination,
                videoID: nil,
                revision: nil
            )
            complete(summary)
        } catch {
            phase = .failed(PrivacyRedactor.redactSensitiveText(error.localizedDescription))
        }
    }
}
