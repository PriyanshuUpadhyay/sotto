import Foundation
import KeyboardShortcuts
import Carbon
import AppKit
import os

extension KeyboardShortcuts.Name {
    static let toggleMiniRecorder = Self("toggleMiniRecorder")
    /// Single "Paste" shortcut — pastes the produced text (enhanced if present,
    /// else raw) via `LastTranscriptionService.pasteLastEnhancement`.
    static let pasteLastEnhancement = Self("pasteLastEnhancement")
    static let retryLastTranscription = Self("retryLastTranscription")
    static let openHistoryWindow = Self("openHistoryWindow")
    static let quickAddToDictionary = Self("quickAddToDictionary")

    /// ⌘K command palette — global summon. UNBOUND by default (no `default:`),
    /// so it never intercepts ⌘K system-wide until the user binds it in
    /// Settings → Shortcuts. The app-focused ⌘K lives on the main window scene.
    static let commandPalette = Self("commandPalette")
}

@MainActor
class HotkeyManager: ObservableObject {
    @Published var selectedHotkey1: HotkeyOption {
        didSet {
            UserDefaults.standard.set(selectedHotkey1.rawValue, forKey: "selectedHotkey1")
            setupHotkeyMonitoring()
        }
    }
    @Published var hotkeyMode1: HotkeyMode {
        didSet {
            UserDefaults.standard.set(hotkeyMode1.rawValue, forKey: "hotkeyMode1")
        }
    }

    let logger = Logger(subsystem: OSLogSubsystems.app, category: "HotkeyManager")
    var engine: SottoEngine
    var recorderUIManager: RecorderUIManager
    private var miniRecorderShortcutManager: MiniRecorderShortcutManager

    // MARK: - Helper Properties
    var canProcessHotkeyAction: Bool {
        engine.recordingState != .transcribing && engine.recordingState != .enhancing && engine.recordingState != .busy
    }
    
    // NSEvent monitoring for modifier keys
    private var globalEventMonitor: Any?
    private var localEventMonitor: Any?

    /// True while the Fn tap takes Fn presses away from macOS, so the system
    /// Fn (🌐) action cannot fire. Settings hides its Fn warning then.
    @Published private(set) var isBlockingSystemFnAction = false
    private var fnEventTap: FnKeyEventTap?
    /// Retries the tap while macOS refuses it (Accessibility not granted yet).
    private var fnTapRetryTask: Task<Void, Never>?

    // Key state tracking
    var currentKeyState = false
    var keyPressEventTime: TimeInterval?
    var isHandsFreeMode = false

    // Debounce for Fn key
    var fnDebounceTask: Task<Void, Never>?
    var pendingFnKeyState: Bool? = nil
    var pendingFnEventTime: TimeInterval? = nil

    // Fn chord guard (Toggle mode): monitors live only while Fn is held.
    var fnTapTracker = FnTapTracker()
    var chordGlobalMonitor: Any?
    var chordLocalMonitor: Any?

    // Keyboard shortcut state tracking
    var shortcutKeyPressEventTime: TimeInterval?
    var isShortcutHandsFreeMode = false
    var shortcutCurrentKeyState = false
    var lastShortcutTriggerTime: Date?
    let shortcutCooldownInterval: TimeInterval = 0.5

    static let hybridPressThreshold: TimeInterval = 0.5

    init(engine: SottoEngine, recorderUIManager: RecorderUIManager) {
        self.selectedHotkey1 = HotkeyOption(rawValue: UserDefaults.standard.string(forKey: "selectedHotkey1") ?? "") ?? .rightCommand

        self.hotkeyMode1 = HotkeyMode(rawValue: UserDefaults.standard.string(forKey: "hotkeyMode1") ?? "") ?? .hybrid

        self.engine = engine
        self.recorderUIManager = recorderUIManager
        self.miniRecorderShortcutManager = MiniRecorderShortcutManager(engine: engine, recorderUIManager: recorderUIManager)

        // Headless test guard: never register global hotkeys or event monitors
        // under XCTest — they would hijack the user's keyboard system-wide while
        // tests run. All stored properties are initialized above, so returning
        // here leaves a fully-constructed (but inert) manager.
        guard !AppRuntimeMode.isHeadlessTest else { return }

        KeyboardShortcuts.onKeyUp(for: .pasteLastEnhancement) { [weak self] in
            guard let self = self else { return }
            Task { @MainActor in
                LastTranscriptionService.pasteLastEnhancement(from: self.engine.modelContext)
            }
        }

        KeyboardShortcuts.onKeyUp(for: .retryLastTranscription) { [weak self] in
            guard let self = self else { return }
            Task { @MainActor in
                LastTranscriptionService.retryLastTranscription(
                    from: self.engine.modelContext,
                    transcriptionModelManager: self.engine.transcriptionModelManager,
                    serviceRegistry: self.engine.serviceRegistry,
                    enhancementService: self.engine.enhancementService
                )
            }
        }

        KeyboardShortcuts.onKeyUp(for: .openHistoryWindow) {
            Task { @MainActor in
                SottoWindowCoordinator.shared.open(tab: .history)
            }
        }

        KeyboardShortcuts.onKeyDown(for: .commandPalette) { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                CommandPaletteController.shared.toggle(engine: self.engine)
            }
        }

