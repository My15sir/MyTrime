// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import KeyboardUI
import MyTrimeCore
import RimeBridge
import SwiftUI
import UIKit

/// “键盘预览”：把键盘扩展里那套 `KeyboardView` / `CandidateBarView` /
/// `InputController` 原样嵌进主 App，输出写进一个 `UITextField`。
///
/// 为什么需要这一页：键盘扩展本身无法被 XCUITest 稳定驱动（要在系统设置里
/// 启用第三方键盘、还要跨进程），而这一页用的是**同一套视图与状态机**，
/// 因此 `MyTrimeUITests` 用它作为确定性的 UI 测试载体
/// （`ios/docs/DEVELOPMENT_PLAN.md` §5 P3 验收）。
@MainActor
struct KeyboardPreviewView: View {

    /// 主 App 已 setup 好的引擎（部署未完成时为 nil，候选栏显示提示）。
    let engine: RimeInputEngine?
    /// 引擎不可用时给用户看的提示。
    let statusMessage: String?

    var body: some View {
        KeyboardPreviewRepresentable(engine: engine, statusMessage: statusMessage)
            .navigationTitle("键盘预览")
            .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - SwiftUI ↔ UIKit

@MainActor
private struct KeyboardPreviewRepresentable: UIViewControllerRepresentable {

    let engine: RimeInputEngine?
    let statusMessage: String?

    func makeUIViewController(context: Context) -> KeyboardPreviewController {
        KeyboardPreviewController(engine: engine, statusMessage: statusMessage)
    }

    func updateUIViewController(_ controller: KeyboardPreviewController, context: Context) {
        controller.update(engine: engine, statusMessage: statusMessage)
    }
}

/// 预览页的 UIKit 容器：上面一个 `UITextField`，下面一套真实键盘。
@MainActor
final class KeyboardPreviewController: UIViewController {

    /// 与扩展一致：候选栏 44pt + 键盘 216pt。
    static let panelHeight: CGFloat = 260

    private let textField = UITextField()
    private let hintLabel = UILabel()
    private let panel: KeyboardPanel
    /// `InputController` 记录的文本操作在这里落盘到上面的文本框。
    private let output = TextOutputBuffer()
    /// 预览文本框的内容（与 `textField.text` 同步，见 ``flushTextOutput``）。
    private var composedText = ""

    private var engine: RimeInputEngine?
    private var appliedStyle: UIUserInterfaceStyle?

    init(engine: RimeInputEngine?, statusMessage: String?) {
        self.engine = engine
        let controller = InputController(engine: engine,
                                         output: output,
                                         statusMessage: statusMessage)
        if let defaults = AppGroupContainerResolver.resolve().makeUserDefaults() {
            controller.onSchemaSelected = { selected in
                defaults.set(selected, forKey: AppGroup.selectedSchemaIdKey)
            }
        }
        // 预览页绝不读取 `UIPasteboard.general`（iOS 16+ 会弹“允许粘贴”阻塞 UI 测试），
        // 改用注入的内存历史；启动参数只用于确定性播种。
        // 用类名而不是 `Self.`：这里还在 `super.init` 之前，不碰 self。
        self.panel = KeyboardPanel(controller: controller,
                                   theme: KeyboardPreviewController.makeTheme(isDark: false),
                                   clipboardHistory: KeyboardPreviewController.makeClipboardHistory(),
                                   clipboardHasFullAccess: true,
                                   symbolHistoryDefaults: UserDefaults.standard)
        super.init(nibName: nil, bundle: nil)
        panel.onAfterAction = { [weak self] in
            self?.flushTextOutput()
        }
        panel.onRequestDismissKeyboard = { [weak self] in
            self?.textField.resignFirstResponder()
            self?.view.endEditing(true)
        }
    }

    private static func makeClipboardHistory() -> ClipboardHistory {
        let history = ClipboardHistory()
        if ProcessInfo.processInfo.arguments.contains("-MyTrimeUITestClipboardSeed") {
            history.replaceAll(with: ["剪贴板测试一", "剪贴板测试二"])
        }
        return history
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("KeyboardPreviewController 只支持代码构建")
    }

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        configureTextField()
        configurePanel()
        applyTheme()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        if appliedStyle != traitCollection.userInterfaceStyle {
            applyTheme()
        }
    }

    /// 部署状态变化后刷新（例如先在预览页里等部署完成）。
    func update(engine: RimeInputEngine?, statusMessage: String?) {
        var needsRefresh = false
        if engine !== self.engine {
            self.engine = engine
            panel.controller.setEngine(engine)
            needsRefresh = true
        }
        if let statusMessage {
            panel.controller.setStatusMessage(statusMessage)
            needsRefresh = true
        }
        if needsRefresh {
            panel.refresh()
        }
    }

    // MARK: - 布局

    private func configureTextField() {
        textField.accessibilityIdentifier = "preview.textField"
        textField.borderStyle = .roundedRect
        textField.font = .systemFont(ofSize: 20)
        textField.placeholder = "点击下方键盘输入"
        textField.autocorrectionType = .no
        textField.autocapitalizationType = .none
        textField.spellCheckingType = .no
        textField.returnKeyType = .default
        // 预览页自己就是键盘，不弹系统键盘：关掉交互，避免两个键盘抢焦点，
        // 也让 UI 测试的点击坐标稳定（`insertText` 仍然会写进这个框）。
        textField.isUserInteractionEnabled = false
        textField.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textField)

        hintLabel.text = "下面这套键盘与扩展共用同一份视图代码"
        hintLabel.font = .preferredFont(forTextStyle: .caption1)
        hintLabel.textColor = .secondaryLabel
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hintLabel)

