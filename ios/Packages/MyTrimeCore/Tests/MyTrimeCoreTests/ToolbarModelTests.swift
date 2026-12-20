// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class ToolbarModelTests: XCTestCase {

    func testItemOrderAndIdentifiers() {
        let model = ToolbarModel(isAsciiMode: false, schemaShortName: "鹤")
        XCTAssertEqual(model.modeTitle, "中")
        XCTAssertEqual(model.schemaShortName, "鹤")
        XCTAssertEqual(model.items.map(\.identifier), [
            "toolbar.mode",
            "toolbar.schema",
            "toolbar.symbols",
            "toolbar.dismiss",
        ])
        XCTAssertEqual(model.items.map(\.action), [
            .toggleMode, .switchSchema, .symbols, .dismiss,
        ])
        XCTAssertEqual(model.items.map(\.title), ["中", "鹤", "符", "收起"])
    }

    func testAsciiModeChangesOnlyModeButtonTitle() {
        let model = ToolbarModel(isAsciiMode: true, schemaShortName: "虎")
        XCTAssertEqual(model.modeTitle, "En")
        XCTAssertEqual(model.items.first?.title, "En")
        XCTAssertEqual(model.items.first?.action, .toggleMode)
        XCTAssertEqual(model.items.map(\.identifier),
                       ToolbarModel(isAsciiMode: false, schemaShortName: "鹤").items.map(\.identifier))
        XCTAssertEqual(model.items.map(\.title), ["En", "虎", "符", "收起"])
    }

    /// P6：工具栏不再有计算器/剪贴板/设置按钮。
    func testRemovedActionsAreGone() {
        XCTAssertNil(ToolbarAction(rawValue: "calculator"))
        XCTAssertNil(ToolbarAction(rawValue: "clipboard"))
        XCTAssertNil(ToolbarAction(rawValue: "settings"))
    }
}
