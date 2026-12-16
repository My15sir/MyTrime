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

    public init(layoutKind: LayoutKind = .chinese,
                shift: ShiftState = .off,
                snapshot: InputSnapshot = .empty,
                statusMessage: String? = nil,
                isEngineAvailable: Bool = false) {
        self.layoutKind = layoutKind
        self.shift = shift
        self.snapshot = snapshot
        self.statusMessage = statusMessage
        self.isEngineAvailable = isEngineAvailable
    }

    /// 渲染时是否按大写显示字母键。
    public var rendersUppercase: Bool {
        layoutKind == .english && shift.isActive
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
    /// 引擎不可用时给用户的提示（与 `ios/docs/DEVELOPMENT_PLAN.md` §3.1 一致）。
    public static let notDeployedMessage = "请打开 MyTrime 完成部署"

    // MARK: - 依赖

    private var engine: InputEngine?
    private let output: TextOutput
    private let now: () -> Date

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

    /// 当前布局（含地球键与否）。
    public var layout: KeyboardLayout {
        KeyboardLayout.layout(state.layoutKind, needsInputModeSwitchKey: needsInputModeSwitchKey)
    }

    /// 上一次按 Shift 的时间（双击判定）。
    private var lastShiftTap: Date?

    // MARK: - 初始化

    public init(engine: InputEngine?,
                output: TextOutput,
                needsInputModeSwitchKey: Bool = true,
                statusMessage: String? = nil,
                now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.output = output
        self.now = now
        self.needsInputModeSwitchKey = needsInputModeSwitchKey
        let available = engine?.isAvailable ?? false
        self.state = InputControllerState(
            layoutKind: .chinese,
            shift: .off,
            snapshot: .empty,
            statusMessage: statusMessage ?? (available ? nil : InputController.notDeployedMessage),
            isEngineAvailable: available
        )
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

    // MARK: - 按键

    /// 处理一个按键动作。
    public func handle(_ action: KeyAction) {
        switch action {
        case let .character(text):
            handleCharacter(text)
        case .space:
            handleSpace()
        case .return:
            handleReturn()
        case .backspace:
            handleBackspace()
        case .shift:
            handleShift()
        case let .switchLayout(kind):
            switchLayout(kind)
        case .nextKeyboard:
            // 地球键由 UIInputViewController.handleInputModeList 处理，
            // 状态机不参与。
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
            guard let engine, engine.isAvailable else {
                // 未部署：降级为直接上屏，键盘仍然可用。
                output.insertText(text)
                notifyUnavailableIfNeeded()
                return
            }
            guard let keycode = RimeKeycode.ascii(text) else {
                output.insertText(text)
                return
            }
            let accepted = engine.processKey(keycode: keycode, mask: RimeKeycode.noMask)
            if !accepted, !state.snapshot.isComposing {
                // rime 不认这个键（例如组字中途的非法字母）：直接上屏，避免吞键。
                output.insertText(text)
            }
            flushCommit()
            reloadSnapshot()

        case .english:
            output.insertText(state.shift.isActive ? text.uppercased() : text.lowercased())
            if state.shift == .once {
                state.shift = .off
            }

        case .number:
            output.insertText(text)
        }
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
        guard state.layoutKind == .english else { return }
        let timestamp = now()
        let isDoubleTap = lastShiftTap.map { timestamp.timeIntervalSince($0) <= InputController.doubleTapInterval } ?? false
        lastShiftTap = timestamp

        if isDoubleTap, state.shift != .off {
            state.shift = .locked
        } else {
            state.shift = state.shift == .off ? .once : .off
        }
    }

    private func switchLayout(_ kind: LayoutKind) {
        guard state.layoutKind != kind else { return }
        state.layoutKind = kind
        state.shift = .off
        lastShiftTap = nil
        reloadSnapshot()
    }

    // MARK: - 内部工具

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
