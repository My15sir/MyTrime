// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 键盘面板：候选栏 + 键盘 + `InputController` 的装配体。
///
/// 键盘扩展（`KeyboardViewController`）与主 App 的“键盘预览”共用这一个类，
/// 保证两条路径的布局、配色与交互完全一致——UI 测试跑的预览页因此能代表
/// 真实键盘的行为。
@MainActor
public final class KeyboardPanel: UIView {

    public let candidateBar: CandidateBarView
    public let keyboardView: KeyboardView
    public let controller: InputController

    public var theme: KeyboardTheme {
        didSet {
            backgroundColor = theme.keyboardBackground
            candidateBar.theme = theme
            keyboardView.theme = theme
        }
    }

    /// 状态变化回调（面板已经把状态刷到视图上，这里只是转发给宿主）。
    public var onStateChange: (@MainActor (InputControllerState) -> Void)?

    /// 按键回调（在面板处理完之后额外通知宿主，例如地球键要交给系统）。
    public var onKey: (@MainActor (KeyAction) -> Void)?

    /// 每次按键/选候选处理完之后回调。
    ///
    /// 宿主在这里把 ``TextOutputBuffer`` 里记录的上屏/删除操作落盘到真实的
    /// `textDocumentProxy` / `UITextField`（主线程、顺序不变）。
    public var onAfterAction: (@MainActor () -> Void)?

    /// - Parameter metrics: 按键间距等参数；传 nil 用默认值。
    ///   不用默认参数表达式 `KeyboardView.Metrics()`：项目是 Swift 5 语言模式，
    ///   默认参数在 nonisolated 上下文求值，构造 `@MainActor` 类型会踩隔离检查。
    public init(controller: InputController,
                theme: KeyboardTheme,
                metrics: KeyboardView.Metrics? = nil) {
        self.controller = controller
        self.theme = theme
        self.candidateBar = CandidateBarView(theme: theme)
        self.keyboardView = KeyboardView(layout: controller.layout, theme: theme)
        super.init(frame: .zero)

        backgroundColor = theme.keyboardBackground
        addSubview(candidateBar)
        addSubview(keyboardView)
        if let metrics {
            keyboardView.metrics = metrics
        }

        // 不用 `controller.onStateChange` 订阅：那是非隔离回调，在这里赋一个
        // 会碰 UIKit 的闭包会踩全局 actor 隔离检查。面板本身就是唯一的驱动方，
        // 每次操作后同步 pull 一次 `controller.state` 即可，顺序也更好推理。
        candidateBar.onSelectCandidate = { [weak self] index in
            guard let self else { return }
            self.controller.selectCandidate(at: index)
            self.apply(self.controller.state)
            self.onAfterAction?()
        }
        keyboardView.onKey = { [weak self] action in
            guard let self else { return }
            self.controller.handle(action)
            self.apply(self.controller.state)
            self.onKey?(action)
            self.onAfterAction?()
        }
        apply(controller.state)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("KeyboardPanel 只支持代码构建")
    }

    // MARK: - 对外操作

    /// 地球键视图：宿主需要给它挂 `handleInputModeList(from:with:)`。
    public var globeKeyView: KeyView? {
        keyboardView.keyView(id: "key.globe")
    }

    /// 是否需要地球键（`needsInputModeSwitchKey` 由宿主的 trait 决定）。
    public var needsInputModeSwitchKey: Bool {
        get { controller.needsInputModeSwitchKey }
        set {
            controller.needsInputModeSwitchKey = newValue
            apply(controller.state)
        }
    }

    /// 回车键文字跟随宿主的 `returnKeyType`。
    public func updateReturnKeyType(_ returnKeyType: UIReturnKeyType) {
        keyboardView.setReturnKeyTitle(KeyboardReturnKeyTitle.title(for: returnKeyType))
    }

    /// 用当前控制器状态强制刷新一次（例如宿主换了引擎）。
    public func refresh() {
        apply(controller.state)
    }

    // MARK: - 布局

    public override func layoutSubviews() {
        super.layoutSubviews()
        let barHeight = min(CandidateBarView.preferredHeight, bounds.height)
        candidateBar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: barHeight)
        keyboardView.frame = CGRect(x: 0,
                                    y: barHeight,
                                    width: bounds.width,
                                    height: max(0, bounds.height - barHeight))
    }

    // MARK: - 内部

    private func apply(_ state: InputControllerState) {
        keyboardView.update(layout: controller.layout, shiftActive: state.rendersUppercase)
        candidateBar.update(snapshot: state.snapshot, statusMessage: state.statusMessage)
        onStateChange?(state)
    }
}
