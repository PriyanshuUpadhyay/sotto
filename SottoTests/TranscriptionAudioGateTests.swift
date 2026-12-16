import Testing
import AVFoundation
import Foundation
@testable import Sotto

struct TranscriptionAudioGateTests {
    @Test func skipsEmptySampleCount() {
        let decision = TranscriptionAudioGate.evaluate(
            durationSeconds: 0.0,
            sampleCount: 0,
            peakAmplitude: 0.0
        )
        #expect(decision == .skipTooShort(durationSeconds: 0.0))
        #expect(decision.shouldSkip == true)
    }

    @Test func skipsMicroCaptureEvenWithTinyNoise() {
        // Matches observed 0.096s tap with peak=0.00333 that hallucinated "Yeah."
        let decision = TranscriptionAudioGate.evaluate(
            durationSeconds: 0.096,
            sampleCount: 1530,
            peakAmplitude: 0.00333
        )
        #expect(decision == .skipTooShort(durationSeconds: 0.096))
    }

    @Test func skipsAllZeroSilenceOfAnyDuration() {
        let decision = TranscriptionAudioGate.evaluate(
            durationSeconds: 2.5,
            sampleCount: 40_000,
            peakAmplitude: 0.0
        )
        #expect(decision == .skipSilent(peakAmplitude: 0.0))
    }

    @Test func allowsShortRealSpeech() {
        let decision = TranscriptionAudioGate.evaluate(
            durationSeconds: 0.35,
            sampleCount: 5600,
            peakAmplitude: 0.02
        )
        #expect(decision == .transcribe)
        #expect(decision.shouldSkip == false)
    }

    @Test func allowsUnknownMetricsToProceed() {
        let decision = TranscriptionAudioGate.evaluate(
            durationSeconds: nil,
            sampleCount: nil,
            peakAmplitude: nil
        )
        #expect(decision == .transcribe)
    }

    @Test func scansSilentAndSpeechWAVFiles() throws {
        let dir = FileManager.default.temporaryDirectory
        let silentURL = dir.appendingPathComponent("sotto-gate-silent-\(UUID().uuidString).wav")
        let speechURL = dir.appendingPathComponent("sotto-gate-speech-\(UUID().uuidString).wav")
        defer {
            try? FileManager.default.removeItem(at: silentURL)
            try? FileManager.default.removeItem(at: speechURL)
        }

        try writeTestWAV(to: silentURL, samples: [Float](repeating: 0, count: 4000))
        let silentFile = try AVAudioFile(forReading: silentURL)
        let silentPeak = TranscriptionAudioGate.peakAmplitude(in: silentFile)
        #expect(silentPeak == 0.0)
        #expect(
            TranscriptionAudioGate.evaluate(durationSeconds: 0.25, sampleCount: 4000, peakAmplitude: silentPeak)
            == .skipSilent(peakAmplitude: 0.0)
        )

        var speechSamples = [Float](repeating: 0, count: 8000)
        for i in 5000..<5200 {
            speechSamples[i] = 0.08 * sin(Float(i) * 0.2)
        }
        try writeTestWAV(to: speechURL, samples: speechSamples)
        let speechFile = try AVAudioFile(forReading: speechURL)
        let speechPeak = try #require(TranscriptionAudioGate.peakAmplitude(in: speechFile))
        #expect(speechPeak >= TranscriptionAudioGate.silencePeakThreshold)
        #expect(
            TranscriptionAudioGate.evaluate(durationSeconds: 0.50, sampleCount: 8000, peakAmplitude: speechPeak)
            == .transcribe
        )
    }

    private func writeTestWAV(to url: URL, samples: [Float]) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        let dst = buffer.floatChannelData![0]
        for i in 0..<samples.count { dst[i] = samples[i] }
        try file.write(from: buffer)
    }
}
