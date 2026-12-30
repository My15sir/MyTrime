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
            "toolbar.clipboard",
            "toolbar.phrases",
            "toolbar.symbols",
            "toolbar.emoji",
            "toolbar.dismiss",
        ])
        XCTAssertEqual(model.items.map(\.action), [
            .toggleMode, .switchSchema, .clipboard, .phrases, .symbols, .emoji, .dismiss,
        ])
        XCTAssertEqual(model.items.map(\.title), ["中", "鹤", "剪贴板", "常用", "符", "表情", "收起"])
        XCTAssertEqual(ToolbarModel.clipboardIdentifier, "toolbar.clipboard")
        XCTAssertEqual(ToolbarModel.emojiIdentifier, "toolbar.emoji")
    }

    func testAsciiModeChangesOnlyModeButtonTitle() {
        let model = ToolbarModel(isAsciiMode: true, schemaShortName: "虎")
        XCTAssertEqual(model.modeTitle, "En")
        XCTAssertEqual(model.items.first?.title, "En")
        XCTAssertEqual(model.items.first?.action, .toggleMode)
        XCTAssertEqual(model.items.map(\.identifier),
                       ToolbarModel(isAsciiMode: false, schemaShortName: "鹤").items.map(\.identifier))
        XCTAssertEqual(model.items.map(\.title), ["En", "虎", "剪贴板", "常用", "符", "表情", "收起"])
    }

    func testRemovedActionsAreGone() {
        XCTAssertNil(ToolbarAction(rawValue: "calculator"))
        XCTAssertNil(ToolbarAction(rawValue: "settings"))
        XCTAssertEqual(ToolbarAction(rawValue: "clipboard"), .clipboard)
        XCTAssertEqual(ToolbarAction(rawValue: "emoji"), .emoji)
    }

    func testIconItemsHaveSystemImage() {
        let model = ToolbarModel(isAsciiMode: false, schemaShortName: "鹤")
        XCTAssertEqual(model.items.map(\.systemImage), [
            nil,
            nil,
            "doc.on.clipboard",
            nil,
            nil,
            "face.smiling",
            "keyboard.chevron.compact.down",
        ])
    }
}
