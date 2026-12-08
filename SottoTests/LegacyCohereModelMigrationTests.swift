import Foundation
import Testing
@testable import Sotto

struct LegacyCohereModelMigrationTests {
    @Test(arguments: [true, false])
    func removesOnlyOwnedLegacyCohereBundleAndClearsSelection(didDownload: Bool) throws {
        let suite = "legacy-cohere-migration-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        let legacy = root.appendingPathComponent("cohere-transcribe", isDirectory: true)
        let nano = root.appendingPathComponent("cohere-transcribe-2.0-nano/q8", isDirectory: true)
        defer { try? files.removeItem(at: root) }
        try files.createDirectory(at: legacy.appendingPathComponent("q8"), withIntermediateDirectories: true)
        try files.createDirectory(at: nano, withIntermediateDirectories: true)
        let vocab = nano.appendingPathComponent("vocab.json")
        let nanoContents = Data("{}".utf8)
        try nanoContents.write(to: vocab)

        let legacyId = "cohere-transcribe-03-2026"
        let legacyDownloadKey = FluidAudioModelManager.parakeetDefaultsKey(for: legacyId)
        let nanoDownloadKey = FluidAudioModelManager.parakeetDefaultsKey(for: TranscriptionTier.cohereNanoModelId)
        defaults.set(legacyId, forKey: "CurrentTranscriptionModel")
        if didDownload {
            defaults.set(true, forKey: legacyDownloadKey)
        }
        defaults.set(true, forKey: nanoDownloadKey)

        LegacyCohereModelMigration.run(defaults: defaults, modelsRoot: root)

        #expect(files.fileExists(atPath: legacy.path) == !didDownload)
        #expect(defaults.object(forKey: legacyDownloadKey) == nil)
        #expect(defaults.object(forKey: "CurrentTranscriptionModel") == nil)
        #expect(try Data(contentsOf: vocab) == nanoContents)
        #expect(defaults.bool(forKey: nanoDownloadKey))

        try files.createDirectory(at: legacy, withIntermediateDirectories: true)
        LegacyCohereModelMigration.run(defaults: defaults, modelsRoot: root)
        #expect(files.fileExists(atPath: legacy.path))
    }
}
