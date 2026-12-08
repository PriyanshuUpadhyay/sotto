import SwiftUI

// Define a display mode for flexible usage
enum LanguageDisplayMode {
    case full // For settings page with descriptions
    case menuItem // For menu bar with compact layout
}

struct LanguageSelectionView: View {
    @ObservedObject var transcriptionModelManager: TranscriptionModelManager
    @AppStorage("SelectedLanguage") private var selectedLanguage: String = "auto"
    // Add display mode parameter with full as the default
    var displayMode: LanguageDisplayMode = .full
    @ObservedObject var whisperPrompt: WhisperPrompt

    private func updateLanguage(_ language: String) {
        // Update UI state - the UserDefaults updating is now automatic with @AppStorage
        selectedLanguage = language

        // Force the prompt to update for the new language
        whisperPrompt.updateTranscriptionPrompt()

        // Post notification for language change
        NotificationCenter.default.post(name: .languageDidChange, object: nil)
        NotificationCenter.default.post(name: .AppSettingsDidChange, object: nil)
    }

    // Function to check if current model is multilingual
    private func isMultilingualModel() -> Bool {
        guard let currentModel = transcriptionModelManager.currentTranscriptionModel else {
            return false
        }
        return currentModel.supportedLanguages.count > 1
    }

    private func languageSelectionDisabled() -> Bool {
        guard let model = transcriptionModelManager.currentTranscriptionModel else { return false }
        return Self.languageSelectionDisabled(for: model)
    }

    static func languageSelectionDisabled(for model: any TranscriptionModel) -> Bool {
        model.provider == .fluidAudio && model.supportedLanguages.count > 1 && !isCohereModel(model)
    }

    private static func isCohereModel(_ model: any TranscriptionModel) -> Bool {
        model.provider == .fluidAudio && FluidAudioModelManager.isCohereModel(named: model.name)
    }

    private var languageChoice: Binding<String> {
        guard let model = transcriptionModelManager.currentTranscriptionModel,
              Self.isCohereModel(model) else { return $selectedLanguage }
        return Binding(
            get: { selectedLanguage == "en" ? "en" : "auto" },
            set: { selectedLanguage = $0 }
        )
    }

    // Function to get current model's supported languages
    private func getCurrentModelLanguages() -> [String: String] {
        guard let currentModel = transcriptionModelManager.currentTranscriptionModel else {
            return ["en": "English"] // Default to English if no model found
        }
        return currentModel.supportedLanguages
    }

    // Get the display name of the current language
    private func currentLanguageDisplayName() -> String {
        return getCurrentModelLanguages()[languageChoice.wrappedValue] ?? "Unknown"
    }

    var body: some View {
        switch displayMode {
        case .full:
            fullView
        case .menuItem:
            menuItemView
        }
    }

    // The original full view layout for settings page
    private var fullView: some View {
        VStack(alignment: .leading, spacing: 16) {
            languageSelectionSection
        }
    }
    
    private var languageSelectionSection: some View {
        OnyxSurfaceCard(cornerRadius: 10, padding: 16) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Transcription Language")
                    .font(.headline)

                if let currentModel = transcriptionModelManager.currentTranscriptionModel
                {
                    if languageSelectionDisabled() {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Language: Autodetected")
                                .font(.subheadline)
                                .foregroundColor(.primary)

                            Text("Current model: \(currentModel.displayName)")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            Text("Parakeet detects the language itself. It does not support Hindi or Hinglish; select a Whisper model for those.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .disabled(true)
                    } else if isMultilingualModel() {
                        VStack(alignment: .leading, spacing: 8) {
                            Picker("Select Language", selection: languageChoice) {
                                ForEach(
                                    currentModel.supportedLanguages.sorted(by: {
                                        $0.value < $1.value
                                    }), id: \.key
                                ) { key, value in
                                    Text(value).tag(key)
                                }
                            }
                            .pickerStyle(MenuPickerStyle())
                            .onChange(of: selectedLanguage) { _, newValue in
                                updateLanguage(newValue)
                            }
                            .onAppear {
                                if !Self.isCohereModel(currentModel), currentModel.supportedLanguages[selectedLanguage] == nil {
                                    updateLanguage("auto")
                                }
                            }

                            Text("Current model: \(currentModel.displayName)")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            Text(Self.isCohereModel(currentModel)
                                 ? "Select English, or let Nano detect the language with Multilingual."
                                 : "English, Hinglish, or Multilingual (auto-detect).")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    } else {
                        // Display English without overwriting the preferred language for other models.
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Language: English")
                                .font(.subheadline)
                                .foregroundColor(.primary)

                            Text("Current model: \(currentModel.displayName)")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            Text(
                                "This is an English-optimized model and only supports English transcription."
                            )
                            .font(.caption)
                            .foregroundColor(.secondary)
                        }
                    }
                } else {
                    Text("No model selected")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // New compact view for menu bar
    private var menuItemView: some View {
        Group {
            if languageSelectionDisabled() {
                Button {
                    // Do nothing, just showing info
                } label: {
                    Text("Language: Autodetected")
                        .foregroundColor(.secondary)
                }
                .disabled(true)
            } else if isMultilingualModel() {
                Menu {
                    ForEach(
                        getCurrentModelLanguages().sorted(by: {
                            $0.value < $1.value
                        }), id: \.key
                    ) { key, value in
                        Button {
                            updateLanguage(key)
                        } label: {
                            HStack {
                                Text(value)
                                if languageChoice.wrappedValue == key {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text("Language: \(currentLanguageDisplayName())")
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10))
                    }
                }
            } else {
                // For English-only models
                Button {
                    // Do nothing, just showing info
                } label: {
                    Text("Language: English (only)")
                        .foregroundColor(.secondary)
                }
                .disabled(true)
            }
        }
    }
}
