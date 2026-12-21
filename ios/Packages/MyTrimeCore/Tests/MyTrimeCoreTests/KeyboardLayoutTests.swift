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
        XCTAssertNil(layout.key(id: "key.layout.english"))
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
        XCTAssertEqual(layout.rows[3].keys.count, 5)
        XCTAssertEqual(layout.rows[3].keys.map(\.id), [
            "key.layout.number", "key.comma",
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
        XCTAssertEqual(layout.rows.count, 4, "数字布局固定 4 行")
        XCTAssertEqual(layout.rows[0].keys.count, 10, "第一行是 0-9")
        XCTAssertEqual(layout.rows[1].keys.count, 10, "第二行是常用符号")
        XCTAssertEqual(layout.rows[2].keys.count, 7, "第三行是 #+= / 5 个标点 / 删除")
        XCTAssertEqual(layout.rows[3].keys.count, 4, "第四行是 中/地球/空格/回车")
        XCTAssertTrue(layout.hasGlobeKey)
        XCTAssertEqual(layout.letterKeyCount, 0)
        XCTAssertEqual(layout.rows[0].keys.map(\.label),
                       ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"])
        XCTAssertEqual(layout.key(id: "key.1")?.action, .character("1"))
        XCTAssertEqual(layout.key(id: "key.2")?.action, .character("2"))
        XCTAssertEqual(layout.key(id: "key.symbol.at")?.action, .character("@"))
        XCTAssertEqual(layout.key(id: "key.symbol.quote")?.action, .character("\""))
        XCTAssertEqual(layout.key(id: "key.layout.chinese")?.action, .switchLayout(.chinese))
        XCTAssertEqual(layout.key(id: "key.layout.symbols")?.action, .switchLayout(.symbols))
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
            let letter = layout.key(id: "key.n") ?? layout.key(id: "key.1") ?? layout.key(id: "key.symbol.plus")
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

    // MARK: - P9 布局重排与上滑副字符

    func testChineseLayoutRowsAreStaggeredAndEqualWidth() {
        let l = KeyboardLayout.layout(.chinese, needsInputModeSwitchKey: true)
        XCTAssertNil(l.key(id: "key.layout.english"), "中英只由工具栏 中/En 切换")
        XCTAssertEqual(l.rows[1].leadingInset, 0.5)
        XCTAssertEqual(l.rows[1].trailingInset, 0.5)
        XCTAssertEqual(l.rows[2].leadingInset, 1.5)
        // 三行字母键单位宽一致：行总权重（含留白）相同
        let totals = l.rows.prefix(3).map { $0.totalWidthRatio + $0.leadingInset + $0.trailingInset }
        XCTAssertEqual(totals[0], 10)
        XCTAssertEqual(totals[1], 10)
        XCTAssertEqual(totals[2], 10)
    }

    func testSwipeUpAssignments() {
        let l = KeyboardLayout.layout(.chinese, needsInputModeSwitchKey: false)
        XCTAssertEqual(l.key(id: "key.z")?.swipeUp, .character("`"))
        XCTAssertEqual(l.key(id: "key.q")?.swipeUpLabel, "1")
        XCTAssertEqual(l.key(id: "key.p")?.swipeUpLabel, "0")
        XCTAssertEqual(l.key(id: "key.b")?.swipeUp, .character("/"))
    }

    func testAsciiModeChineseLayoutHasShift() {
        let l = KeyboardLayout.layout(.chinese, needsInputModeSwitchKey: true, asciiMode: true)
        XCTAssertNotNil(l.key(id: "key.shift"))
        XCTAssertEqual(l.kind, .chinese)
    }

    func testNumberLayoutHasFourRowsAndPunctuation() {
        let l = KeyboardLayout.layout(.number, needsInputModeSwitchKey: true)
        XCTAssertEqual(l.rows.count, 4)
        XCTAssertEqual(l.key(id: "key.symbol.question")?.action, .character("?"))
        XCTAssertEqual(l.key(id: "key.symbol.exclam")?.action, .character("!"))
        XCTAssertEqual(l.key(id: "key.symbol.period")?.action, .character("."))
        XCTAssertEqual(l.key(id: "key.symbol.comma")?.action, .character(","))
        XCTAssertEqual(l.key(id: "key.symbol.apostrophe")?.action, .character("'"))
        XCTAssertEqual(l.key(id: "key.layout.symbols")?.action, .switchLayout(.symbols))
        XCTAssertEqual(l.key(id: "key.layout.symbols")?.label, "#+=")
        XCTAssertEqual(l.key(id: "key.layout.chinese")?.label, "中")
        XCTAssertEqual(l.key(id: "key.layout.chinese")?.action, .switchLayout(.chinese))
    }

    func testSymbolsLayoutShape() {
        let l = KeyboardLayout.layout(.symbols, needsInputModeSwitchKey: true)
        XCTAssertEqual(l.kind, .symbols)
        XCTAssertEqual(l.rows.count, 4)
        XCTAssertEqual(l.rows[0].keys.count, 10)
        XCTAssertEqual(l.rows[1].keys.count, 10)
        XCTAssertEqual(l.rows[2].keys.count, 7)
        XCTAssertEqual(l.key(id: "key.symbol.plus")?.action, .character("+"))
        XCTAssertEqual(l.key(id: "key.symbol.equal")?.action, .character("="))
        XCTAssertEqual(l.key(id: "key.layout.number")?.action, .switchLayout(.number))
        XCTAssertEqual(l.key(id: "key.layout.number")?.label, "123")
        XCTAssertEqual(l.key(id: "key.layout.chinese")?.action, .switchLayout(.chinese))
        XCTAssertTrue(l.hasGlobeKey)
    }
}
