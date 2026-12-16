import Foundation

/// Tap-vs-chord decision for the Fn hotkey in Toggle mode: a tap (down→up with
/// no other key pressed during the hold) fires; Fn held as a modifier (Fn+F12)
/// suppresses. Pure state; HotkeyManager owns the NSEvent monitors that feed it.
struct FnTapTracker {
    private var isHeld = false
    private var chorded = false

    mutating func fnDown() {
        guard !isHeld else { return } // flags-changed blip mid-hold: keep chord state
        isHeld = true
        chorded = false
    }

    mutating func otherKeyDown() {
        if isHeld { chorded = true }
    }

    mutating func fnUp() -> Bool {
        defer { isHeld = false; chorded = false }
        return isHeld && !chorded
    }
}

/// Pure freshness checks for modifier hotkey events dispatched onto `@MainActor`.
///
/// `FnKeyEventTap` captures events on its own thread and forwards them via
/// `DispatchQueue.main.async`. If `@MainActor` stalls briefly, buffered events
/// arrive with an old monotonic `NSEvent.timestamp` (`systemUptime`). Dropping
/// stale or pre-recording-start toggle taps prevents delayed phantom toggles and
/// prevents a buffered tap from immediately terminating a brand-new recording.
enum HotkeyEventFreshness {
    static let maxEventAge: TimeInterval = 0.5

    /// `false` when a real monotonic timestamp (`> 0`) is older than `maxAge`
    /// relative to `now`. Non-positive timestamps (synthetic events) pass.
    static func isFresh(
        eventTimestamp: TimeInterval,
        now: TimeInterval,
        maxAge: TimeInterval = maxEventAge
    ) -> Bool {
        guard eventTimestamp > 0, now >= eventTimestamp else { return true }
        return (now - eventTimestamp) <= maxAge
    }

    /// For Toggle-mode stop taps: a release whose timestamp predates the current
    /// recording start cannot have been meant to stop that recording.
    static func isAfterRecordingStart(
        eventTimestamp: TimeInterval,
        recordingStartedAt: TimeInterval?
    ) -> Bool {
        guard eventTimestamp > 0, let recordingStartedAt else { return true }
        return eventTimestamp >= recordingStartedAt
    }
}
