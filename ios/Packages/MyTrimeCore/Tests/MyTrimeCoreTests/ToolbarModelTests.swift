// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class ToolbarModelTests: XCTestCase {

    func testItemOrderAndIdentifiers() {
        let model = ToolbarModel(isAsciiMode: false)
        XCTAssertEqual(model.modeTitle, "中")
        XCTAssertEqual(model.items.map(\.identifier), [
            "toolbar.mode",
            "toolbar.calculator",
            "toolbar.symbols",
            "toolbar.clipboard",
            "toolbar.dismiss",
            "toolbar.settings",
        ])
        XCTAssertEqual(model.items.map(\.action), [
            .toggleMode, .calculator, .symbols, .clipboard, .dismiss, .settings,
        ])
        XCTAssertEqual(model.items.first?.title, "中")
        XCTAssertEqual(model.items.map(\.title), ["中", "计", "符", "剪贴板", "收起键盘", "设置"])
    }

    func testAsciiModeChangesOnlyModeButtonTitle() {
        let model = ToolbarModel(isAsciiMode: true)
        XCTAssertEqual(model.modeTitle, "En")
        XCTAssertEqual(model.items.first?.title, "En")
        XCTAssertEqual(model.items.first?.action, .toggleMode)
        XCTAssertEqual(model.items.map(\.identifier), ToolbarModel(isAsciiMode: false).items.map(\.identifier))
    }
}
