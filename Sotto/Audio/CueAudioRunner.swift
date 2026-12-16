import Foundation
import AVFoundation
import CoreAudio
import os

/// Pure failure-backoff policy for `CueSynthesizer`.
///
/// When macOS's default output device is hung (e.g., an unresponsive DisplayPort
/// or Bluetooth audio sink), `AVAudioEngine.start()` can block for ~10s before
/// throwing CoreAudio error `1937010544` (`'stop'`). Exponential backoff keeps
/// cues from hammering a wedged device; audio-route changes reset it immediately.
struct CueEngineBackoff: Sendable {
    let initialCooldown: TimeInterval
    let maxCooldown: TimeInterval
    private(set) var consecutiveFailures: Int = 0
    private(set) var retryNotBefore: TimeInterval?

    init(initialCooldown: TimeInterval = 15.0, maxCooldown: TimeInterval = 60.0) {
        self.initialCooldown = initialCooldown
        self.maxCooldown = maxCooldown
    }

    func shouldAttemptStart(now: TimeInterval) -> Bool {
        guard let retryNotBefore else { return true }
        return now >= retryNotBefore
    }

    mutating func recordSuccess() {
        consecutiveFailures = 0
        retryNotBefore = nil
    }

    mutating func recordFailure(now: TimeInterval) {
        consecutiveFailures += 1
        let exponent = Double(min(consecutiveFailures - 1, 6))
        let delay = min(maxCooldown, initialCooldown * pow(2.0, exponent))
        retryNotBefore = now + delay
    }

    /// Output route changed: clear cooldown so the next cue tries the new device
    /// immediately rather than waiting out a stale failure window.
    mutating func resetForConfigurationChange() {
        consecutiveFailures = 0
        retryNotBefore = nil
    }
}

/// Serialized off-main owner of `AVAudioEngine` + `AVAudioPlayerNode`.
/// All stored state is touched exclusively on `audioQueue`.
final class CueAudioRunner: @unchecked Sendable {
    private let audioQueue = DispatchQueue(label: "com.sotto.Sotto.cue-synthesizer", qos: .userInteractive)
    private let logger = Logger(subsystem: OSLogSubsystems.app, category: "CueSynthesizer")
    private let sampleRate: Double = 44_100
    private let format: AVAudioFormat

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var didWarmUp = false
    private var needsReconnect = false
    private var backoff = CueEngineBackoff()
    private var configChangeObserver: NSObjectProtocol?
    private var defaultOutputListenerBlock: AudioObjectPropertyListenerBlock?

    init() {
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    }

