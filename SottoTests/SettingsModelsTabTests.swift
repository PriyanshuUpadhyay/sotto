import XCTest
@testable import Sotto

@MainActor
final class SettingsModelsTabTests: XCTestCase {

    // MARK: - Anchor (positive): transcription tiers
    // "Transcription models surface as Fast/Balanced/Best tiers; the existing
    //  TranscriptionModelManager download/select flow stays underneath."

    func test_languagePickerIsAvailableForNanoButNotParakeetV3() throws {
        let models = TranscriptionModelMapper.availableModels()
        let nano = try XCTUnwrap(models.first { $0.name == TranscriptionTier.cohereNanoModelId })
        let parakeet = try XCTUnwrap(models.first { $0.name == "parakeet-tdt-0.6b-v3" })
        XCTAssertEqual(LanguageSelectionView.languageControl(for: nano), .picker)
        XCTAssertEqual(LanguageSelectionView.languageControl(for: parakeet), .autodetected)
        XCTAssertEqual(Set(nano.supportedLanguages.keys), ["en", "auto"])
    }

    func test_appleSpeechUsesEnglishOnlyControl() throws {
        let appleSpeech = try XCTUnwrap(TranscriptionModelMapper.availableModels().first { $0.name == "apple-speech" })
        XCTAssertEqual(LanguageSelectionView.languageControl(for: appleSpeech), .englishOnly)
    }

    /// The tier→modelId mapping must be TOTAL (every case yields a non-empty id)
    /// and CONCRETE (every id is a real model name the manager knows about).
    /// Dropping a tier breaks `allCases`; mapping a tier to an empty/bogus id
    /// fails here.
    func test_transcriptionTier_modelIdMapping_isTotalAndConcrete() {
        let knownNames = Set(TranscriptionModelMapper.availableModels().map { $0.name })
        XCTAssertFalse(knownNames.isEmpty, "bundled manifest must surface known model names")
        for tier in TranscriptionTier.allCases {
            XCTAssertFalse(tier.modelId.isEmpty, "tier \(tier) maps to an empty model id")
            XCTAssertTrue(
                knownNames.contains(tier.modelId),
                "tier \(tier) maps to unknown model id '\(tier.modelId)'; known: \(knownNames.sorted())"
            )
        }
    }

    /// Distinct tiers must map to distinct models — a collapsed mapping would
    /// silently drop a tier's intent.
    func test_transcriptionTier_modelIds_areDistinct() {
        let ids = TranscriptionTier.allCases.map { $0.modelId }
        XCTAssertEqual(Set(ids).count, ids.count, "each tier must map to a distinct model id")
    }
}
