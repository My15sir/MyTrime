// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// 内存版 `TextOutput`：记录上屏/删除，便于断言。
final class MockTextOutput: TextOutput {
    private(set) var text = ""
    private(set) var deleteCount = 0
    private(set) var inserted: [String] = []
    private(set) var cursorMoves: [Int] = []

    func insertText(_ text: String) {
        inserted.append(text)
        self.text += text
    }

    func deleteBackward() {
        deleteCount += 1
        if !text.isEmpty {
            text.removeLast()
        }
    }

    func moveCursor(by offset: Int) {
        guard offset != 0 else { return }
        cursorMoves.append(offset)
    }

    var hasText: Bool { !text.isEmpty }
}

/// 假的 rime 会话：模拟小鹤双拼对 `nihao` 的行为，用于覆盖状态机全部分支。
final class MockInputEngine: InputEngine {

    var isAvailable = true
    /// 当前组字串（只含字母）。
    private(set) var composition = ""
    private(set) var candidates: [InputCandidate] = []
    /// 送进引擎的键码序列（断言空格/退格确实交给了 rime）。
    private(set) var processedKeycodes: [Int32] = []
    private(set) var selectedCandidateIndexes: [Int] = []
    private(set) var options: [String: Bool] = [:]
    private(set) var selectedSchemas: [String] = []
    private(set) var clearCompositionCount = 0
    private(set) var inputStrings: [String] = []
    var availableSchemas: [SchemaInfo] = [
        SchemaInfo(schemaId: "double_pinyin_flypy", name: "小鹤双拼"),
        SchemaInfo(schemaId: "tigress", name: "虎码官方词库"),
        SchemaInfo(schemaId: "luna_pinyin", name: "朙月拼音"),
    ]
    var availableSwitchNames: [String] = ["ascii_mode", "full_shape"]
    private var currentSchema = "double_pinyin_flypy"
    /// 下一次 `commitText()` 要吐出的内容（`get_commit` 是“取出即清空”）。
    private var pendingCommit: String?
    /// 覆盖 `snapshot` 里的 preedit（模拟 rime 的 preedit_format 加空格）。
    var preeditOverride: String?
    /// false 时模拟“rime 不处理回车”，用于覆盖兜底分支。
    var handlesReturn = true
    /// 非 nil 时模拟“分段确认”：每次选候选只确认前 N 个字母，其余继续组字
    /// （对应 rime 长句只确认第一段的情形）。
    var segmentLength: Int?

    func processKey(keycode: Int32, mask: Int32) -> Bool {
        processedKeycodes.append(keycode)
        if options["ascii_mode"] == true, keycode >= 0x20, keycode < 0x7f {
            // 模拟 rime ascii_composer：ASCII 可打印字符直接提交。
            pendingCommit = (pendingCommit ?? "") + String(UnicodeScalar(UInt8(keycode)))
            return true
        }
        switch keycode {
        case 0x2c, 0x2e:
            // 模拟 punctuator：无组字直接上屏标点；组字中先上屏首选再上屏标点。
            let punctuation = keycode == 0x2c ? "，" : "。"
            if composition.isEmpty {
                pendingCommit = (pendingCommit ?? "") + punctuation
            } else {
                let first = candidates.first?.text ?? composition
                pendingCommit = (pendingCommit ?? "") + first + punctuation
                composition = ""
                candidates = []
            }
            return true
        case 0x61...0x7a:
            composition.append(Character(UnicodeScalar(UInt8(keycode))))
            refreshCandidates()
            return true
        case RimeKeycode.space:
            guard !composition.isEmpty else { return false }
            commitCandidate(at: 0)
            return true
        case RimeKeycode.return:
            // 模拟 fluid_editor 的 commit_raw_input：上屏原始按键。
            guard handlesReturn, !composition.isEmpty else { return false }
            pendingCommit = (pendingCommit ?? "") + composition
            composition = ""
            refreshCandidates()
            return true
        case RimeKeycode.backspace:
            guard !composition.isEmpty else { return false }
            composition.removeLast()
            refreshCandidates()
            return true
        default:
            return false
        }
    }

    func selectCandidate(index: Int) -> Bool {
        guard candidates.indices.contains(index) else { return false }
        selectedCandidateIndexes.append(index)
        commitCandidate(at: index)
        return true
    }

