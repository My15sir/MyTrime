// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Shift 键状态。
public enum ShiftState: String, Hashable, Sendable {
    case off
    /// 单击：只对下一个字母生效。
    case once
    /// 双击：CapsLock，直到再按一次 Shift。
    case locked

    public var isActive: Bool { self != .off }
}

/// 宿主输入框类型抽象（不依赖 UIKit 的 `UIKeyboardType`，可在 Linux 单测）。
public enum InputFieldMode: String, Hashable, Sendable {
    /// 普通文本输入框。
    case normal
    /// 邮箱、URL、ASCII 专用输入框。
    case ascii
    /// 数字 / 电话 / 小数键盘输入框。
    case number
}

/// `InputController` 对外暴露的完整状态（值类型，便于 UI 直接对比刷新）。
public struct InputControllerState: Equatable, Sendable {
    /// 当前布局种类。
    public var layoutKind: LayoutKind
    /// Shift 状态（只有英文布局会改变它）。
    public var shift: ShiftState
    /// 引擎快照（预编辑 + 候选）。
    public var snapshot: InputSnapshot
    /// 给用户看的状态提示（未部署、加载中…），nil 表示正常。
    public var statusMessage: String?
    /// 引擎是否可用。不可用时中文布局降级为直接上屏。
    public var isEngineAvailable: Bool
    /// rime 的 `ascii_mode`（工具栏 `中/En` 显示的状态）。
    public var asciiMode: Bool

    public init(layoutKind: LayoutKind = .chinese,
                shift: ShiftState = .off,
                snapshot: InputSnapshot = .empty,
                statusMessage: String? = nil,
                isEngineAvailable: Bool = false,
                asciiMode: Bool = false) {
        self.layoutKind = layoutKind
        self.shift = shift
        self.snapshot = snapshot
        self.statusMessage = statusMessage
        self.isEngineAvailable = isEngineAvailable
        self.asciiMode = asciiMode
    }

    /// 渲染时是否按大写显示字母键（中英文模式均支持 Shift）。
    public var rendersUppercase: Bool {
        layoutKind == .chinese && shift.isActive
    }
}

/// 键盘输入状态机：把 `KeyAction` 翻译成「引擎调用 + 文本输出」。
///
/// 刻意只依赖 `InputEngine` / `TextOutput` 两个协议，不依赖 UIKit 与
/// RimeBridge，因此可以在 Linux 上用 `MockInputEngine` 覆盖全部分支。
///
/// 本身不绑定线程（Linux 上可以直接在测试里跑）；UI 侧从主线程驱动，
/// 引擎内部自带串行队列。文本输出走 ``TextOutput``，UIKit 侧请配
/// ``TextOutputBuffer`` 由宿主在主线程落盘。
public final class InputController {

    /// 双击 Shift 进入 CapsLock 的时间窗。
    public static let doubleTapInterval: TimeInterval = 0.3
    /// 每次最多取多少候选（与 `RimeEngine.context(maxCandidates:)` 的默认值一致）。
    public static let candidateLimit = 100
    /// 引擎不可用时给用户的提示。
    public static let notDeployedMessage = "键盘词库未就绪"

    /// 数字页标点在英文状态下对应的半角字符（与布局 JSON 的 `ascii_label` 一致）。
    static let halfWidthPunctuation: [String: String] = [
        "，": ",", "。": ".", "？": "?", "！": "!", "：": ":", "、": ";", "；": ";",
    ]

    // MARK: - 依赖

    private var engine: InputEngine?
    private let output: TextOutput
    /// 随包布局；用户设置每次都从它重新叠加。
    public let baseLayouts: KeyboardLayoutStore
    private var layouts: KeyboardLayoutStore
    private let now: () -> Date
    private let timeZone: TimeZone

    /// 系统是否提供多个输入模式（决定字母布局是否插入地球键）。
    public var needsInputModeSwitchKey: Bool {
        didSet {
            guard needsInputModeSwitchKey != oldValue else { return }
            notify()
        }
    }

    // MARK: - 状态

    public private(set) var state: InputControllerState {
        didSet {
            guard state != oldValue else { return }
            onStateChange?(state)
        }
    }

