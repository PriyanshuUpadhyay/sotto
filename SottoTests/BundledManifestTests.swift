import Testing
import Foundation
@testable import Sotto

struct BundledManifestTests {
    @Test func bundledManifestExistsAndDecodes() throws {
        let url = try BundledManifest.url()
        let data = try Data(contentsOf: url)
        let manifest = try JSONDecoder().decode(TranscriptionModelManifest.self, from: data)
        #expect(manifest.schema_version == 1)
        #expect(manifest.models.count == 7)
    }
}
