import Foundation
import AppKit
import os

extension HotkeyManager {
    func installChordMonitors() {
        guard chordGlobalMonitor == nil, chordLocalMonitor == nil else { return }
        // .systemDefined included so Fn+media-keys (volume, brightness) count
        // as chords — they never arrive as .keyDown.
        let mask: NSEvent.EventTypeMask = [.keyDown, .systemDefined]
        chordGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            Task { @MainActor in self?.fnTapTracker.otherKeyDown() }
        }
        chordLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            Task { @MainActor in self?.fnTapTracker.otherKeyDown() }
            return event
        }
    }

    func removeChordMonitors() {
        if let monitor = chordGlobalMonitor { NSEvent.removeMonitor(monitor); chordGlobalMonitor = nil }
        if let monitor = chordLocalMonitor { NSEvent.removeMonitor(monitor); chordLocalMonitor = nil }
    }

    func handleFnToggleRelease(eventTime: TimeInterval) async {
        removeChordMonitors()
        guard fnTapTracker.fnUp() else {
            logger.notice("fn release: chord detected — toggle suppressed")
            return
        }
        guard canProcessHotkeyAction else { return }
        if engine.recordingState == .recording,
           !HotkeyEventFreshness.isAfterRecordingStart(
               eventTimestamp: eventTime,
               recordingStartedAt: engine.lastRecordingStartUptime
           ) {
            logger.notice("fn tap: suppressed stale release predating recording start")
            return
        }
        markFirstHotkeyInvocation()
        logger.notice("fn tap: toggling mini recorder")
        await recorderUIManager.toggleMiniRecorder()
    }

    func handleModifierKeyEvent(_ event: NSEvent) async {
        let keycode = event.keyCode
        let flags = event.modifierFlags
        let eventTime = event.timestamp

        let activeMode: HotkeyMode
        let activeHotkey: HotkeyOption?
        if selectedHotkey1.isModifierKey && selectedHotkey1.keyCode == keycode {
            activeHotkey = selectedHotkey1
            activeMode = hotkeyMode1
        } else {
            activeHotkey = nil
            activeMode = .toggle
        }

        guard let hotkey = activeHotkey else { return }

        var isKeyPressed = false

        switch hotkey {
        case .rightOption, .leftOption:
            isKeyPressed = flags.contains(.option)
        case .leftControl, .rightControl:
            isKeyPressed = flags.contains(.control)
        case .fn:
            isKeyPressed = flags.contains(.function)
            let now = ProcessInfo.processInfo.systemUptime
            guard HotkeyEventFreshness.isFresh(eventTimestamp: eventTime, now: now) else {
                logger.notice("fn event dropped as stale (age=\(String(format: "%.2fs", now - eventTime), privacy: .public), pressed=\(isKeyPressed, privacy: .public))")
                if !isKeyPressed {
                    fnDebounceTask?.cancel()
                    pendingFnKeyState = nil
                    pendingFnEventTime = nil
                    removeChordMonitors()
                    _ = fnTapTracker.fnUp()
                    currentKeyState = false
                    keyPressEventTime = nil
                }
                return
            }
            // Process key DOWN immediately so quick taps (<75ms) aren't dropped.
            // Only debounce key UP to filter spurious flag-changed blips that macOS
            // emits during a held Fn key (Globe/Dictation disambiguation).
            pendingFnKeyState = isKeyPressed
            pendingFnEventTime = eventTime
            fnDebounceTask?.cancel()
            if activeMode == .toggle {
                // Chord guard: act on key-UP so Fn held as a modifier (Fn+F12)
                // never toggles recording. Hybrid/PTT keep key-down semantics.
                if isKeyPressed {
                    fnTapTracker.fnDown()
                    installChordMonitors()
                } else {
                    fnDebounceTask = Task { [releaseTime = eventTime] in
                        try? await Task.sleep(nanoseconds: 75_000_000) // 75ms
                        guard !Task.isCancelled, pendingFnKeyState == false else { return }
                        Task { @MainActor in
                            await self.handleFnToggleRelease(eventTime: releaseTime)
                        }
                    }
                }
                return
            }
            if isKeyPressed {
                await processKeyPress(isKeyPressed: true, eventTime: eventTime, mode: activeMode)
            } else {
                fnDebounceTask = Task { [pendingTime = eventTime] in
                    try? await Task.sleep(nanoseconds: 75_000_000) // 75ms
                    guard !Task.isCancelled, pendingFnKeyState == false else { return }
                    Task { @MainActor in
                        await self.processKeyPress(isKeyPressed: false, eventTime: pendingTime, mode: activeMode)
                    }
                }
            }
            return
        case .rightCommand:
            isKeyPressed = flags.contains(.command)
        case .rightShift:
            isKeyPressed = flags.contains(.shift)
        case .custom, .none:
            return // Should not reach here
        }

        let now = ProcessInfo.processInfo.systemUptime
        guard HotkeyEventFreshness.isFresh(eventTimestamp: eventTime, now: now) else {
            logger.notice("modifier event dropped as stale (age=\(String(format: "%.2fs", now - eventTime), privacy: .public), pressed=\(isKeyPressed, privacy: .public))")
            if !isKeyPressed {
                currentKeyState = false
                keyPressEventTime = nil
            }
            return
        }

        if activeMode == .toggle,
           isKeyPressed,
           isHandsFreeMode,
           engine.recordingState == .recording,
           !HotkeyEventFreshness.isAfterRecordingStart(
               eventTimestamp: eventTime,
               recordingStartedAt: engine.lastRecordingStartUptime
           ) {
            logger.notice("modifier press: suppressed stale toggle predating recording start")
            return
        }

        await processKeyPress(isKeyPressed: isKeyPressed, eventTime: eventTime, mode: activeMode)
    }

    func processKeyPress(isKeyPressed: Bool, eventTime: TimeInterval, mode: HotkeyMode) async {
        guard isKeyPressed != currentKeyState else { return }

        currentKeyState = isKeyPressed

        if isKeyPressed {
            keyPressEventTime = eventTime
            markFirstHotkeyInvocation()

            switch mode {
            case .toggle, .hybrid:
                if isHandsFreeMode {
                    isHandsFreeMode = false
                    guard canProcessHotkeyAction else { return }
                    logger.notice("processKeyPress: toggling mini recorder (hands-free toggle)")
                    await recorderUIManager.toggleMiniRecorder()
                    return
                }

                if !recorderUIManager.isMiniRecorderVisible {
                    guard canProcessHotkeyAction else { return }
                    logger.notice("processKeyPress: toggling mini recorder (key down while not visible)")
                    await recorderUIManager.toggleMiniRecorder()
                }

            case .pushToTalk:
                if !recorderUIManager.isMiniRecorderVisible {
                    guard canProcessHotkeyAction else { return }
                    logger.notice("processKeyPress: starting recording (push-to-talk key down)")
                    await recorderUIManager.toggleMiniRecorder()
                }
            }
        } else {
            switch mode {
            case .toggle:
                isHandsFreeMode = true

            case .pushToTalk:
                if recorderUIManager.isMiniRecorderVisible {
                    guard canProcessHotkeyAction else { return }
                    logger.notice("processKeyPress: stopping recording (push-to-talk key up)")
                    await recorderUIManager.toggleMiniRecorder()
                }

            case .hybrid:
                let pressDuration = keyPressEventTime.map { eventTime - $0 } ?? 0
                if pressDuration >= Self.hybridPressThreshold && engine.recordingState == .recording {
                    guard canProcessHotkeyAction else { return }
                    logger.notice("processKeyPress: stopping recording (hybrid push-to-talk, duration=\(pressDuration, privacy: .public)s)")
                    await recorderUIManager.toggleMiniRecorder()
                } else {
                    isHandsFreeMode = true
                }
            }

            keyPressEventTime = nil
        }
    }

    func handleCustomShortcutKeyDown(eventTime: TimeInterval, mode: HotkeyMode) async {
        if let lastTrigger = lastShortcutTriggerTime,
           Date().timeIntervalSince(lastTrigger) < shortcutCooldownInterval {
            return
        }

        guard !shortcutCurrentKeyState else { return }

        shortcutCurrentKeyState = true
        lastShortcutTriggerTime = Date()
        shortcutKeyPressEventTime = eventTime
        markFirstHotkeyInvocation()

        switch mode {
        case .toggle, .hybrid:
            if isShortcutHandsFreeMode {
                isShortcutHandsFreeMode = false
                guard canProcessHotkeyAction else { return }
                logger.notice("handleCustomShortcutKeyDown: toggling mini recorder (hands-free toggle)")
                await recorderUIManager.toggleMiniRecorder()
                return
            }

            if !recorderUIManager.isMiniRecorderVisible {
                guard canProcessHotkeyAction else { return }
                logger.notice("handleCustomShortcutKeyDown: toggling mini recorder (key down while not visible)")
                await recorderUIManager.toggleMiniRecorder()
            }

        case .pushToTalk:
            if !recorderUIManager.isMiniRecorderVisible {
                guard canProcessHotkeyAction else { return }
                logger.notice("handleCustomShortcutKeyDown: starting recording (push-to-talk key down)")
                await recorderUIManager.toggleMiniRecorder()
            }
        }
    }

    func handleCustomShortcutKeyUp(eventTime: TimeInterval, mode: HotkeyMode) async {
        guard shortcutCurrentKeyState else { return }
        shortcutCurrentKeyState = false

        switch mode {
        case .toggle:
            isShortcutHandsFreeMode = true

        case .pushToTalk:
            if recorderUIManager.isMiniRecorderVisible {
                guard canProcessHotkeyAction else { return }
                logger.notice("handleCustomShortcutKeyUp: stopping recording (push-to-talk key up)")
                await recorderUIManager.toggleMiniRecorder()
            }

        case .hybrid:
            let pressDuration = shortcutKeyPressEventTime.map { eventTime - $0 } ?? 0
            if pressDuration >= Self.hybridPressThreshold && engine.recordingState == .recording {
                guard canProcessHotkeyAction else { return }
                logger.notice("handleCustomShortcutKeyUp: stopping recording (hybrid push-to-talk, duration=\(pressDuration, privacy: .public)s)")
                await recorderUIManager.toggleMiniRecorder()
            } else {
                isShortcutHandsFreeMode = true
            }
        }

        shortcutKeyPressEventTime = nil
    }

    func markFirstHotkeyInvocation() {
        guard !OnboardingState.shared.firstInvocationDidFire else { return }
        OnboardingState.shared.markFirstInvocation()
        NotificationCenter.default.post(name: .firstInvocationDidFire, object: nil)
    }
}
