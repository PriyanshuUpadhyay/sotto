import XCTest
@testable import Sotto

@MainActor
final class SottoWindowTests: XCTestCase {

    // MARK: - Routing: a Settings key targets a sidebar row
    //
    // `SettingsTab` survives as the routing key (deep links, the search index,
    // the section-jump notifications), but nothing renders it as a second
    // layer — every key maps to exactly one sidebar row.

    func test_everySettingsTab_mapsToASidebarRow() {
        let expected: [SettingsTab: SottoWindowTab] = [
            .general: .general,
            .shortcuts: .shortcuts,
            .models: .models,
            .vocabulary: .dictionary,
            .advanced: .advanced,
        ]
        for tab in SettingsTab.allCases {
            XCTAssertEqual(SottoWindowTab(settingsTab: tab), expected[tab],
                           "\(tab) must target its sidebar row")
        }
    }

    /// The reverse mapping is consistent: every row that answers to a routing
    /// key maps back to itself.
    func test_sidebarRow_settingsTab_roundTrips() {
        for row in SottoWindowTab.allCases {
            guard let key = row.settingsTab else {
                XCTAssertEqual(row, .history, "only History has no Settings routing key")
                continue
            }
            XCTAssertEqual(SottoWindowTab(settingsTab: key), row)
        }
    }

    /// Opening `.selectSettingsTab(.shortcuts)` selects the Shortcuts sidebar
    /// row: the coordinator stages that row and posts the notification the
    /// mounted window reads.
    func test_openSettingsTab_shortcuts_targetsShortcutsSidebarRow() {
        let coordinator = SottoWindowCoordinator.shared
        coordinator.pendingTab = nil
        coordinator.pendingSettingsTarget = nil
        coordinator.registerOpener { _ in }

        var posted: SettingsTab?
        let token = NotificationCenter.default.addObserver(
            forName: .selectSettingsTab, object: nil, queue: nil
        ) { note in posted = SottoWindowView.resolvedTab(from: note) }
        defer { NotificationCenter.default.removeObserver(token) }

        coordinator.open(settingsTab: .shortcuts)

        XCTAssertEqual(coordinator.pendingTab, .shortcuts)
        XCTAssertEqual(coordinator.pendingSettingsTarget, .tab(.shortcuts))
        XCTAssertEqual(posted, .shortcuts)
        XCTAssertEqual(posted.map(SottoWindowTab.init(settingsTab:)), .shortcuts)
    }

    /// A search hit on a dictionary section selects Dictionary and jumps:
    /// `open(settingsSection:)` stages the label AND opens the Dictionary row,
    /// so the jump is not lost when the notification fires before it mounts.
    func test_openSettingsSection_dictionary_selectsDictionaryRow_andStagesJump() {
        let coordinator = SottoWindowCoordinator.shared
        coordinator.pendingTab = nil
        coordinator.pendingSettingsTarget = nil
        coordinator.registerOpener { _ in }

        coordinator.open(settingsSection: .vocabulary, label: "Word Replacements")

        XCTAssertEqual(coordinator.pendingTab, .dictionary)
        XCTAssertEqual(coordinator.pendingSettingsTarget,
                       .section(tab: .vocabulary, label: "Word Replacements"))

        // Navigating to a different row invalidates it — it must not fire on a
        // later manual visit to Dictionary.
        coordinator.open(tab: .history, activate: false)
        XCTAssertNil(coordinator.pendingSettingsTarget)
    }

    /// Re-opening the SAME row keeps the staged jump — only navigating away
    /// drops it.
    func test_stagedTarget_survivesOpeningItsOwnRow() {
        let coordinator = SottoWindowCoordinator.shared
        coordinator.pendingTab = nil
        coordinator.pendingSettingsTarget = nil
        coordinator.registerOpener { _ in }

        coordinator.open(settingsSection: .advanced, label: "Backup & Restore")
        coordinator.open(tab: .advanced, activate: false)

        XCTAssertEqual(coordinator.pendingSettingsTarget,
                       .section(tab: .advanced, label: "Backup & Restore"))
    }

    // MARK: - Behavioral: resolvedTab is what .onReceive reads

    func test_resolvedTab_returnsTabFromUserInfo() {
        for tab in SettingsTab.allCases {
            let note = Notification(name: .selectSettingsTab, object: nil, userInfo: ["tab": tab])
            XCTAssertEqual(
                SottoWindowView.resolvedTab(from: note), tab,
                "resolvedTab must map userInfo[\"tab\"] to the SettingsTab so .selectSettingsTab selects its row."
            )
        }
    }

    func test_resolvedTab_returnsNilWhenUserInfoMissing() {
        let note = Notification(name: .selectSettingsTab, object: nil, userInfo: nil)
        XCTAssertNil(
            SottoWindowView.resolvedTab(from: note),
            "resolvedTab must return nil when no tab is supplied so selection is left unchanged."
        )
    }

    func test_resolvedTab_returnsNilWhenUserInfoWrongType() {
        let note = Notification(name: .selectSettingsTab, object: nil, userInfo: ["tab": "models"])
        XCTAssertNil(
            SottoWindowView.resolvedTab(from: note),
            "resolvedTab must return nil when userInfo[\"tab\"] is not a SettingsTab so selection is left unchanged."
        )
    }

    // MARK: - On-demand opener
    // The window is opened on demand via a single stable WindowGroup id, and a
    // requested tab is staged for the window to read when it appears. This is
    // the seam History routing + "Open Sotto…" both drive.

    func test_open_stagesTab_andInvokesOpenerWithWindowID() {
        let coordinator = SottoWindowCoordinator.shared
        coordinator.pendingTab = nil
        var openedID: String?
        coordinator.registerOpener { openedID = $0 }

        // activate:false keeps the unit test from touching activation policy /
        // stealing foreground focus during the headless test run.
        coordinator.open(tab: .history, activate: false)

        XCTAssertEqual(openedID, SottoWindowCoordinator.windowID)
        XCTAssertEqual(coordinator.pendingTab, .history)
    }
}