    /// 状态变化回调（不用 Combine：扩展里只需要一个闭包）。
    ///
    /// 注意：这是**非隔离**回调，在驱动 `InputController` 的线程上同步触发。
    /// UIKit 宿主（`KeyboardPanel`）因此不订阅它，而是每次操作后主动读
    /// ``state`` 刷新界面，避免在非 `@MainActor` 上下文里跨隔离调用
    /// （Swift 6 会直接编译失败）。`@MainActor` 宿主订阅时请自行 hop 回主线程。
    public var onStateChange: ((InputControllerState) -> Void)?

    /// 用户点选方案后的回调（宿主用它把 `selectedSchemaId` 写到 App Group）。
    public var onSchemaSelected: ((String) -> Void)?

    /// 当前布局（含地球键与否）。
    public var layout: KeyboardLayout {
        layouts.layout(state.layoutKind,
                       needsInputModeSwitchKey: needsInputModeSwitchKey)
    }

    /// 数字页的 `，。` 是否按半角上屏：英文状态，或宿主本身就是数字/金额输入框。
    public var usesHalfWidthPunctuation: Bool {
        state.layoutKind == .number && (state.asciiMode || currentFieldMode == .number)
    }

    /// 上一次按 Shift 的时间（双击判定）。
    private var lastShiftTap: Date?
    /// 当前宿主输入框模式（仅在变化时应用，避免覆盖用户在同框内的手动切换）。
    private var currentFieldMode: InputFieldMode = .normal
    /// 进入 `.ascii` / `.number` 覆盖前保存的 `ascii_mode`，回到 `.normal` 时恢复。
    private var savedAsciiModeBeforeFieldOverride: Bool?

    // MARK: - 初始化

    public init(engine: InputEngine?,
                output: TextOutput,
                layouts: KeyboardLayoutStore = .builtin,
                needsInputModeSwitchKey: Bool = true,
                statusMessage: String? = nil,
                now: @escaping () -> Date = Date.init,
                timeZone: TimeZone = .current) {
        self.engine = engine
        self.output = output
        self.baseLayouts = layouts
        self.layouts = layouts
        self.now = now
        self.timeZone = timeZone
        self.needsInputModeSwitchKey = needsInputModeSwitchKey
        let available = engine?.isAvailable ?? false
        self.state = InputControllerState(
            layoutKind: .chinese,
            shift: .off,
            snapshot: .empty,
            statusMessage: statusMessage ?? (available ? nil : InputController.notDeployedMessage),
            isEngineAvailable: available,
            asciiMode: engine?.option("ascii_mode") ?? false
        )
    }

    /// 应用键盘内设置；宿主随后刷新界面即可看到新布局。
    public func applySettings(_ settings: KeyboardSettings) {
        layouts = baseLayouts.applying(settings)
    }

    // MARK: - 引擎接入

    /// 引擎异步初始化完成后调用（扩展启动时先给 nil，再换成真实引擎）。
    public func setEngine(_ engine: InputEngine?) {
        self.engine = engine
        state.isEngineAvailable = engine?.isAvailable ?? false
        if state.isEngineAvailable {
            state.statusMessage = nil
        } else if state.statusMessage == nil {
            state.statusMessage = InputController.notDeployedMessage
        }
        if currentFieldMode == .ascii, let engine, engine.isAvailable {
            engine.setOption("ascii_mode", value: true)
        }
        state.asciiMode = engine?.option("ascii_mode") ?? false
        reloadSnapshot()
    }

    /// 按宿主输入框类型切换默认布局 / `ascii_mode`。
    ///
    /// 仅在模式真正变化时生效；回到 `.normal` 时恢复进入前的 `ascii_mode` 与主键盘。
    public func applyFieldMode(_ mode: InputFieldMode) {
        guard mode != currentFieldMode else { return }
        if currentFieldMode == .normal, savedAsciiModeBeforeFieldOverride == nil {
            savedAsciiModeBeforeFieldOverride = state.asciiMode
        }
        currentFieldMode = mode
        discardComposition()

        switch mode {
        case .number:
            state.layoutKind = .number
            state.shift = .off
            lastShiftTap = nil

        case .ascii:
            state.layoutKind = .chinese
            state.shift = .off
            lastShiftTap = nil
            setAsciiMode(true)

        case .normal:
            let restoredAscii = savedAsciiModeBeforeFieldOverride
            savedAsciiModeBeforeFieldOverride = nil
            state.layoutKind = .chinese
            state.shift = .off
            lastShiftTap = nil
            if let restoredAscii {
                setAsciiMode(restoredAscii)
            }
        }
    }

