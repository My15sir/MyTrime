// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import UIKit
import XCTest

/// 在系统 App 里弹出**真正的键盘扩展**，检查按键没有被宿主压矮或拉高。
///
/// 预览页不经过系统的键盘容器，测不出高度约束失效（0.4.2 及以前高度约束被系统忽略）。
/// 需要先由 `ios/Scripts/enable-simulator-keyboard.sh` 启用键盘，因此默认跳过，
/// 只在 `ios-keyboard-height.yml` 里设置 `TEST_RUNNER_MYTRIME_REAL_KEYBOARD=1` 运行。
final class RealKeyboardHeightUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = true
        guard ProcessInfo.processInfo.environment["MYTRIME_REAL_KEYBOARD"] == "1" else {
            throw XCTSkip("未启用真实键盘扩展，跳过")
        }
    }

    @MainActor
    func testHeightInSettingsSearch() {
        let app = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        app.launch()
        app.swipeDown()
        check(app, field: app.searchFields.firstMatch, name: "settings")
    }

    @MainActor
    func testHeightInContacts() {
        let app = XCUIApplication(bundleIdentifier: "com.apple.MobileAddressBook")
        app.launch()
        check(app, field: app.searchFields.firstMatch, name: "contacts")
    }

    @MainActor
    func testHeightInSafari() {
        let app = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        app.launch()
        check(app, field: app.textFields.firstMatch, name: "safari")
    }

    @MainActor
    private func check(_ app: XCUIApplication, field: XCUIElement, name: String) {
        guard field.waitForExistence(timeout: 30) else {
            attach(name: "real-\(name)-no-field")
            print("HEIGHT host=\(name) no-field\n\(app.debugDescription)")
            XCTFail("\(name)：找不到输入框")
            return
        }
        for round in 1...2 {
            field.tap()
            let key = app.descendants(matching: .any).matching(identifier: "key.q").firstMatch
            let found = key.waitForExistence(timeout: 20)
            sleep(2)
            attach(name: "real-\(name)-\(round)")
            guard found else {
                print("HEIGHT host=\(name) round=\(round) no-key\n\(app.debugDescription)")
                XCTFail("\(name)：没有出现 MyTrime 键盘")
                return
            }
            let height = key.frame.height
            print("HEIGHT host=\(name) round=\(round) key.q=\(key.frame)")
            XCTAssertGreaterThanOrEqual(height, 44, "\(name) 第 \(round) 次弹出：按键被压矮")
            XCTAssertLessThan(height, 54, "\(name) 第 \(round) 次弹出：按键被拉高")
            // 系统容器比键盘高时，按键上方会露出一大块空白；输入框应紧挨键盘。
            let gap = key.frame.minY - field.frame.maxY
            print("HEIGHT host=\(name) round=\(round) field=\(field.frame) gap=\(gap)")
            XCTAssertLessThan(gap, 120, "\(name) 第 \(round) 次弹出：键盘上方有空白")
            // 切到后台再回来，覆盖重新弹出的情况。
            XCUIDevice.shared.press(.home)
            app.activate()
        }
    }

    @MainActor
    private func attach(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