    func commitText() -> String? {
        defer { pendingCommit = nil }
        return pendingCommit
    }

    func clearComposition() {
        clearCompositionCount += 1
        composition = ""
        candidates = []
    }

    func snapshot(limit: Int) -> InputSnapshot {
        InputSnapshot(preedit: preeditOverride ?? composition,
                      candidates: Array(candidates.prefix(limit)),
                      highlightedIndex: 0,
                      isComposing: !composition.isEmpty)
    }

    func setOption(_ name: String, value: Bool) {
        options[name] = value
    }

    func option(_ name: String) -> Bool {
        options[name] ?? false
    }

    func switches() -> [SwitchInfo] {
        availableSwitchNames.map { name in
            let states: [String]
            switch name {
            case "ascii_mode": states = ["中文", "西文"]
            case "full_shape": states = ["半角", "全角"]
            default: states = ["关", "开"]
            }
            return SwitchInfo(name: name, states: states, isOn: option(name))
        }
    }

    func schemaList() -> [SchemaInfo] {
        availableSchemas
    }

    func currentSchemaId() -> String? {
        currentSchema
    }

    @discardableResult
    func inputString(_ text: String) -> Bool {
        inputStrings.append(text)
        for byte in text.utf8 {
            _ = processKey(keycode: Int32(byte), mask: RimeKeycode.noMask)
        }
        return true
    }

    func selectSchema(_ schemaId: String) -> Bool {
        guard availableSchemas.contains(where: { $0.schemaId == schemaId }) else { return false }
        selectedSchemas.append(schemaId)
        currentSchema = schemaId
        return true
    }

    // MARK: - 内部

    private func commitCandidate(at index: Int) {
        guard candidates.indices.contains(index) else { return }
        if let segmentLength, composition.count > segmentLength {
            let head = String(composition.prefix(segmentLength))
            pendingCommit = (pendingCommit ?? "") + "[\(head)]"
            composition = String(composition.dropFirst(segmentLength))
            refreshCandidates()
            return
        }
        pendingCommit = (pendingCommit ?? "") + candidates[index].text
        composition = ""
        candidates = []
    }

    private func refreshCandidates() {
        switch composition {
        case "": candidates = []
        case "nihao": candidates = [InputCandidate(text: "你好", comment: "ni hao"),
                                    InputCandidate(text: "拟好", comment: "ni hao")]
        default: candidates = [InputCandidate(text: composition)]
        }
    }
}

/// `InputController` 状态机测试。
///
/// 覆盖：拼音上屏（空格/点候选）、退格两条分支、回车原码、Shift/CapsLock、
/// 布局切换、引擎不可用降级。
final class InputControllerTests: XCTestCase {

    // 全部用 lazy：`setUp()` 里初始化也行，但 lazy 让每个用例只看自己用到的
    // 依赖，也避免忘了调 super。每个用例都是新的 XCTestCase 实例，
    // 因此各用例之间不会互相污染。
    private lazy var output = MockTextOutput()
    private lazy var engine = MockInputEngine()
    private lazy var clock = Date(timeIntervalSince1970: 1_000)
    private lazy var controller = InputController(engine: engine,
                                                  output: output,
                                                  needsInputModeSwitchKey: true,
                                                  now: { [unowned self] in self.clock })

    // MARK: - 工具

    private func type(_ text: String) {
        for character in text {
            controller.handle(.character(String(character)))
        }
    }

    private func switchToEnglish() {
        if !controller.state.asciiMode {
            controller.toggleMode()
        }
    }

    private func pressShift(after seconds: TimeInterval = 0) {
        clock = clock.addingTimeInterval(seconds)
        controller.handle(.shift)
    }

    // MARK: - 拼音路径

    func testNihaoThenSpaceCommitsFirstCandidate() {
        type("nihao")

        XCTAssertEqual(controller.state.snapshot.preedit, "nihao")
        XCTAssertTrue(controller.state.snapshot.isComposing)
        XCTAssertEqual(controller.state.snapshot.candidates.map(\.text), ["你好", "拟好"])
        XCTAssertEqual(engine.processedKeycodes, Array("nihao".utf8).map(Int32.init))

        controller.handle(.space)

        XCTAssertEqual(output.text, "你好")
        XCTAssertEqual(output.deleteCount, 0)
        XCTAssertEqual(engine.processedKeycodes.last, RimeKeycode.space,
                       "有组字时空格必须交给 rime")
        XCTAssertFalse(controller.state.snapshot.isComposing)
        XCTAssertTrue(controller.state.snapshot.candidates.isEmpty)
        XCTAssertNil(controller.state.statusMessage)
    }

