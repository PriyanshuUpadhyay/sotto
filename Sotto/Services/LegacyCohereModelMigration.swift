import Foundation
import OSLog

enum LegacyCohereModelMigration {
    private static let logger = Logger(subsystem: OSLogSubsystems.app, category: "LegacyCohereModelMigration")

    static func run(defaults: UserDefaults, modelsRoot: URL) {
        let completedKey = "legacy-cohere-model-cleanup-completed"
        guard !defaults.bool(forKey: completedKey) else { return }

        let legacyModelId = "cohere-transcribe-03-2026"
        defaults.removeObject(forKey: "ParakeetModelDownloaded_\(legacyModelId)")
        if defaults.string(forKey: "CurrentTranscriptionModel") == legacyModelId {
            defaults.removeObject(forKey: "CurrentTranscriptionModel")
        }

        // This is the parent of the retired q8 bundle, not the Nano cache.
        let legacyDirectory = modelsRoot.appendingPathComponent("cohere-transcribe", isDirectory: true)
        do {
            try FileManager.default.removeItem(at: legacyDirectory)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // Already absent on fresh installs.
        } catch {
            logger.error("Legacy Cohere cache cleanup failed: \(error.localizedDescription)")
            return // Try again on the next launch.
        }

        defaults.set(true, forKey: completedKey)
    }
}