    /// 丢弃未上屏的组字。输入框已经换了，旧框的编码不能写进新框。
    private func discardComposition() {
        guard let engine, engine.isAvailable, state.snapshot.isComposing else { return }
        engine.clearComposition()
        _ = engine.commitText()
        reloadSnapshot()
    }

    private func setAsciiMode(_ enabled: Bool) {
        guard let engine, engine.isAvailable else {
            state.asciiMode = enabled
            return
        }
        if state.snapshot.isComposing {
            commitRawComposition(using: engine)
        }
        engine.setOption("ascii_mode", value: enabled)
        state.asciiMode = engine.option("ascii_mode")
        reloadSnapshot()
    }

    /// 覆盖状态提示（例如扩展启动时的“正在加载词库…”）。
    public func setStatusMessage(_ message: String?) {
        state.statusMessage = message
    }

    /// 重新从引擎取一次快照（切换布局、恢复前台时用）。
    public func reloadSnapshot() {
        state.snapshot = engine?.snapshot(limit: InputController.candidateLimit) ?? .empty
    }

    /// 内存告警时调用：丢掉候选缓存，但**不**重建引擎。
    ///
    /// 键盘扩展内存上限只有 48–77MB（`ios/docs/RESEARCH.md` §7.2），重建引擎
    /// 会重新 setup 并重新读词库；下一次按键会自然地把候选取回来。
    public func releaseCandidates() {
        guard !state.snapshot.candidates.isEmpty else { return }
        state.snapshot = InputSnapshot(preedit: state.snapshot.preedit,
                                       candidates: [],
                                       highlightedIndex: 0,
                                       isComposing: state.snapshot.isComposing)
    }

    // MARK: - 工具栏 / 选项 / 面板输入

    /// 切换 rime `ascii_mode`（工具栏 `中/En` 与空格长按共用同一实现）。
    ///
    /// 组字中先上屏原始编码再切换，避免半截编码留在组字区。
    public func toggleMode() {
        guard let engine, engine.isAvailable else {
            state.asciiMode.toggle()
            state.shift = .off
            lastShiftTap = nil
            return
        }
        if state.snapshot.isComposing {
            commitRawComposition(using: engine)
        }
        let next = !engine.option("ascii_mode")
        engine.setOption("ascii_mode", value: next)
        state.asciiMode = engine.option("ascii_mode")
        state.shift = .off
        lastShiftTap = nil
        reloadSnapshot()
    }

    public func option(_ name: String) -> Bool {
        engine?.option(name) ?? false
    }

    public func switches() -> [SwitchInfo] {
        engine?.switches() ?? []
    }

    public func schemas() -> [SchemaInfo] {
        engine?.schemaList() ?? []
    }

    public func currentSchemaId() -> String? {
        engine?.currentSchemaId()
    }

    /// 切换一个二态开关（`set_option`）。
    @discardableResult
    public func toggleSwitch(named name: String) -> Bool {
        guard let engine, engine.isAvailable else { return option(name) }
        let next = !engine.option(name)
        engine.setOption(name, value: next)
        if name == "ascii_mode" {
            state.asciiMode = engine.option("ascii_mode")
        }
        reloadSnapshot()
        return engine.option(name)
    }

    /// 选择方案（`select_schema`），成功后通知宿主持久化。
    @discardableResult
    public func selectSchema(_ schemaId: String) -> Bool {
        guard let engine, engine.isAvailable, engine.selectSchema(schemaId) else {
            return false
        }
        state.asciiMode = engine.option("ascii_mode")
        reloadSnapshot()
        onSchemaSelected?(schemaId)
        return true
    }

    /// 把一段文字直接上屏（符号面板）。
    ///
    /// 中文组字中先把当前组字上屏（优先首选候选），与 Android 的符号面板
    /// 一致；随后再插入文字。
    public func insertLiteral(_ text: String) {
        guard !text.isEmpty else { return }
        if state.layoutKind == .chinese, state.snapshot.isComposing {
            commitCompositionPreferringFirstCandidate()
        }
        output.insertText(text)
        reloadSnapshot()
    }