        KeyboardShortcuts.onKeyUp(for: .quickAddToDictionary) { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                DictionaryQuickAddManager.shared.toggle(modelContainer: self.engine.modelContext.container)
            }
        }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            self.setupHotkeyMonitoring()
        }
    }
    
    private func setupHotkeyMonitoring() {
        removeAllMonitoring()

        setupModifierKeyMonitoring()
        setupCustomShortcutMonitoring()
    }

    private func setupModifierKeyMonitoring() {
        // Only set up if the hotkey is a modifier key
        guard selectedHotkey1.isModifierKey && selectedHotkey1 != .none else { return }

        if selectedHotkey1 == .fn {
            // The tap drops the Fn events, so the NSEvent monitors below would
            // never see them; the tap feeds the same handler instead.
            let tap = FnKeyEventTap { [weak self] event in
                Task { @MainActor in await self?.handleModifierKeyEvent(event) }
            }
            if tap.start() {
                fnEventTap = tap
                isBlockingSystemFnAction = true
                logger.notice("fn tap: on — macOS Fn (globe) action blocked")
                return
            }
            logger.error("fn tap: macOS refused the tap (axTrusted=\(AXIsProcessTrusted(), privacy: .public)) — listening only, so the macOS Fn action can still fire")
            scheduleFnTapRetry()
        }

        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self = self else { return }
            Task { @MainActor in
                await self.handleModifierKeyEvent(event)
            }
        }
        
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self = self else { return event }
            Task { @MainActor in
                await self.handleModifierKeyEvent(event)
            }
            return event
        }
    }
    
    private func setupCustomShortcutMonitoring() {
        if selectedHotkey1 == .custom {
            KeyboardShortcuts.onKeyDown(for: .toggleMiniRecorder) { [weak self] in
                let eventTime = ProcessInfo.processInfo.systemUptime
                Task { @MainActor in await self?.handleCustomShortcutKeyDown(eventTime: eventTime, mode: self?.hotkeyMode1 ?? .toggle) }
            }
            KeyboardShortcuts.onKeyUp(for: .toggleMiniRecorder) { [weak self] in
                let eventTime = ProcessInfo.processInfo.systemUptime
                Task { @MainActor in await self?.handleCustomShortcutKeyUp(eventTime: eventTime, mode: self?.hotkeyMode1 ?? .toggle) }
            }
        }
    }

    private func scheduleFnTapRetry() {
        fnTapRetryTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, !Task.isCancelled, self.selectedHotkey1 == .fn else { return }
                if AXIsProcessTrusted() {
                    self.setupHotkeyMonitoring()
                    return
                }
            }
        }
    }

    private func removeAllMonitoring() {
        fnTapRetryTask?.cancel()
        fnTapRetryTask = nil
        fnEventTap?.stop()
        fnEventTap = nil
        isBlockingSystemFnAction = false

        if let monitor = globalEventMonitor {
            NSEvent.removeMonitor(monitor)
            globalEventMonitor = nil
        }

        if let monitor = localEventMonitor {
            NSEvent.removeMonitor(monitor)
            localEventMonitor = nil
        }

        removeChordMonitors()
        _ = fnTapTracker.fnUp()

        resetKeyStates()
    }

    private func resetKeyStates() {
        currentKeyState = false
        keyPressEventTime = nil
        isHandsFreeMode = false
        shortcutCurrentKeyState = false
        shortcutKeyPressEventTime = nil
        isShortcutHandsFreeMode = false
    }

    // Computed property for backward compatibility with UI
    var isShortcutConfigured: Bool {
        (selectedHotkey1 == .custom) ? (KeyboardShortcuts.getShortcut(for: .toggleMiniRecorder) != nil) : true
    }

    func updateShortcutStatus() {
        // Called when a custom shortcut changes
        if selectedHotkey1 == .custom {
            setupHotkeyMonitoring()
        }
    }

    deinit {
        Task { @MainActor in
            removeAllMonitoring()
        }
    }
}
