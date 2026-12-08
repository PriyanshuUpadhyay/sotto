import Foundation

enum LanguageDictionary {
    static let english = ["en": "English"]
    static let fluidAudio = ["en": "English", "auto": "Multilingual"]

    static func cohereLanguageCode(for selectedLanguage: String?) -> String {
        guard let selectedLanguage, fluidAudio[selectedLanguage] != nil else { return "auto" }
        return selectedLanguage
    }

    static func forProvider(isMultilingual: Bool, provider: ModelProvider = .whisper) -> [String: String] {
        guard isMultilingual else { return english }
        switch provider {
        case .whisper:
            return ["en": "English", "hinglish": "Hinglish", "auto": "Multilingual"]
        case .fluidAudio:
            return fluidAudio
        case .nativeApple:
            // SpeechAnalyzer needs an explicit locale and has no Hindi, so it stays English.
            return english
        }
    }
}