    deinit {
        if let observer = configChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let block = defaultOutputListenerBlock {
            var address = Self.defaultOutputDeviceAddress
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                audioQueue,
                block
            )
        }
    }

    private static var defaultOutputDeviceAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    func warmUp() {
        audioQueue.async { [self] in
            guard !didWarmUp else { return }
            didWarmUp = true
            let now = ProcessInfo.processInfo.systemUptime
            guard ensureRunningOnQueue(now: now, reason: "warmUp") else { return }
            // Silent zero-amplitude buffer (~80ms) to hide first-cue startup
            // latency. The audio graph processes this while the user is reading
            // UI; subsequent cues fire instantly.
            if let silent = makeBuffer(totalDuration: 0.080, notes: []) {
                player?.scheduleBuffer(silent, completionHandler: nil)
            }
        }
    }

    func play(notes: [CueNote], totalDuration: Double, enqueuedAt: TimeInterval) {
        audioQueue.async { [self] in
            let now = ProcessInfo.processInfo.systemUptime
            guard CueSynthesizer.isCueFresh(enqueuedAt: enqueuedAt, now: now) else {
                logger.notice("dropping stale cue (queued \(String(format: "%.2fs", now - enqueuedAt), privacy: .public) ago)")
                return
            }
            didWarmUp = true
            guard ensureRunningOnQueue(now: now, reason: "ensureRunning") else { return }
            guard let buffer = makeBuffer(totalDuration: totalDuration, notes: notes) else { return }
            player?.scheduleBuffer(buffer, completionHandler: nil)
        }
    }

    // MARK: - Queue-confined engine management

    private func setupGraphIfNeeded() -> (AVAudioEngine, AVAudioPlayerNode) {
        if let engine, let player {
            return (engine, player)
        }
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        self.engine = engine
        self.player = player
        installRouteObservers(for: engine)
        return (engine, player)
    }

    private func installRouteObservers(for engine: AVAudioEngine) {
        configChangeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self] _ in
            self?.audioQueue.async { [weak self] in
                self?.handleAudioRouteChange(source: "AVAudioEngineConfigurationChange")
            }
        }

        var address = Self.defaultOutputDeviceAddress
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.handleAudioRouteChange(source: "defaultOutputDevice")
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            audioQueue,
            listener
        )
        if status == noErr {
            defaultOutputListenerBlock = listener
        } else {
            logger.error("Failed to install default output device listener: \(status, privacy: .public)")
        }
    }

    private func handleAudioRouteChange(source: String) {
        logger.notice("audio output route changed (\(source, privacy: .public)) — resetting cue engine backoff")
        needsReconnect = true
        backoff.resetForConfigurationChange()
        if let engine, engine.isRunning {
            player?.stop()
            engine.stop()
        }
    }

    private func ensureRunningOnQueue(now: TimeInterval, reason: String) -> Bool {
        let (engine, player) = setupGraphIfNeeded()

        if engine.isRunning && !needsReconnect {
            if !player.isPlaying { player.play() }
            return true
        }

        guard backoff.shouldAttemptStart(now: now) else {
            return false
        }

        if needsReconnect {
            player.stop()
            engine.stop()
            engine.reset()
            engine.connect(player, to: engine.mainMixerNode, format: format)
            needsReconnect = false
        }

        do {
            engine.prepare()
            try engine.start()
            if !player.isPlaying { player.play() }
            backoff.recordSuccess()
            return true
        } catch {
            let failedAt = ProcessInfo.processInfo.systemUptime
            backoff.recordFailure(now: failedAt)
            needsReconnect = true
            let cooldown = (backoff.retryNotBefore ?? failedAt) - failedAt
            logger.error("\(reason, privacy: .public) failed (backoff \(Int(cooldown), privacy: .public)s): \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Synthesizes a mono PCM buffer summing all notes with each note's own
    /// linear-attack / exponential-decay envelope. Adds a 4 ms trailing fade-out
    /// across the whole buffer to suppress click artifacts at cue end.
    /// Master gain applied last to normalize loudness across cues.
    private func makeBuffer(totalDuration: Double, notes: [CueNote]) -> AVAudioPCMBuffer? {
        let frameCount = AVAudioFrameCount(totalDuration * sampleRate)
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { return nil }

        // Zero out
        let totalFrames = Int(frameCount)
        for i in 0..<totalFrames { channel[i] = 0 }

        let twoPi = 2.0 * Double.pi
        for note in notes {
            let startFrame = Int(note.startTime * sampleRate)
            let noteFrames = Int(note.duration * sampleRate)
            let attackFrames = max(1, Int(note.attack * sampleRate))
            let decayFrames = max(1, noteFrames - attackFrames)
            // Exponential decay: ~60 dB drop across decayFrames.
            let decayConst = log(1000.0) / Double(decayFrames)
            let phaseInc = twoPi * note.frequency / sampleRate
            var phase = 0.0

            for f in 0..<noteFrames {
                let dst = startFrame + f
                if dst < 0 || dst >= totalFrames { continue }
                let envelope: Double
                if f < attackFrames {
                    // Linear attack — tiny ramp-in suppresses click at note start.
                    envelope = Double(f) / Double(attackFrames)
                } else {
                    // Exponential decay — natural, plucky tail.
                    let t = Double(f - attackFrames)
                    envelope = exp(-decayConst * t)
                }
                channel[dst] += Float(sin(phase) * envelope * note.amplitude)
                phase += phaseInc
                if phase > twoPi { phase -= twoPi }
            }
        }

        // Trailing 4 ms linear fade-out across the whole buffer's tail. Belt-
        // and-braces against any residual amplitude at buffer end (the
        // exponential decay never quite hits zero).
        let fadeFrames = min(Int(0.004 * sampleRate), totalFrames)
        if fadeFrames > 1 {
            let start = totalFrames - fadeFrames
            for f in 0..<fadeFrames {
                let g = Float(1.0 - Double(f) / Double(fadeFrames - 1))
                channel[start + f] *= g
            }
        }

        // Master gain — normalizes peak loudness across cues regardless of
        // voice count (single-pluck vs. 8-voice stacked arpeggio).
        for i in 0..<totalFrames { channel[i] *= CueSynthesizer.masterGain }

        return buffer
    }
}