    func testSpaceWithoutCompositionInsertsSpace() {
        controller.handle(.space)

        XCTAssertEqual(output.text, " ")
        XCTAssertTrue(engine.processedKeycodes.isEmpty, "无组字时不应打扰 rime")
    }

    func testSelectingCandidateCommitsItsText() {
        type("nihao")
        controller.selectCandidate(at: 1)

        XCTAssertEqual(engine.selectedCandidateIndexes, [1])
        XCTAssertEqual(output.text, "拟好")
        XCTAssertFalse(controller.state.snapshot.isComposing)
    }

    func testSelectingOutOfRangeCandidateIsIgnored() {
        type("nihao")
        controller.selectCandidate(at: 9)

        XCTAssertEqual(output.text, "")
        XCTAssertEqual(engine.selectedCandidateIndexes, [])
    }

    func testReturnWhileComposingIsDelegatedToEngine() {
        type("nihao")
        // preedit 被方案改写（双拼显示全拼等）也不影响：上屏内容由引擎决定。
        engine.preeditOverride = "ni hao"
        controller.reloadSnapshot()

        controller.handle(.return)

        XCTAssertEqual(engine.processedKeycodes.last, RimeKeycode.return)
        XCTAssertEqual(output.text, "nihao", "应上屏引擎提交的原始按键")
        XCTAssertEqual(engine.clearCompositionCount, 0)
        XCTAssertFalse(output.text.contains("\n"))
        XCTAssertFalse(controller.state.snapshot.isComposing)
    }

    func testReturnFallsBackToPreeditWhenEngineIgnoresIt() {
        engine.handlesReturn = false
        type("nihao")
        engine.preeditOverride = "ni hao"
        controller.reloadSnapshot()

        controller.handle(.return)

        XCTAssertEqual(output.text, "nihao", "兜底：上屏去掉分隔符的 preedit")
        XCTAssertEqual(engine.clearCompositionCount, 1)
        XCTAssertFalse(output.text.contains("\n"))
        XCTAssertFalse(controller.state.snapshot.isComposing)
    }

    func testReturnWithoutCompositionInsertsNewline() {
        controller.handle(.return)
        XCTAssertEqual(output.text, "\n")
        XCTAssertEqual(engine.clearCompositionCount, 0)
    }

    func testBackspaceWhileComposingGoesToEngine() {
        type("ni")
        controller.handle(.backspace)

        XCTAssertEqual(engine.processedKeycodes.last, RimeKeycode.backspace)
        XCTAssertEqual(controller.state.snapshot.preedit, "n")
        XCTAssertEqual(output.deleteCount, 0, "有组字时不能直接删宿主文本")
        XCTAssertEqual(output.text, "")
    }

    func testBackspaceWithoutCompositionDeletesHostText() {
        type("ni")
        controller.handle(.space)   // 上屏“ni”的候选（Mock 的候选就是组字串）
        XCTAssertEqual(output.text, "ni")

        controller.handle(.backspace)
        XCTAssertEqual(output.deleteCount, 1)
        XCTAssertEqual(output.text, "n")
    }

    // MARK: - 英文布局

    func testEnglishShiftUppercasesNextLetterOnly() {
        switchToEnglish()
        pressShift()

        XCTAssertEqual(controller.state.shift, .once)
        XCTAssertTrue(controller.state.rendersUppercase)

        type("hi")

        XCTAssertEqual(output.text, "Hi")
        XCTAssertEqual(controller.state.shift, .off, "单击 Shift 只对一个字母生效")
        XCTAssertFalse(controller.state.rendersUppercase)
    }

    func testEnglishDoubleTapShiftLocksCaps() {
        switchToEnglish()
        pressShift()
        pressShift(after: 0.1)

        XCTAssertEqual(controller.state.shift, .locked)
        type("ab")
        XCTAssertEqual(output.text, "AB")
        XCTAssertEqual(controller.state.shift, .locked, "CapsLock 保持到再次按 Shift")

        pressShift(after: 5)
        XCTAssertEqual(controller.state.shift, .off)
    }

