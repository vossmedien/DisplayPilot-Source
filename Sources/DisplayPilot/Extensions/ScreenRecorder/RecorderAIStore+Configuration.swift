import Foundation
import RecorderAI
import RecorderCore

extension RecorderAIStore {
    func setTranscriptionProvider(_ provider: RecorderTranscriptionProviderChoice) {
        guard settings.transcriptionProvider != provider else { return }
        settings.transcriptionProvider = provider
        switch provider {
        case .whisperKit:
            break
        case .appleSpeech:
            break
        case .openAI:
            settings.transcriptionEndpoint = "https://api.openai.com/v1"
            if settings.transcriptionModel.isEmpty || settings.transcriptionModel == "local-model" {
                settings.transcriptionModel = "gpt-4o-mini-transcribe"
            }
        case .openAICompatible:
            if settings.transcriptionEndpoint == "https://api.openai.com/v1" {
                settings.transcriptionEndpoint = "http://127.0.0.1:11434/v1"
            }
            if settings.transcriptionModel.isEmpty { settings.transcriptionModel = "local-model" }
        }
        invalidateTranscriptionProof()
        persistSettings()
        Task { await refreshSecretAvailability() }
    }

    func setContentProvider(_ provider: RecorderContentProviderChoice) {
        guard settings.contentProvider != provider else { return }
        settings.contentProvider = provider
        switch provider {
        case .appleFoundationModels:
            break
        case .openAI:
            settings.contentEndpoint = "https://api.openai.com/v1"
            if settings.contentModel.isEmpty || settings.contentModel == "local-model" {
                settings.contentModel = "gpt-5-mini"
            }
        case .anthropic:
            settings.contentEndpoint = "https://api.anthropic.com/v1"
            if settings.contentModel.isEmpty || settings.contentModel.hasPrefix("gpt-") {
                settings.contentModel = "claude-sonnet-4-5"
            }
        case .openAICompatible:
            if settings.contentEndpoint == "https://api.openai.com/v1" ||
                settings.contentEndpoint == "https://api.anthropic.com/v1" {
                settings.contentEndpoint = "http://127.0.0.1:11434/v1"
            }
            if settings.contentModel.isEmpty { settings.contentModel = "local-model" }
        }
        invalidateContentProof()
        persistSettings()
        Task { await refreshSecretAvailability() }
    }

    func setInputSource(_ source: TranscriptionInputSource) {
        settings.inputSourceRawValue = source.rawValue
        persistSettings()
    }

    func setLanguageCode(_ value: String) {
        settings.languageCode = value.trimmingCharacters(in: .whitespacesAndNewlines)
        persistSettings()
        Task { await refreshLocalAvailability() }
    }

    func setTranscriptRefinementEnabled(_ enabled: Bool) {
        settings.transcriptRefinementEnabled = enabled
        persistSettings()
    }

    func setTranscriptGlossary(_ value: String) {
        settings.transcriptGlossary = value.isEmpty ? nil : value
        persistSettings()
    }

    func setTranscriptionEndpoint(_ value: String) {
        settings.transcriptionEndpoint = value
        invalidateTranscriptionProof()
        persistSettings()
    }

    func setTranscriptionModel(_ value: String) {
        settings.transcriptionModel = value
        invalidateTranscriptionProof()
        persistSettings()
    }

    func setContentEndpoint(_ value: String) {
        settings.contentEndpoint = value
        invalidateContentProof()
        persistSettings()
    }

    func setContentModel(_ value: String) {
        settings.contentModel = value
        invalidateContentProof()
        persistSettings()
    }

    func refresh(project: RecorderProjectDocument? = nil, projectURL: URL? = nil) async {
        if let project, let projectURL {
            let standardizedProjectURL = projectURL.standardizedFileURL
            if let inspectedProjectURL,
               inspectedProjectURL != standardizedProjectURL,
               !jobState.isRunning {
                jobState = .idle
            }
            inspectedProjectURL = standardizedProjectURL
            let hasMicrophone = project.manifest.timeline.tracks.contains {
                $0.type == .microphone && !$0.clips.isEmpty
            }
            let hasSystemAudio = project.manifest.timeline.tracks.contains {
                $0.type == .systemAudio && !$0.clips.isEmpty
            }
            if inputSource == .microphone, !hasMicrophone, hasSystemAudio {
                setInputSource(.systemAudio)
            }
            refreshCheckpointFlags(projectURL: projectURL)
        }
        await refreshLocalAvailability()
        await refreshSecretAvailability()
    }

}
