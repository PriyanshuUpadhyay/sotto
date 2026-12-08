import Testing
@testable import Sotto

struct TranscriptionModelSearchTests {
    private var models: [any TranscriptionModel] { TranscriptionModelMapper.availableModels() }

    @Test func hinglishSearchFindsWhisperOnly() {
        let results = TranscriptionModelSearch.results(in: models, query: "  HINGLISH  ")
        #expect(!results.isEmpty)
        #expect(results.allSatisfy { $0.provider == .whisper })
    }

    @Test func appleSpeechCardAndSearchShowEnglishOnly() throws {
        let models = self.models
        let appleSpeech = try #require(models.first { $0.name == "apple-speech" })
        #expect(!appleSpeech.isMultilingualModel)
        #expect(appleSpeech.language == "English-only")

        let englishResults = TranscriptionModelSearch.results(in: models, query: "English-only")
        #expect(englishResults.contains { $0.name == appleSpeech.name })
        let multilingualResults = TranscriptionModelSearch.results(in: models, query: "Multilingual")
        #expect(!multilingualResults.contains { $0.name == appleSpeech.name })
    }

    @Test func unknownSearchHasNoResults() {
        #expect(TranscriptionModelSearch.results(in: models, query: "no-such-model").isEmpty)
    }

    @Test func whisperOffersThreeChoicesAndEnglishImportsStayEnglish() throws {
        let whisper = try #require(models.first { $0.name == "ggml-large-v3-turbo" })
        #expect(Set(whisper.supportedLanguages.keys) == ["en", "hinglish", "auto"])
        let imported = ImportedWhisperModel(fileBaseName: "ggml-base.en-q5_1")
        #expect(imported.supportedLanguages == ["en": "English"])
    }
}
