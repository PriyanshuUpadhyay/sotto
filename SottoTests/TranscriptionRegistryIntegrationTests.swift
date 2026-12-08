import Testing
@testable import Sotto

// Manifest → mapper integration. Proves: the bundled manifest's entries map
// through TranscriptionModelMapper, and the default entry is reachable for
// fresh installs.
struct TranscriptionRegistryIntegrationTests {

    @Test func allModelsSourcedFromManifestViaMapper() throws {
        let loader = TranscriptionRegistryLoader()
        let allModels = TranscriptionModelMapper.availableModels(using: loader)
        #expect(allModels.contains(where: { $0.name == "parakeet-tdt-0.6b-v2" }),
                "default manifest entry must surface through the mapper")
        #expect(allModels.contains(where: { $0.name == "ggml-large-v3-turbo" }),
                "whisper turbo manifest entry must surface through the mapper")
    }

    @Test func defaultManifestEntryReachableForUnsetUserDefaults() throws {
        let loader = TranscriptionRegistryLoader()
        let defaultEntry = loader.entries().first(where: { $0.is_default })
        let mapped = TranscriptionModelMapper.availableModels(using: loader)
        #expect(defaultEntry != nil, "bundled manifest must declare a default entry")
        if let defaultEntry {
            #expect(mapped.contains(where: { $0.name == defaultEntry.id }),
                    "mapper must surface the manifest's is_default entry under its manifest id")
        }
    }

    @Test func nanoAccuracyExceedsParakeetV2() throws {
        let models = TranscriptionModelMapper.availableModels()
        let nano = try #require(models.first { $0.name == TranscriptionTier.cohereNanoModelId } as? FluidAudioModel)
        let parakeetV2 = try #require(models.first { $0.name == TranscriptionTier.fast.modelId } as? FluidAudioModel)
        #expect(nano.accuracy > parakeetV2.accuracy)
    }
}
