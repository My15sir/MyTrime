// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// 布局值类型的基本不变量：行数、26 键、地球键、行宽（含留白）、唯一 id 与大小写渲染。
final class KeyboardLayoutTests: XCTestCase {

    // MARK: - 主布局（内置兜底）

    func testChineseLayoutShape() {
        let layout = KeyboardLayoutStore.builtin.layout(.chinese, needsInputModeSwitchKey: true)

        XCTAssertEqual(layout.kind, .chinese)
        XCTAssertEqual(layout.rows.count, 4, "主布局应为 4 行（3 行字母 + 1 行功能键）")
        XCTAssertEqual(layout.rows[0].keys.count, 10)
        XCTAssertEqual(layout.rows[1].keys.count, 9)
        // Shift + z…m + 删除
        XCTAssertEqual(layout.rows[2].keys.count, 9)
        XCTAssertEqual(layout.letterKeyCount, 26, "26 键 QWERTY")
        XCTAssertTrue(layout.hasGlobeKey)

        XCTAssertEqual(layout.key(id: "key.q")?.action, .character("q"))
        XCTAssertEqual(layout.key(id: "key.m")?.action, .character("m"))
        XCTAssertEqual(layout.key(id: "key.shift")?.action, .shift)
        XCTAssertEqual(layout.key(id: "key.space")?.action, .space)
        XCTAssertEqual(layout.key(id: "key.backspace")?.action, .backspace)
        XCTAssertEqual(layout.key(id: "key.return")?.action, .return)
        XCTAssertEqual(layout.key(id: "key.globe")?.action, .nextKeyboard)
        XCTAssertEqual(layout.key(id: "key.layout.number")?.action, .switchLayout(.number))
        XCTAssertEqual(layout.key(id: "key.comma")?.action, .character(","))
        XCTAssertEqual(layout.key(id: "key.period")?.action, .character("."))
    }

    func testChineseLayoutWithoutGlobeKey() {
        let layout = KeyboardLayoutStore.builtin.layout(.chinese, needsInputModeSwitchKey: false)
        XCTAssertFalse(layout.hasGlobeKey)
        XCTAssertEqual(layout.rows.count, 4)
        XCTAssertEqual(layout.letterKeyCount, 26)
        XCTAssertEqual(layout.rows[3].keys.map(\.id), [
            "key.layout.number", "key.comma",
            "key.space", "key.period", "key.return",
        ])
    }

    func testRowTotalWidthRatioIncludesSpacers() {
        let layout = KeyboardLayoutStore.builtin.layout(.chinese, needsInputModeSwitchKey: false)
        XCTAssertEqual(layout.rows[0].totalWidthRatio, 100, accuracy: 0.001)
        XCTAssertEqual(layout.rows[1].totalWidthRatio, 95, accuracy: 0.001)
        XCTAssertEqual(layout.rows[2].totalWidthRatio, 100, accuracy: 0.001)
        XCTAssertEqual(layout.rows[3].totalWidthRatio, 100, accuracy: 0.001)
        if case let .spacer(leading) = layout.rows[1].items.first {
            XCTAssertEqual(leading, 5, accuracy: 0.001)
        } else {
            XCTFail("第二行首项应为宽度 5 的留白")
        }
    }

    // MARK: - 数字布局（内置兜底）

    func testNumberLayoutShape() {
        let layout = KeyboardLayoutStore.builtin.layout(.number, needsInputModeSwitchKey: true)

        XCTAssertEqual(layout.kind, .number)
        XCTAssertEqual(layout.rows.count, 4, "数字布局固定 4 行")
        for row in layout.rows {
            XCTAssertEqual(row.keys.count, 6, "数字布局每行 6 键")
        }
        XCTAssertFalse(layout.hasGlobeKey, "数字页不放地球键，点返回即可")
        XCTAssertEqual(layout.letterKeyCount, 0)
        XCTAssertEqual(layout.key(id: "key.1")?.action, .character("1"))
        XCTAssertEqual(layout.key(id: "key.0")?.action, .character("0"))
        XCTAssertEqual(layout.key(id: "key.layout.chinese")?.action, .switchLayout(.chinese))
        XCTAssertEqual(layout.key(id: "key.layout.english")?.action, .switchToEnglish)
        XCTAssertEqual(layout.key(id: "key.pair.brace")?.action, .pair("{}"))
        XCTAssertEqual(layout.key(id: "key.pair.paren")?.action, .pair("()"))
    }

    // MARK: - 通用不变量

    func testWidthRatiosArePositive() {
        for kind in LayoutKind.allCases {
            let layout = KeyboardLayoutStore.builtin.layout(kind, needsInputModeSwitchKey: true)
            for row in layout.rows {
                XCTAssertGreaterThan(row.totalWidthRatio, 0)
                for key in row.keys {
                    XCTAssertGreaterThan(key.widthRatio, 0, "\(key.id) 的宽度权重必须为正")
                }
            }
        }
    }

    func testKeyIdentifiersAreUnique() {
        for kind in LayoutKind.allCases {
            let layout = KeyboardLayoutStore.builtin.layout(kind, needsInputModeSwitchKey: true)
            let ids = layout.keys.map(\.id)
            XCTAssertEqual(ids.count, Set(ids).count, "\(kind) 布局里有重复的按键 id")
        }
    }

    func testDisplayLabelUppercasesLettersOnly() {
        let letter = Key(id: "key.a", label: "a", action: .character("a"), widthRatio: 10)
        XCTAssertEqual(letter.displayLabel(uppercase: false), "a")
        XCTAssertEqual(letter.displayLabel(uppercase: true), "A")
        XCTAssertTrue(letter.isCharacterKey)

        let space = Key(id: "key.space", label: "空格", action: .space, widthRatio: 38)
        XCTAssertEqual(space.displayLabel(uppercase: true), "空格")
        XCTAssertFalse(space.isCharacterKey)

        let digit = Key(id: "key.1", label: "1", action: .character("1"), widthRatio: 16.6)
        XCTAssertEqual(digit.displayLabel(uppercase: true), "1")
    }

    func testLayoutKindsAreOnlyChineseAndNumber() {
        XCTAssertEqual(LayoutKind.allCases, [.chinese, .number])
    }
}
