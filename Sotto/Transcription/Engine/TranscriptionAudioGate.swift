import Foundation
import AVFoundation

/// Pure pre-ASR gate that rejects empty, ultra-short, or all-silent captures
/// before they reach the ASR model (where models such as Cohere Transcribe 2 Nano
/// hallucinate short words like `"Yeah."` on digital zeros).
enum TranscriptionAudioGate {
    /// Captures shorter than 150ms cannot contain intentional speech from cold
    /// mic start (accidental double-taps / stalled hotkey bursts are ~70–130ms).
    static let minimumDurationSeconds: Double = 0.15

    /// Linear peak amplitude threshold (~ -55 dBFS, safely below
    /// `FirstAudioGate.silenceThreshold` of -50 dBFS so soft whispers pass while
    /// all-zero captures and muted microphones are rejected).
    static let silencePeakThreshold: Float = 0.0018

    enum Decision: Equatable, Sendable {
        case transcribe
        case skipTooShort(durationSeconds: Double)
        case skipSilent(peakAmplitude: Float)

        var shouldSkip: Bool {
            self != .transcribe
        }
    }

    static func evaluate(
        durationSeconds: Double?,
        sampleCount: Int?,
        peakAmplitude: Float?
    ) -> Decision {
        if let sampleCount, sampleCount <= 0 {
            return .skipTooShort(durationSeconds: durationSeconds ?? 0)
        }
        if let durationSeconds, durationSeconds < minimumDurationSeconds {
            return .skipTooShort(durationSeconds: durationSeconds)
        }
        if let peakAmplitude, peakAmplitude < silencePeakThreshold {
            return .skipSilent(peakAmplitude: peakAmplitude)
        }
        return .transcribe
    }

    /// Scans `audioFile` in 4096-frame chunks and returns the peak linear
    /// amplitude, stopping early as soon as any sample reaches `earlyStopAt`.
    /// Normal speech recordings exit after the first non-silent buffer (<0.2ms).
    static func peakAmplitude(
        in audioFile: AVAudioFile,
        earlyStopAt threshold: Float = silencePeakThreshold
    ) -> Float? {
        guard audioFile.length > 0 else { return 0 }
        let chunkFrames: AVAudioFrameCount = 4096
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: audioFile.processingFormat,
            frameCapacity: chunkFrames
        ) else {
            return nil
        }

        audioFile.framePosition = 0
        var peak: Float = 0
        while audioFile.framePosition < audioFile.length {
            do {
                try audioFile.read(into: buffer)
            } catch {
                return nil
            }
            let frameCount = Int(buffer.frameLength)
            if frameCount == 0 { break }
            if let channels = buffer.floatChannelData {
                let channelCount = Int(buffer.format.channelCount)
                for c in 0..<channelCount {
                    let samples = channels[c]
                    for i in 0..<frameCount {
                        let magnitude = abs(samples[i])
                        if magnitude > peak {
                            peak = magnitude
                            if peak >= threshold {
                                return peak
                            }
                        }
                    }
                }
            }
        }
        return peak
    }
}
