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
            "toolbar.paste",
            "toolbar.clipboard",
            "toolbar.phrases",
            "toolbar.symbols",
            "toolbar.emoji",
            "toolbar.schema",
            "toolbar.dismiss",
        ])
        XCTAssertEqual(model.items.map(\.action), [
            .toggleMode, .paste, .clipboard, .phrases, .symbols, .emoji, .switchSchema, .dismiss,
        ])
        XCTAssertEqual(model.items.map(\.title), ["中", "粘", "剪", "常用", "符", "表情", "鹤", "收起"])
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
        XCTAssertEqual(model.items.map(\.title), ["En", "粘", "剪", "常用", "符", "表情", "虎", "收起"])
    }

    func testSingleCharacterButtonsKeepFullAccessibilityLabel() {
        let items = ToolbarModel(isAsciiMode: false, schemaShortName: "鹤").items
        XCTAssertEqual(items.first { $0.action == .paste }?.accessibilityLabel, "粘贴")
        XCTAssertEqual(items.first { $0.action == .clipboard }?.accessibilityLabel, "剪贴板")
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
            nil,
            nil,
            nil,
            "face.smiling",
            nil,
            "keyboard.chevron.compact.down",
        ])
    }

    func testEntriesControlOrderVisibilityAndTitle() {
        var settings = KeyboardSettings()
        settings.setHidden(true, for: .emoji)
        settings.setTitle("贴", for: .clipboard)
        settings.setTitle("收", for: .dismiss)
        settings.moveToolbarEntry(.symbols, by: -1)
        let items = ToolbarModel(isAsciiMode: false, schemaShortName: "鹤", entries: settings.toolbar).items
        XCTAssertEqual(items.map(\.title), ["中", "粘", "贴", "符", "常用", "鹤", "收"])
        XCTAssertEqual(items[2].accessibilityLabel, "剪贴板")
        XCTAssertNil(items.last?.systemImage, "图标键改名后显示文字")
        XCTAssertEqual(items.last?.accessibilityLabel, "收起")
    }

    func testTrailingCountStaysBalanced() {
        for (visible, trailing) in [(8, 3), (7, 3), (6, 3), (5, 2), (4, 2), (3, 1), (2, 1), (1, 0)] {
            var settings = KeyboardSettings()
            for entry in settings.toolbar.suffix(8 - visible) { settings.setHidden(true, for: entry.action) }
            let model = ToolbarModel(isAsciiMode: false, schemaShortName: "鹤", entries: settings.toolbar)
            XCTAssertEqual(model.items.count, visible)
            XCTAssertEqual(model.trailingCount, trailing)
        }
    }
}
