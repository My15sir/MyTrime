// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// P10 输入状态机新动作测试：成对符号、光标移动、日期、全清、中文 Shift、EN 键、toggleAscii。
final class InputControllerP10Tests: XCTestCase {

    private func makeSystem(
        clock: Date = Date(timeIntervalSince1970: 1_798_502_400), // 2026-12-29 00:00:00 UTC
        timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!,
        layouts: KeyboardLayoutStore = .builtin
    ) -> (InputController, MockInputEngine, TextOutputBuffer) {
        let engine = MockInputEngine()
        let buffer = TextOutputBuffer()
        let controller = InputController(
            engine: engine,
            output: buffer,
            layouts: layouts,
            needsInputModeSwitchKey: true,
            now: { clock },
            timeZone: timeZone
        )
        return (controller, engine, buffer)
    }

    func testPairInNumberLayout() {
        let (controller, _, buffer) = makeSystem()
        controller.handle(.switchLayout(.number))
        controller.handle(.pair("()"))

        XCTAssertEqual(buffer.drain(), [.insert("()"), .moveCursor(-1)])
    }

    func testPairWhileComposingCommitsFirst() {
        let (controller, _, buffer) = makeSystem()
        for ch in ["n", "i", "h", "a", "o"] {
            controller.handle(.character(ch))
        }
        XCTAssertTrue(controller.state.snapshot.isComposing)
        XCTAssertEqual(controller.state.snapshot.candidates.first?.text, "你好")

        controller.handle(.pair("\"\""))

        let effects = buffer.drain()
        XCTAssertEqual(effects.first, .insert("你好"))
        XCTAssertEqual(effects.last, .moveCursor(-1))
        XCTAssertFalse(controller.state.snapshot.isComposing)
    }

    func testCursorGoesToRimeWhileComposing() {
        let (controller, engine, buffer) = makeSystem()
        controller.handle(.character("n"))
        controller.handle(.character("i"))
        XCTAssertTrue(controller.state.snapshot.isComposing)

        controller.handle(.moveCursor(-1))
        controller.handle(.moveCursor(1))

        XCTAssertEqual(engine.processedKeycodes.suffix(2), [RimeKeycode.left, RimeKeycode.right])
        XCTAssertEqual(RimeKeycode.left, 0xff51)
        XCTAssertEqual(RimeKeycode.right, 0xff53)
        XCTAssertEqual(buffer.drain(), [])
    }

    func testCursorMovesDocumentWhenIdle() {
        let (controller, engine, buffer) = makeSystem()
        controller.handle(.moveCursor(-1))

        XCTAssertEqual(buffer.drain(), [.moveCursor(-1)])
        XCTAssertTrue(engine.processedKeycodes.isEmpty)
    }

    func testDateUsesInjectedClock() {
        // 2026-12-29 08:30:45 +08:00
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 29
        components.hour = 8
        components.minute = 30
        components.second = 45
        let tz = TimeZone(secondsFromGMT: 8 * 3600)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        let date = calendar.date(from: components)!

        let (controller, _, buffer) = makeSystem(clock: date, timeZone: tz)
        controller.handle(.insertDate(format: " yyyy-MM-dd "))
        controller.handle(.insertDate(format: "HH:mm:ss"))

        XCTAssertEqual(buffer.drain(), [.insert(" 2026-12-29 "), .insert("08:30:45")])
    }

    func testClearIdleIsSingleBackspace() {
        let (controller, _, buffer) = makeSystem()
        controller.handle(.clear)

        XCTAssertEqual(buffer.drain(), [.deleteBackward])
    }

    func testClearComposingOnlyClearsCode() {
        let (controller, _, buffer) = makeSystem()
        controller.handle(.character("n"))
        controller.handle(.character("i"))
        XCTAssertTrue(controller.state.snapshot.isComposing)

        controller.handle(.clear)

        XCTAssertEqual(buffer.drain(), [])
        XCTAssertFalse(controller.state.snapshot.isComposing)
    }

    /// 中文模式按 Shift 后的字母直接上屏大写，不进入 rime 组字；随后恢复中文输入。
    func testShiftInsertsUppercaseDirectlyInChinese() {
        let (controller, engine, buffer) = makeSystem()
        XCTAssertFalse(controller.state.asciiMode)

        controller.handle(.shift)
        XCTAssertEqual(controller.state.shift, .once)
        XCTAssertTrue(controller.state.rendersUppercase)

        controller.handle(.character("q"))
        XCTAssertEqual(buffer.drain(), [.insert("Q")])
        XCTAssertEqual(engine.processedKeycodes, [])
        XCTAssertFalse(controller.state.snapshot.isComposing)
        XCTAssertEqual(controller.state.shift, .off)
        XCTAssertFalse(controller.state.rendersUppercase)

        controller.handle(.character("n"))
        XCTAssertTrue(controller.state.snapshot.isComposing)
        XCTAssertFalse(controller.state.asciiMode)
    }

