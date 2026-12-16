import Testing
@testable import Sotto

struct FnTapTrackerTests {
    @Test func cleanTapFires() {
        var t = FnTapTracker()
        t.fnDown()
        #expect(t.fnUp() == true)
    }

    @Test func chordSuppresses() {
        var t = FnTapTracker()
        t.fnDown()
        t.otherKeyDown()
        #expect(t.fnUp() == false)
    }

    @Test func multipleChordKeysStillSuppress() {
        var t = FnTapTracker()
        t.fnDown()
        t.otherKeyDown()
        t.otherKeyDown()
        #expect(t.fnUp() == false)
    }

    @Test func keyDownWhileNotHeldIgnored() {
        var t = FnTapTracker()
        t.otherKeyDown()
        t.fnDown()
        #expect(t.fnUp() == true)
    }

    @Test func upWithoutDownDoesNotFire() {
        var t = FnTapTracker()
        #expect(t.fnUp() == false)
    }

    @Test func chordStateResetsForNextTap() {
        var t = FnTapTracker()
        t.fnDown()
        t.otherKeyDown()
        _ = t.fnUp()
        t.fnDown()
        #expect(t.fnUp() == true)
    }

    @Test func spuriousRedundantDownKeepsChordFlag() {
        var t = FnTapTracker()
        t.fnDown()
        t.otherKeyDown()
        t.fnDown() // macOS flags-changed blip mid-hold must not clear the chord
        #expect(t.fnUp() == false)
    }
}

struct HotkeyEventFreshnessTests {
    @Test func freshEventsPassWithinMaxAge() {
        #expect(HotkeyEventFreshness.isFresh(eventTimestamp: 100.0, now: 100.05) == true)
        #expect(HotkeyEventFreshness.isFresh(eventTimestamp: 100.0, now: 100.5) == true)
    }

    @Test func staleQueuedEventsAreRejected() {
        #expect(HotkeyEventFreshness.isFresh(eventTimestamp: 100.0, now: 100.51) == false)
        #expect(HotkeyEventFreshness.isFresh(eventTimestamp: 100.0, now: 110.08) == false)
    }

    @Test func syntheticZeroTimestampIsTreatedAsFresh() {
        #expect(HotkeyEventFreshness.isFresh(eventTimestamp: 0, now: 500.0) == true)
        #expect(HotkeyEventFreshness.isAfterRecordingStart(eventTimestamp: 0, recordingStartedAt: 499.0) == true)
    }

    @Test func toggleReleasePredatingRecordingStartIsRejected() {
        #expect(HotkeyEventFreshness.isAfterRecordingStart(eventTimestamp: 100.35, recordingStartedAt: 100.53) == false)
        #expect(HotkeyEventFreshness.isAfterRecordingStart(eventTimestamp: 100.53, recordingStartedAt: 100.53) == true)
        #expect(HotkeyEventFreshness.isAfterRecordingStart(eventTimestamp: 102.00, recordingStartedAt: 100.53) == true)
        #expect(HotkeyEventFreshness.isAfterRecordingStart(eventTimestamp: 100.35, recordingStartedAt: nil) == true)
    }
}
