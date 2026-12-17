// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// 三种布局的行数/键数、地球键有无、宽度权重与大小写渲染。
///
/// 纯值类型，不依赖 UIKit 与 librime，Linux 上直接跑。
final class KeyboardLayoutTests: XCTestCase {

    // MARK: - 中文布局

    func testChineseLayoutShape() {
        let layout = KeyboardLayout.layout(.chinese, needsInputModeSwitchKey: true)

        XCTAssertEqual(layout.kind, .chinese)
        XCTAssertEqual(layout.rows.count, 4, "中文布局应为 4 行（3 行字母 + 1 行功能键）")
        XCTAssertEqual(layout.rows[0].keys.count, 10)
        XCTAssertEqual(layout.rows[1].keys.count, 9)
        // z…m + 删除
        XCTAssertEqual(layout.rows[2].keys.count, 8)
        XCTAssertEqual(layout.letterKeyCount, 26, "26 键 QWERTY")
        XCTAssertTrue(layout.hasGlobeKey)

        XCTAssertEqual(layout.key(id: "key.q")?.action, .character("q"))
        XCTAssertEqual(layout.key(id: "key.m")?.action, .character("m"))
        XCTAssertEqual(layout.key(id: "key.space")?.action, .space)
        XCTAssertEqual(layout.key(id: "key.backspace")?.action, .backspace)
        XCTAssertEqual(layout.key(id: "key.return")?.action, .return)
        XCTAssertEqual(layout.key(id: "key.globe")?.action, .nextKeyboard)
        XCTAssertEqual(layout.key(id: "key.layout.number")?.action, .switchLayout(.number))
        XCTAssertEqual(layout.key(id: "key.layout.english")?.action, .switchLayout(.english))
        XCTAssertEqual(layout.key(id: "key.comma")?.action, .character(","))
        XCTAssertEqual(layout.key(id: "key.comma")?.label, "，")
        XCTAssertEqual(layout.key(id: "key.period")?.action, .character("."))
        XCTAssertEqual(layout.key(id: "key.period")?.label, "。")
        XCTAssertNil(layout.key(id: "key.shift"), "中文布局不需要 Shift（字母直接送 rime）")
    }

    func testChineseLayoutWithoutGlobeKey() {
        let layout = KeyboardLayout.layout(.chinese, needsInputModeSwitchKey: false)
        XCTAssertFalse(layout.hasGlobeKey, "系统只有一种输入模式时不应出现地球键")
        XCTAssertEqual(layout.rows.count, 4)
        XCTAssertEqual(layout.letterKeyCount, 26)
        XCTAssertEqual(layout.rows[3].keys.count, 6)
        XCTAssertEqual(layout.rows[3].keys.map(\.id), [
            "key.layout.english", "key.layout.number", "key.comma",
            "key.space", "key.period", "key.return",
        ])
    }

    // MARK: - 英文布局

    func testEnglishLayoutShape() {
        let layout = KeyboardLayout.layout(.english, needsInputModeSwitchKey: true)

        XCTAssertEqual(layout.kind, .english)
        XCTAssertEqual(layout.rows.count, 4)
        XCTAssertEqual(layout.letterKeyCount, 26)
        XCTAssertEqual(layout.key(id: "key.shift")?.action, .shift)
        XCTAssertEqual(layout.key(id: "key.layout.chinese")?.action, .switchLayout(.chinese))
        XCTAssertEqual(layout.key(id: "key.layout.number")?.action, .switchLayout(.number))
        XCTAssertTrue(layout.hasGlobeKey)
        // 第三行：Shift + z…m + 删除
        XCTAssertEqual(layout.rows[2].keys.count, 9)
        XCTAssertEqual(layout.rows[2].keys.first?.id, "key.shift")
        XCTAssertEqual(layout.rows[2].keys.last?.id, "key.backspace")
    }

    // MARK: - 数字布局

    func testNumberLayoutShape() {
        let layout = KeyboardLayout.layout(.number, needsInputModeSwitchKey: true)

        XCTAssertEqual(layout.kind, .number)
        XCTAssertEqual(layout.rows.count, 3, "数字布局固定 3 行")
        XCTAssertEqual(layout.rows[0].keys.count, 10, "第一行是 0-9")
        XCTAssertEqual(layout.rows[1].keys.count, 10, "第二行是常用符号")
        XCTAssertEqual(layout.rows[2].keys.count, 4, "第三行是 ABC/删除/空格/回车")
        XCTAssertFalse(layout.hasGlobeKey, "数字布局不重复放地球键")
        XCTAssertEqual(layout.letterKeyCount, 0)
        XCTAssertEqual(layout.rows[0].keys.map(\.label),
                       ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"])
        XCTAssertEqual(layout.key(id: "key.1")?.action, .character("1"))
        XCTAssertEqual(layout.key(id: "key.2")?.action, .character("2"))
        XCTAssertEqual(layout.key(id: "key.symbol.at")?.action, .character("@"))
        XCTAssertEqual(layout.key(id: "key.symbol.quote")?.action, .character("\""))
        XCTAssertEqual(layout.key(id: "key.layout.chinese")?.action, .switchLayout(.chinese))
    }

    // MARK: - 宽度与渲染

    func testWidthRatiosArePositive() {
        for kind in LayoutKind.allCases {
            let layout = KeyboardLayout.layout(kind, needsInputModeSwitchKey: true)
            for row in layout.rows {
                XCTAssertGreaterThan(row.totalWidthRatio, 0)
                for key in row.keys {
                    XCTAssertGreaterThan(key.widthRatio, 0, "\(key.id) 的宽度权重必须为正")
                }
            }
            let space = layout.key(id: "key.space")
            let letter = layout.key(id: "key.n") ?? layout.key(id: "key.1")
            XCTAssertNotNil(space)
            XCTAssertNotNil(letter)
            if let space, let letter {
                XCTAssertGreaterThan(space.widthRatio, letter.widthRatio, "空格键应比普通键宽")
            }
        }
    }

    func testKeyIdentifiersAreUnique() {
        for kind in LayoutKind.allCases {
            let layout = KeyboardLayout.layout(kind, needsInputModeSwitchKey: true)
            let ids = layout.keys.map(\.id)
            XCTAssertEqual(ids.count, Set(ids).count, "\(kind) 布局里有重复的按键 id")
        }
    }

    func testDisplayLabelUppercasesLettersOnly() {
        let letter = Key(id: "key.a", label: "a", action: .character("a"))
        XCTAssertEqual(letter.displayLabel(uppercase: false), "a")
        XCTAssertEqual(letter.displayLabel(uppercase: true), "A")
        XCTAssertTrue(letter.isCharacterKey)

        let space = Key(id: "key.space", label: "空格", action: .space)
        XCTAssertEqual(space.displayLabel(uppercase: true), "空格")
        XCTAssertFalse(space.isCharacterKey)

        let digit = Key(id: "key.1", label: "1", action: .character("1"))
        XCTAssertEqual(digit.displayLabel(uppercase: true), "1")
    }

    func testLayoutDispatch() {
        for kind in LayoutKind.allCases {
            XCTAssertEqual(KeyboardLayout.layout(kind, needsInputModeSwitchKey: false).kind, kind)
        }
    }
}