        NSLayoutConstraint.activate([
            textField.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            textField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            textField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            textField.heightAnchor.constraint(equalToConstant: 44),

            hintLabel.topAnchor.constraint(equalTo: textField.bottomAnchor, constant: 8),
            hintLabel.leadingAnchor.constraint(equalTo: textField.leadingAnchor),
            hintLabel.trailingAnchor.constraint(equalTo: textField.trailingAnchor),
        ])
    }

    /// 把状态机记录的上屏/删除操作按序写进预览文本框。
    ///
    /// 不直接调 `textField.insertText` / `deleteBackward`：那两条是 `UIKeyInput`，
    /// 在文本框**不是**第一响应者时行为不稳定（本页刻意关掉了文本框的交互，
    /// 避免系统键盘抢焦点）。这里自己维护一份字符串，再整体赋给 `text`，
    /// 让 UI 测试的断言完全确定。
    private func flushTextOutput() {
        let effects = output.drain()
        guard !effects.isEmpty else { return }
        for effect in effects {
            switch effect {
            case let .insert(text):
                composedText += text
            case .deleteBackward:
                if !composedText.isEmpty {
                    composedText.removeLast()
                }
            }
        }
        textField.text = composedText
        output.hasText = !composedText.isEmpty
    }

    private func configurePanel() {
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            panel.heightAnchor.constraint(equalToConstant: Self.panelHeight),
        ])
    }

    // MARK: - 配色

    private static func makeTheme(isDark: Bool) -> KeyboardTheme {
        if let store = try? ColorSchemeStore.load(),
           let theme = KeyboardTheme(store: store,
                                     schemeId: ColorSchemeStore.defaultSchemeId,
                                     isDark: isDark) {
            return theme
        }
        return KeyboardTheme(scheme: .systemFallback, isDark: isDark)
    }

    private func applyTheme() {
        appliedStyle = traitCollection.userInterfaceStyle
        panel.theme = Self.makeTheme(isDark: traitCollection.userInterfaceStyle == .dark)
        view.backgroundColor = .systemBackground
    }
}
