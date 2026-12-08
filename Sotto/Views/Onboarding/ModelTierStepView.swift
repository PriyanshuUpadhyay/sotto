import SwiftUI

struct ModelTierStepView: View {
    let onFinish: () -> Void

    @State private var selected: TranscriptionTier = .balanced

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("MODEL")
                .font(.microlabel(11))
                .tracking(1.4)
                .textCase(.uppercase)
                .foregroundColor(Palette.inkSecondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, OnboardingFlow.modelHeaderTopInset) // Clear the overlaid step navigation.

            Text("Pick a transcription tier")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Palette.inkPrimary)

            Text("Higher tiers are more accurate; lower tiers are faster. All run on-device. Change it anytime in Settings ▸ Models.")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                ForEach(TranscriptionTier.allCases) { tier in
                    tierRow(tier)
                }
            }

            Spacer()

            HStack {
                Spacer()

                Button(action: finish) {
                    Text("Finish")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(minWidth: 130)
                }
                .buttonStyle(OnboardingPhosphorButtonStyle(
                    horizontalPadding: 24,
                    verticalPadding: 11
                ))
                .accessibilityHint("Save the selected tier and finish setup")

                Spacer()
            }
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func tierRow(_ tier: TranscriptionTier) -> some View {
        let isSelected = tier == selected

        return Button(action: { selected = tier }) {
            HStack(spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundColor(isSelected ? Palette.phosphor : Palette.inkTertiary)

                VStack(alignment: .leading, spacing: 2) {
                    Text(tier.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Palette.inkPrimary)

                    Text(tier.subtitle)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundColor(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(isSelected ? Palette.phosphor.opacity(0.12) : Palette.mtRaise)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .stroke(isSelected ? Palette.phosphor.opacity(0.55) : Palette.mtLine, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func finish() {
        UserDefaults.standard.set(selected.modelId, forKey: "CurrentTranscriptionModel")
        // Onboarding can't see the model managers; ask TranscriptionModelManager
        // to download (and then auto-activate) the picked tier's model. Finishing
        // is not blocked on the download — progress surfaces in Settings ▸ Models.
        NotificationCenter.default.post(
            name: .requestModelDownload,
            object: nil,
            userInfo: ["modelId": selected.modelId]
        )
        onFinish()
    }
}