    /// 符号面板点击条目的语义名称（等价于 ``insertLiteral(_:)``）。
    public func insertSymbol(_ text: String) {
        insertLiteral(text)
    }

    /// 符号表中形如 `/fh` 的编码：清掉当前组字后整串送入 rime，让 rime 出候选。
    ///
    /// 对齐 Android `LiquidWindow.triggerSymbolInput`：若当前是 ascii_mode /
    /// ascii_punct，临时关闭后输入代码；只恢复 `ascii_punct`，`ascii_mode`
    /// 保持关闭（Android 亦如此），随后由 rime 产出符号候选。
    public func insertSymbolCode(_ code: String) {
        guard !code.isEmpty else { return }
        guard let engine, engine.isAvailable else {
            output.insertText(code)
            return
        }
        let wasAsciiMode = engine.option("ascii_mode")
        let wasAsciiPunct = engine.option("ascii_punct")
        if wasAsciiMode {
            engine.setOption("ascii_mode", value: false)
        }
        if wasAsciiPunct {
            engine.setOption("ascii_punct", value: false)
        }
        if state.snapshot.isComposing {
            engine.clearComposition()
        }
        engine.inputString(code)
        flushCommit()
        if wasAsciiPunct {
            engine.setOption("ascii_punct", value: true)
        }
        state.asciiMode = engine.option("ascii_mode")
        reloadSnapshot()
    }

    /// 提交当前组字的首选候选（没有候选时退回原始编码），不插入额外文字。
    public func commitCompositionPreferringFirstCandidate() {
        guard let engine, engine.isAvailable, state.snapshot.isComposing else { return }
        // 分段组字（如长句只确认了第一段）时要反复选首选，直到整段上屏，
        // 否则随后插入的符号会落在未上屏文字之前。上限防止引擎异常时死循环。
        var rounds = 0
        while rounds < 32, state.snapshot.isComposing,
              !state.snapshot.candidates.isEmpty,
              engine.selectCandidate(index: 0) {
            rounds += 1
            flushCommit()
            reloadSnapshot()
        }
        if state.snapshot.isComposing {
            let raw = InputController.rawCode(from: state.snapshot.preedit)
            if !raw.isEmpty {
                output.insertText(raw)
            }
            engine.clearComposition()
            flushCommit()
        }
        reloadSnapshot()
    }

    // MARK: - 按键

    /// 处理一个按键动作。
    public func handle(_ action: KeyAction) {
        switch action {
        case let .character(text):
            handleCharacter(text)
        case let .text(text):
            let halfWidth = usesHalfWidthPunctuation
                ? Self.halfWidthPunctuation[text] : nil
            insertLiteral(halfWidth ?? text)
        case let .pair(text):
            handlePair(text)
        case .space:
            handleSpace()
        case .return:
            handleReturn()
        case .backspace:
            handleBackspace()
        case .shift:
            handleShift()
        case .shiftLock:
            handleShiftLock()
        case .escape:
            handleEscape()
        case .clear:
            handleClear()
        case let .moveCursor(offset):
            handleMoveCursor(offset)
        case let .insertDate(format):
            handleInsertDate(format: format)
        case .toggleAscii:
            toggleMode()
        case let .switchLayout(kind):
            switchLayout(kind)
        case .switchToEnglish:
            handleSwitchToEnglish()
        case .showPanel, .nextSchema, .dismiss, .edit, .nextKeyboard:
            // 面板、切方案、收起、编辑、地球键由面板或宿主处理，状态机忽略。
            break
        }
    }

    /// 点选候选（下标相对整个候选列表）。
    public func selectCandidate(at index: Int) {
        guard let engine, engine.isAvailable else { return }
        guard index >= 0, index < state.snapshot.candidates.count else { return }
        engine.selectCandidate(index: index)
        flushCommit()
        reloadSnapshot()
    }

    // MARK: - 按键实现

