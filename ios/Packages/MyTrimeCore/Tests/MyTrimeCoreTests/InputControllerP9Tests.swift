// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// P9 输入状态机测试：虎码反查上滑、ascii_mode 下 Shift 与布局联动等。
final class InputControllerP9Tests: XCTestCase {

    private func makeController() -> (InputController, MockInputEngine, MockTextOutput) {
        let engine = MockInputEngine()
        let output = MockTextOutput()
        let controller = InputController(engine: engine, output: output, needsInputModeSwitchKey: true)
        return (controller, engine, output)
    }

    func testBacktickGoesToRimeInChineseMode() {
        let (controller, engine, _) = makeController()
        controller.handle(.character("`"))
        XCTAssertEqual(engine.processedKeycodes, [0x60])
    }

    func testBacktickCommitsLiterallyInAsciiMode() {
        let (controller, _, output) = makeController()
        controller.toggleMode()
        XCTAssertTrue(controller.state.asciiMode)
        controller.handle(.character("`"))
        XCTAssertEqual(output.text, "`")
    }

    func testAsciiModeShiftUppercasesWithoutRime() {
        let (controller, engine, output) = makeController()
        controller.toggleMode()
        controller.handle(.shift)
        XCTAssertEqual(controller.state.shift, .once)
        XCTAssertTrue(controller.state.rendersUppercase)

        controller.handle(.character("h"))
        XCTAssertEqual(output.text, "H")
        XCTAssertFalse(engine.processedKeycodes.contains(0x68))
        XCTAssertEqual(controller.state.shift, .off)
    }

    func testControllerLayoutFollowsAsciiMode() {
        let (controller, _, _) = makeController()
        XCTAssertNil(controller.layout.key(id: "key.shift"))

        controller.toggleMode()
        XCTAssertNotNil(controller.layout.key(id: "key.shift"))
        XCTAssertEqual(controller.layout.kind, .chinese)
    }

    func testSymbolsLayoutInsertsDirectly() {
        let (controller, engine, output) = makeController()
        controller.handle(.switchLayout(.symbols))
        XCTAssertEqual(controller.state.layoutKind, .symbols)
        controller.handle(.character("+"))
        XCTAssertEqual(output.text, "+")
        XCTAssertTrue(engine.processedKeycodes.isEmpty)
    }

    func testInsertLiteralWhileComposingCommitsFirst() {
        let (controller, _, output) = makeController()
        for ch in ["n", "i"] {
            controller.handle(.character(ch))
        }
        XCTAssertTrue(controller.state.snapshot.isComposing)
        let firstCandidate = controller.state.snapshot.candidates.first?.text ?? ""
        XCTAssertFalse(firstCandidate.isEmpty)

        controller.insertLiteral("abc")
        XCTAssertEqual(output.text, firstCandidate + "abc")
        XCTAssertFalse(controller.state.snapshot.isComposing)

        // 再验证候选与编码不同（nihao → 首选“你好”）时同样先提交首选再插入条目。
        for ch in ["n", "i", "h", "a", "o"] {
            controller.handle(.character(ch))
        }
        XCTAssertEqual(controller.state.snapshot.candidates.first?.text, "你好")
        controller.insertLiteral("剪贴板内容")
        XCTAssertEqual(output.text, firstCandidate + "abc" + "你好" + "剪贴板内容")
        XCTAssertFalse(controller.state.snapshot.isComposing)
    }
}