    /// 双击 Shift 锁定后可连续输入大写，仍保持中文模式。
    func testShiftLockTypesUppercaseInChinese() {
        let (controller, engine, buffer) = makeSystem()
        controller.handle(.shift)
        controller.handle(.shift)
        XCTAssertEqual(controller.state.shift, .locked)
        for ch in ["d", "n", "a"] { controller.handle(.character(ch)) }
        XCTAssertEqual(buffer.drain(), [.insert("D"), .insert("N"), .insert("A")])
        XCTAssertEqual(engine.processedKeycodes, [])
        XCTAssertEqual(controller.state.shift, .locked)
        XCTAssertFalse(controller.state.asciiMode)
    }

    func testEnglishKeyFromNumber() {
        let (controller, engine, _) = makeSystem()
        controller.handle(.switchLayout(.number))
        XCTAssertEqual(controller.state.layoutKind, .number)
        XCTAssertFalse(controller.state.asciiMode)

        controller.handle(.switchToEnglish)
        XCTAssertEqual(controller.state.layoutKind, .chinese)
        XCTAssertTrue(controller.state.asciiMode)
        XCTAssertTrue(engine.option("ascii_mode"))
    }

    func testToggleAsciiCommitsRawCode() {
        let (controller, engine, buffer) = makeSystem()
        for ch in ["n", "i", "h", "a", "o"] {
            controller.handle(.character(ch))
        }
        XCTAssertTrue(controller.state.snapshot.isComposing)
        XCTAssertEqual(controller.state.snapshot.candidates.first?.text, "你好")

        controller.handle(.toggleAscii)

        XCTAssertEqual(buffer.drain(), [.insert("nihao")])
        XCTAssertFalse(controller.state.snapshot.isComposing)
        XCTAssertTrue(controller.state.asciiMode)
        XCTAssertTrue(engine.option("ascii_mode"))
    }

    func testEscapeClearsCompositionAndDoesNothingWhenIdle() {
        let (controller, _, buffer) = makeSystem()
        controller.handle(.escape)
        XCTAssertEqual(buffer.drain(), [])

        controller.handle(.character("n"))
        XCTAssertTrue(controller.state.snapshot.isComposing)
        controller.handle(.escape)
        XCTAssertFalse(controller.state.snapshot.isComposing)
        XCTAssertEqual(buffer.drain(), [])
    }

    func testTextActionInsertsLiterallyAfterCommittingComposition() {
        let (controller, _, buffer) = makeSystem()
        for ch in ["n", "i", "h", "a", "o"] {
            controller.handle(.character(ch))
        }
        controller.handle(.text("±"))

        XCTAssertEqual(buffer.drain(), [.insert("你好"), .insert("±")])
        XCTAssertFalse(controller.state.snapshot.isComposing)
    }

    func testSwitchToNumberWhileComposingCommitsFirst() {
        let (controller, _, buffer) = makeSystem()
        for ch in ["n", "i", "h", "a", "o"] {
            controller.handle(.character(ch))
        }
        controller.handle(.switchLayout(.number))

        XCTAssertEqual(buffer.drain(), [.insert("你好")])
        XCTAssertEqual(controller.state.layoutKind, .number)
        XCTAssertFalse(controller.state.snapshot.isComposing)
    }

    // MARK: - Task 8 输入框类型

    func testFieldModeRestoresPreviousAscii() {
        let (controller, engine, _) = makeSystem()
        // 初始中文模式（asciiMode == false）
        XCTAssertFalse(controller.state.asciiMode)
        XCTAssertEqual(controller.state.layoutKind, .chinese)

        // 进入邮箱/URL 框 → 自动开 ascii_mode
        controller.applyFieldMode(.ascii)
        XCTAssertTrue(controller.state.asciiMode)
        XCTAssertTrue(engine.option("ascii_mode"))
        XCTAssertEqual(controller.state.layoutKind, .chinese)

        // 切到数字框 → 数字布局
        controller.applyFieldMode(.number)
        XCTAssertEqual(controller.state.layoutKind, .number)

        // 回到普通框 → 恢复进入前的中文模式与主键盘
        controller.applyFieldMode(.normal)
        XCTAssertFalse(controller.state.asciiMode)
        XCTAssertFalse(engine.option("ascii_mode"))
        XCTAssertEqual(controller.state.layoutKind, .chinese)

        // 用户在普通框切到英文，再进数字框、回普通框，应保留之前的英文模式
        controller.toggleMode()
        XCTAssertTrue(controller.state.asciiMode)
        controller.applyFieldMode(.number)
        XCTAssertEqual(controller.state.layoutKind, .number)
        controller.applyFieldMode(.normal)
        XCTAssertTrue(controller.state.asciiMode)
        XCTAssertEqual(controller.state.layoutKind, .chinese)
    }