    private func handleCharacter(_ text: String) {
        switch state.layoutKind {
        case .chinese:
            let shiftActive = state.shift.isActive
            let effectiveText = shiftActive ? text.uppercased() : text
            let consumeOneShotShift = { [self] in
                if state.shift == .once {
                    state.shift = .off
                }
            }
            if shiftActive {
                // 中英文模式下 Shift 大写都直接上屏；中文组字中先上屏首选，保证先后顺序。
                if !state.asciiMode, state.snapshot.isComposing {
                    commitCompositionPreferringFirstCandidate()
                }
                output.insertText(effectiveText)
                consumeOneShotShift()
                return
            }
            guard let engine, engine.isAvailable else {
                // 未部署：降级为直接上屏，键盘仍然可用。
                output.insertText(effectiveText)
                consumeOneShotShift()
                notifyUnavailableIfNeeded()
                return
            }
            guard let keycode = RimeKeycode.ascii(effectiveText) else {
                output.insertText(effectiveText)
                consumeOneShotShift()
                return
            }
            let accepted = engine.processKey(keycode: keycode, mask: RimeKeycode.noMask)
            if !accepted, !state.snapshot.isComposing {
                // rime 不认这个键（例如组字中途的非法字母）：直接上屏，避免吞键。
                output.insertText(effectiveText)
            }
            consumeOneShotShift()
            flushCommit()
            reloadSnapshot()

        case .number:
            output.insertText(text)
        }
    }

    private func handlePair(_ text: String) {
        guard !text.isEmpty else { return }
        switch state.layoutKind {
        case .number:
            output.insertText(text)
            output.moveCursor(by: -1)

        case .chinese:
            if state.snapshot.isComposing {
                commitCompositionPreferringFirstCandidate()
            }
            guard let engine, engine.isAvailable else {
                output.insertText(text)
                output.moveCursor(by: -1)
                notifyUnavailableIfNeeded()
                return
            }
            for character in text {
                let piece = String(character)
                if let keycode = RimeKeycode.ascii(piece) {
                    let accepted = engine.processKey(keycode: keycode, mask: RimeKeycode.noMask)
                    flushCommit()
                    reloadSnapshot()
                    if !accepted, !state.snapshot.isComposing {
                        output.insertText(piece)
                    } else if state.snapshot.isComposing {
                        commitCompositionPreferringFirstCandidate()
                    }
                } else {
                    output.insertText(piece)
                }
            }
            output.moveCursor(by: -1)
            reloadSnapshot()
        }
    }

    private func handleEscape() {
        guard let engine, engine.isAvailable, state.snapshot.isComposing else { return }
        engine.clearComposition()
        flushCommit()
        reloadSnapshot()
    }

    private func handleClear() {
        if state.layoutKind == .chinese,
           let engine, engine.isAvailable,
           state.snapshot.isComposing {
            engine.clearComposition()
            flushCommit()
            reloadSnapshot()
        } else {
            output.deleteBackward()
        }
    }

    private func handleMoveCursor(_ offset: Int) {
        guard offset != 0 else { return }
        if state.layoutKind == .chinese,
           let engine, engine.isAvailable,
           state.snapshot.isComposing {
            let keycode = offset < 0 ? RimeKeycode.left : RimeKeycode.right
            for _ in 0..<abs(offset) {
                _ = engine.processKey(keycode: keycode, mask: RimeKeycode.noMask)
            }
            flushCommit()
            reloadSnapshot()
        } else {
            output.moveCursor(by: offset)
        }
    }

