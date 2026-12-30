// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

final class MiniTests: XCTestCase {
    @MainActor
    func testHosts() {
        continueAfterFailure = true
        for host in ["org.example.mini", "org.example.minicompat", "com.apple.MobileAddressBook"] {
            let app = XCUIApplication(bundleIdentifier: host)
            app.launch()
            let apple = host.hasPrefix("com.apple")
            let field = apple ? app.searchFields.firstMatch : app.textFields["mini.field"]
            guard field.waitForExistence(timeout: 20) else { print("MINI host=\(host) no-field"); continue }
            for round in 1...3 {
                field.tap()
                sleep(3)
                let frame = apple ? "-" : app.staticTexts["mini.kb"].label
                print("MINI host=\(host) round=\(round) \(frame)")
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "\(host)-\(round)"
                shot.lifetime = .keepAlways
                add(shot)
                XCUIDevice.shared.press(.home)
                app.activate()
            }
            app.terminate()
        }
    }
}