    func testSameFieldModeDoesNotOverrideUser() {
        let (controller, engine, _) = makeSystem()
        controller.applyFieldMode(.ascii)
        XCTAssertTrue(controller.state.asciiMode)

        // 用户在邮箱框里手动切回中文
        controller.toggleMode()
        XCTAssertFalse(controller.state.asciiMode)
        XCTAssertFalse(engine.option("ascii_mode"))

        // 宿主再次触发同类型的 textDidChange(.ascii)，不得覆盖用户手动选择
        controller.applyFieldMode(.ascii)
        XCTAssertFalse(controller.state.asciiMode)
        XCTAssertFalse(engine.option("ascii_mode"))
    }

    /// 换输入框时，旧框未上屏的编码必须丢弃，不能滞留在缓冲里写进新框。
    func testFieldModeChangeDiscardsStaleComposition() {
        for mode in [InputFieldMode.ascii, .number] {
            let (controller, _, buffer) = makeSystem()
            controller.handle(.character("n"))
            controller.handle(.character("i"))
            XCTAssertTrue(controller.state.snapshot.isComposing)
            _ = buffer.drain()

            controller.applyFieldMode(mode)

            XCTAssertFalse(controller.state.snapshot.isComposing, "\(mode)")
            XCTAssertEqual(buffer.drain(), [], "\(mode)")
        }
    }

    /// 数字页标点：中文状态上屏全角，英文状态上屏对应半角。
    func testNumberPunctuationFollowsAsciiMode() {
        let (controller, _, buffer) = makeSystem()
        controller.handle(.switchLayout(.number))
        for mark in ["，", "。", "？", "！", "："] { controller.handle(.text(mark)) }
        XCTAssertEqual(buffer.drain(), ["，", "。", "？", "！", "："].map { .insert($0) })

        controller.toggleMode()
        XCTAssertTrue(controller.state.asciiMode)
        for mark in ["，", "。", "？", "！", "：", "±"] { controller.handle(.text(mark)) }
        XCTAssertEqual(buffer.drain(), [",", ".", "?", "!", ":", "±"].map { .insert($0) })
    }

    /// 数字/金额输入框里 `，。` 必须是半角，否则小数点打不进去；普通框仍是全角。
    func testNumericFieldUsesHalfWidthPunctuation() {
        let (controller, _, buffer) = makeSystem()
        controller.applyFieldMode(.number)
        XCTAssertFalse(controller.state.asciiMode)
        XCTAssertTrue(controller.usesHalfWidthPunctuation)
        controller.handle(.text("。"))
        controller.handle(.text("，"))
        XCTAssertEqual(buffer.drain(), [.insert("."), .insert(",")])

        controller.applyFieldMode(.normal)
        controller.handle(.switchLayout(.number))
        XCTAssertFalse(controller.usesHalfWidthPunctuation)
        controller.handle(.text("。"))
        XCTAssertEqual(buffer.drain(), [.insert("。")])
    }

    /// 长按 Shift 锁定大写：连续字母都是大写，点一下 Shift 立即取消。
    func testShiftLongPressLocksUppercase() {
        let (controller, engine, buffer) = makeSystem()
        controller.handle(.shiftLock)
        XCTAssertEqual(controller.state.shift, .locked)
        XCTAssertTrue(controller.state.rendersUppercase)
        for ch in ["a", "b", "c"] { controller.handle(.character(ch)) }
        XCTAssertEqual(buffer.drain(), [.insert("A"), .insert("B"), .insert("C")])
        XCTAssertEqual(engine.processedKeycodes, [])
        XCTAssertEqual(controller.state.shift, .locked)

        controller.handle(.shift)
        XCTAssertEqual(controller.state.shift, .off)
        controller.handle(.character("n"))
        XCTAssertTrue(controller.state.snapshot.isComposing)
    }
}
