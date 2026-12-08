import XCTest
@testable import Sotto

@MainActor
final class SettingsWindowTests: XCTestCase {

    /// ⌘, / the Settings menu item is a shortcut to the main window's General
    /// row — the Settings scene hosts no surface of its own any more.
    func test_settingsScene_forwardsToTheGeneralSidebarRow() {
        let coordinator = SottoWindowCoordinator.shared
        coordinator.pendingTab = nil
        coordinator.pendingSettingsTarget = nil
        coordinator.registerOpener { _ in }

        SettingsWindow.openMainWindowOnGeneral()

        XCTAssertEqual(coordinator.pendingTab, .general)
    }
}