    private func handleInsertDate(format: String) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        let formatted = formatter.string(from: now())
        insertLiteral(formatted)
    }

    private func handleSwitchToEnglish() {
        if state.layoutKind != .chinese {
            state.layoutKind = .chinese
        }
        state.shift = .off
        lastShiftTap = nil
        if let engine, engine.isAvailable {
            if !engine.option("ascii_mode") {
                if state.snapshot.isComposing {
                    commitRawComposition(using: engine)
                }
                engine.setOption("ascii_mode", value: true)
            }
            state.asciiMode = engine.option("ascii_mode")
        } else {
            state.asciiMode = true
        }
        reloadSnapshot()
    }

    private func handleSpace() {
        guard state.layoutKind == .chinese else {
            output.insertText(" ")
            return
        }
        guard let engine, engine.isAvailable else {
            output.insertText(" ")
            notifyUnavailableIfNeeded()
            return
        }
        guard state.snapshot.isComposing else {
            output.insertText(" ")
            return
        }
        // 有组字：把空格交给 rime（通常是选首选词）。
        engine.processKey(keycode: RimeKeycode.space, mask: RimeKeycode.noMask)
        flushCommit()
        reloadSnapshot()
    }

    private func handleReturn() {
        guard state.layoutKind == .chinese else {
            output.insertText("\n")
            return
        }
        guard let engine, engine.isAvailable, state.snapshot.isComposing else {
            output.insertText("\n")
            return
        }
        // 有组字：回车交给 rime，由方案的 editor 决定上屏什么——
        // fluid_editor 为 commit_raw_input（用户实际按下的键，双拼下不是
        // preedit 里的全拼），express_editor 为 commit_composition
        // （librime gear/editor.cc）。前端自己从 preedit 反推会在双拼、
        // 部分选词（preedit 混有汉字）时出错。
        let accepted = engine.processKey(keycode: RimeKeycode.return, mask: RimeKeycode.noMask)
        if !accepted {
            // 兜底：rime 不处理回车（理论上不会发生）时，上屏去掉分隔符的
            // preedit 并清空组字，保证不吞键、不残留组字。
            let rawCode = InputController.rawCode(from: state.snapshot.preedit)
            if !rawCode.isEmpty {
                output.insertText(rawCode)
            }
            engine.clearComposition()
        }
        flushCommit()
        reloadSnapshot()
    }

    private func handleBackspace() {
        guard state.layoutKind == .chinese,
              let engine, engine.isAvailable,
              state.snapshot.isComposing
        else {
            output.deleteBackward()
            return
        }
        engine.processKey(keycode: RimeKeycode.backspace, mask: RimeKeycode.noMask)
        flushCommit()
        reloadSnapshot()
    }

    private func handleShift() {
        guard state.layoutKind == .chinese else {
            return
        }
        let timestamp = now()
        let isDoubleTap = lastShiftTap.map { timestamp.timeIntervalSince($0) <= InputController.doubleTapInterval } ?? false
        lastShiftTap = timestamp

        if isDoubleTap, state.shift != .off {
            state.shift = .locked
        } else {
            state.shift = state.shift == .off ? .once : .off
        }
    }

    private func handleShiftLock() {
        guard state.layoutKind == .chinese else { return }
        state.shift = .locked
        // 不计入双击判定：锁定后紧接着点一下就能取消。
        lastShiftTap = .distantPast
    }

    private func switchLayout(_ kind: LayoutKind) {
        guard state.layoutKind != kind else { return }
        if kind == .number, state.layoutKind == .chinese, state.snapshot.isComposing {
            commitCompositionPreferringFirstCandidate()
        }
        state.layoutKind = kind
        state.shift = .off
        lastShiftTap = nil
        reloadSnapshot()
    }

    // MARK: - 内部工具

    /// 上屏当前组字的原始编码（与 `handleReturn` 一致：优先交给 rime Return，兜底用 preedit 还原）。
    private func commitRawComposition(using engine: InputEngine) {
        let accepted = engine.processKey(keycode: RimeKeycode.return, mask: RimeKeycode.noMask)
        if !accepted {
            let rawCode = InputController.rawCode(from: state.snapshot.preedit)
            if !rawCode.isEmpty {
                output.insertText(rawCode)
            }
            engine.clearComposition()
        }
        flushCommit()
    }

    /// 取出并上屏引擎的提交串。必须每次操作后都调用：`get_commit` 是
    /// “取出即清空”的语义，不调用会让下次提交串叠加。
    private func flushCommit() {
        guard let engine, let commit = engine.commitText(), !commit.isEmpty else { return }
        output.insertText(commit)
    }

    private func notifyUnavailableIfNeeded() {
        if state.statusMessage == nil {
            state.statusMessage = InputController.notDeployedMessage
        }
    }

    private func notify() {
        onStateChange?(state)
    }

    // MARK: - 编码还原

    /// 从 `preedit` 还原原始编码：去掉空白与音节分隔符。
    ///
    /// 例：`"ni hao"` → `"nihao"`；`"ni'hao"` → `"nihao"`。
    public static func rawCode(from preedit: String) -> String {
        let separators: Set<Unicode.Scalar> = ["'", "’", "`", "·", "|"]
        var result = String.UnicodeScalarView()
        for scalar in preedit.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            if separators.contains(scalar) { continue }
            result.append(scalar)
        }
        return String(result)
    }
}
