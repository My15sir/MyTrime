// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// P4 工具栏/符号/方案分支在输入状态机上的行为。
final class InputControllerP4Tests: XCTestCase {

    private func makeController() -> (InputController, MockInputEngine, MockTextOutput) {
        let engine = MockInputEngine()
        let output = MockTextOutput()
        let controller = InputController(engine: engine, output: output, needsInputModeSwitchKey: true)
        return (controller, engine, output)
    }

    func testToggleModeSetsAsciiOptionAndLettersCommitDirectly() {
        let (controller, engine, output) = makeController()
        XCTAssertFalse(controller.state.asciiMode)

        controller.toggleMode()
        XCTAssertTrue(controller.state.asciiMode)
        XCTAssertTrue(engine.option("ascii_mode"))
        XCTAssertEqual(controller.state.snapshot, .empty)

        controller.handle(.character("a"))
        XCTAssertEqual(output.text, "a")
        XCTAssertFalse(controller.state.snapshot.isComposing)
        XCTAssertEqual(engine.processedKeycodes, [0x61])

        controller.toggleMode()
        XCTAssertFalse(controller.state.asciiMode)
        controller.handle(.character("a"))
        XCTAssertEqual(output.text, "a")
        XCTAssertEqual(controller.state.snapshot.preedit, "a")
        XCTAssertTrue(controller.state.snapshot.isComposing)
    }

    func testChinesePunctuationKeycodesAreDelegatedToRime() {
        let (controller, engine, output) = makeController()
        controller.handle(.character("n"))
        controller.handle(.character("i"))
        controller.handle(.character("h"))
        controller.handle(.character("a"))
        controller.handle(.character("o"))
        XCTAssertEqual(controller.state.snapshot.candidates.first?.text, "你好")

        controller.handle(.character(","))
        XCTAssertEqual(output.text, "你好，")
        XCTAssertEqual(engine.processedKeycodes.last, 0x2c)
        XCTAssertFalse(controller.state.snapshot.isComposing)

        controller.handle(.character("."))
        XCTAssertEqual(output.text, "你好，。")
        XCTAssertEqual(engine.processedKeycodes.last, 0x2e)
    }

    func testChinesePunctuationWithoutCompositionCommitsDirectly() {
        let (controller, _, output) = makeController()
        controller.handle(.character(","))
        controller.handle(.character("."))
        XCTAssertEqual(output.text, "，。")
    }

    func testInsertSymbolWhileComposingCommitsFirstCandidateThenSymbol() {
        let (controller, engine, output) = makeController()
        for character in "nihao" {
            controller.handle(.character(String(character)))
        }
        controller.insertSymbol("！")

        XCTAssertEqual(output.text, "你好！")
        XCTAssertEqual(engine.selectedCandidateIndexes, [0])
        XCTAssertFalse(controller.state.snapshot.isComposing)
    }

    /// 分段组字：要连续选首选直到整段上屏，符号必须落在全部文字之后。
    func testInsertSymbolAfterMultiSegmentCompositionCommitsAllSegments() {
        let (controller, engine, output) = makeController()
        engine.segmentLength = 2
        for character in "nihaoma" {
            controller.handle(.character(String(character)))
        }
        controller.insertSymbol("！")

        XCTAssertEqual(output.text, "[ni][ha][om]a！")
        XCTAssertEqual(engine.selectedCandidateIndexes, [0, 0, 0, 0])
        XCTAssertFalse(controller.state.snapshot.isComposing)
    }

    func testInsertSymbolWithoutCompositionInsertsDirectly() {
        let (controller, engine, output) = makeController()
        controller.insertSymbol("🙂")
        XCTAssertEqual(output.text, "🙂")
        XCTAssertTrue(engine.selectedCandidateIndexes.isEmpty)
    }

    func testInsertSymbolCodeClearsCompositionAndSendsInputString() {
        let (controller, engine, output) = makeController()
        for character in "nihao" {
            controller.handle(.character(String(character)))
        }
        controller.insertSymbolCode("/fh")

        XCTAssertEqual(engine.clearCompositionCount, 1)
        XCTAssertEqual(engine.inputStrings, ["/fh"])
        XCTAssertEqual(output.text, "")
    }

    func testInsertSymbolCodeLeavesAsciiModeOffLikeAndroid() {
        let (controller, engine, _) = makeController()
        controller.toggleMode()
        XCTAssertTrue(controller.state.asciiMode)
        engine.setOption("ascii_punct", value: true)

        controller.insertSymbolCode("/fh")

        XCTAssertEqual(engine.inputStrings, ["/fh"])
        XCTAssertFalse(engine.option("ascii_mode"))
        XCTAssertFalse(controller.state.asciiMode)
        XCTAssertTrue(engine.option("ascii_punct"))
    }

    func testInsertSymbolCodeWithoutEngineFallsBackToLiteral() {
        let output = MockTextOutput()
        let controller = InputController(engine: nil, output: output)
        controller.insertSymbolCode("/fh")
        XCTAssertEqual(output.text, "/fh")
    }

    func testToggleSwitchUpdatesOptionAndAsciiState() {
        let (controller, engine, _) = makeController()
        XCTAssertEqual(controller.switches().map(\.name), ["ascii_mode", "full_shape"])
        XCTAssertTrue(controller.toggleSwitch(named: "full_shape"))
        XCTAssertTrue(engine.option("full_shape"))
        XCTAssertFalse(controller.state.asciiMode)
        XCTAssertTrue(controller.toggleSwitch(named: "ascii_mode"))
        XCTAssertTrue(controller.state.asciiMode)
        XCTAssertFalse(controller.toggleSwitch(named: "ascii_mode"))
        XCTAssertFalse(controller.state.asciiMode)
    }

    func testSelectSchemaNotifiesCallbackAndUpdatesCurrentSchema() {
        let (controller, engine, _) = makeController()
        var selected: [String] = []
        controller.onSchemaSelected = { selected.append($0) }
        XCTAssertEqual(controller.schemas().count, 3)
        XCTAssertEqual(controller.currentSchemaId(), "PY_c")

        XCTAssertTrue(controller.selectSchema("double_pinyin_flypy"))
        XCTAssertEqual(selected, ["double_pinyin_flypy"])
        XCTAssertEqual(engine.selectedSchemas, ["double_pinyin_flypy"])
        XCTAssertEqual(controller.currentSchemaId(), "double_pinyin_flypy")
        XCTAssertFalse(controller.selectSchema("no_such_schema"))
        XCTAssertEqual(selected, ["double_pinyin_flypy"])
    }

    func testSchemaSelectionFailureDoesNotNotify() {
        let (controller, engine, _) = makeController()
        engine.isAvailable = false
        var called = false
        controller.onSchemaSelected = { _ in called = true }
        XCTAssertFalse(controller.selectSchema("double_pinyin_flypy"))
        XCTAssertFalse(called)
    }
}
