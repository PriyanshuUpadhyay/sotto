import FluidAudio
import Foundation
import OSLog

enum LegacyCohereModelMigration {
    private static let logger = Logger(subsystem: OSLogSubsystems.app, category: "LegacyCohereModelMigration")

    static func run(defaults: UserDefaults, modelsRoot: URL) {
        let completedKey = "legacy-cohere-model-cleanup-completed"
        guard !defaults.bool(forKey: completedKey) else { return }

        let legacyModelId = "cohere-transcribe-03-2026"
        let downloadKey = FluidAudioModelManager.parakeetDefaultsKey(for: legacyModelId)
        let pendingKey = "legacy-cohere-model-cleanup-pending"
        let shouldDelete = defaults.bool(forKey: downloadKey) || defaults.bool(forKey: pendingKey)
        // Keep proof of Sotto's download for a retry after the retired flag is cleared.
        if shouldDelete {
            defaults.set(true, forKey: pendingKey)
        }
        defaults.removeObject(forKey: downloadKey)
        if defaults.string(forKey: "CurrentTranscriptionModel") == legacyModelId {
            defaults.removeObject(forKey: "CurrentTranscriptionModel")
        }

        if shouldDelete {
            // This is the parent of the retired q8 bundle, not the Nano cache.
            let legacyDirectory = modelsRoot
                .appendingPathComponent(Repo.cohereTranscribeCoreml.folderName, isDirectory: true)
                .deletingLastPathComponent()
            do {
                try FileManager.default.removeItem(at: legacyDirectory)
            } catch let error as CocoaError where error.code == .fileNoSuchFile {
                // No cache remains to clean up.
            } catch {
                logger.error("Legacy Cohere cache cleanup failed: \(error.localizedDescription)")
                return // Try again on the next launch.
            }
            defaults.removeObject(forKey: pendingKey)
        }

        defaults.set(true, forKey: completedKey)
    }
}