    func testEnglishShiftDoubleTapWindow() {
        switchToEnglish()
        pressShift()
        // 超过 0.3s 的第二次点击只算“关掉一次性 Shift”。
        pressShift(after: 0.5)
        XCTAssertEqual(controller.state.shift, .off)
    }

    func testEnglishSpaceAndReturn() {
        switchToEnglish()
        type("ok")
        controller.handle(.space)
        controller.handle(.return)

        XCTAssertEqual(output.text, "ok \n")
    }

    // MARK: - 布局切换

    func testNumberLayoutInsertsDirectly() {
        controller.handle(.switchLayout(.number))
        XCTAssertEqual(controller.state.layoutKind, .number)
        XCTAssertEqual(controller.layout.rows.count, 4)

        type("12")
        XCTAssertEqual(output.text, "12")
        XCTAssertTrue(engine.processedKeycodes.isEmpty, "数字布局不经过 rime")
    }

    func testSwitchingLayoutResetsShift() {
        switchToEnglish()
        pressShift()
        XCTAssertEqual(controller.state.shift, .once)

        controller.handle(.switchLayout(.number))
        XCTAssertEqual(controller.state.shift, .off)

        controller.handle(.switchLayout(.chinese))
        XCTAssertEqual(controller.state.layoutKind, .chinese)
    }

    // MARK: - 引擎不可用

    func testUnavailableEngineFallsBackToDirectInsert() {
        let degraded = InputController(engine: nil, output: output)
        XCTAssertEqual(degraded.state.statusMessage, InputController.notDeployedMessage)
        XCTAssertFalse(degraded.state.isEngineAvailable)

        for character in "nihao" {
            degraded.handle(.character(String(character)))
        }
        degraded.handle(.space)

        XCTAssertEqual(output.text, "nihao ", "未部署时字母与空格都直接上屏")
        XCTAssertEqual(output.deleteCount, 0)
        XCTAssertEqual(degraded.state.statusMessage, InputController.notDeployedMessage)
    }

    func testEngineBecomingAvailableClearsStatusMessage() {
        let controller = InputController(engine: nil, output: output)
        XCTAssertNotNil(controller.state.statusMessage)

        controller.setEngine(engine)
        XCTAssertNil(controller.state.statusMessage)
        XCTAssertTrue(controller.state.isEngineAvailable)

        controller.handle(.character("n"))
        XCTAssertEqual(engine.processedKeycodes, Array("n".utf8).map(Int32.init))
        XCTAssertEqual(output.text, "")
    }

    func testEngineMarkedUnavailableIsTreatedAsMissing() {
        engine.isAvailable = false
        let controller = InputController(engine: engine, output: output)
        XCTAssertFalse(controller.state.isEngineAvailable)
        XCTAssertEqual(controller.state.statusMessage, InputController.notDeployedMessage)

        controller.handle(.character("n"))
        XCTAssertEqual(output.text, "n")
        XCTAssertTrue(engine.processedKeycodes.isEmpty)
    }

    // MARK: - 状态回调与工具函数

    func testStateChangeCallbackFiresOnChanges() {
        var states: [InputControllerState] = []
        controller.onStateChange = { states.append($0) }

        controller.handle(.character("n"))
        XCTAssertEqual(states.count, 1)
        XCTAssertEqual(states.last?.snapshot.preedit, "n")

        // 无变化的操作不应重复通知。
        controller.onStateChange = { states.append($0) }
        controller.handle(.nextKeyboard)
        XCTAssertEqual(states.count, 1)
    }

    func testRawCodeStripsSpacesAndSeparators() {
        XCTAssertEqual(InputController.rawCode(from: "ni hao"), "nihao")
        XCTAssertEqual(InputController.rawCode(from: "ni'hao"), "nihao")
        XCTAssertEqual(InputController.rawCode(from: " n i "), "ni")
        XCTAssertEqual(InputController.rawCode(from: ""), "")
    }

    func testLayoutReflectsGlobeKeyFlag() {
        XCTAssertTrue(controller.layout.hasGlobeKey)
        controller.needsInputModeSwitchKey = false
        XCTAssertFalse(controller.layout.hasGlobeKey)
    }
}
