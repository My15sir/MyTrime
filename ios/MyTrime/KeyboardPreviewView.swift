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

    /// 主 App 已 setup 好的引擎（预编译词库加载完成前为 nil，候选栏显示提示）。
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
    /// UI 测试启动参数：往剪贴板历史注入一条文本并置为 fresh（不触碰系统剪贴板）。
    static let uiTestClipboardSeedArgument = "-MyTrimeUITestClipboardSeed"
    /// UI 测试启动参数：由 App 自己写入系统剪贴板，读取时不会弹粘贴授权。
    private static let uiTestPasteboardSeedArgument = "-MyTrimeUITestPasteboardSeed"
    private static let uiTestResetStateArgument = "-MyTrimeUITestResetState"

    private let textField = UITextField()
    private let hintLabel = UILabel()
    private let panel: KeyboardPanel
    private let clipboardHistory: ClipboardHistory
    private let phraseStore: PhraseStore
    private let clipboardMonitor: ClipboardMonitor
    private let shouldPollSystemPasteboard: Bool
    /// `InputController` 记录的文本操作在这里落盘到上面的文本框。
    private let output = TextOutputBuffer()
    /// 预览文本框的内容（与 `textField.text` 同步，见 ``flushTextOutput``）。
    private var composedText = ""
    /// 预览文本框当前光标位置（按 Character 计，0…composedText.count）。
    private var cursorOffset = 0

    private var engine: RimeInputEngine?
    private var appliedStyle: UIUserInterfaceStyle?

    init(engine: RimeInputEngine?, statusMessage: String?) {
        self.engine = engine
        let layouts = KeyboardLayoutStore.load(bundle: .main)
        let controller = InputController(engine: engine,
                                         output: output,
                                         layouts: layouts,
                                         statusMessage: statusMessage)
        // 方案选择优先写 App Group；不可用时退回主 App 自己的 UserDefaults.standard。
        let defaults = AppGroupContainerResolver.resolve().makeUserDefaults() ?? .standard
        controller.onSchemaSelected = { selected in
            defaults.set(selected, forKey: AppGroup.selectedSchemaIdKey)
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory,
                                                  in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("ApplicationSupport", isDirectory: true)
        let clipboard = ClipboardHistory(fileURL: ClipboardStorage.clipboardURL(appSupport: appSupport))
        let phrases = PhraseStore(fileURL: ClipboardStorage.phrasesURL(appSupport: appSupport))
        let monitor = ClipboardMonitor(history: clipboard)
        self.clipboardHistory = clipboard
        self.phraseStore = phrases
        self.clipboardMonitor = monitor

        let args = ProcessInfo.processInfo.arguments
        self.shouldPollSystemPasteboard = !args.contains(KeyboardPreviewController.uiTestResetStateArgument)
        if let seedIndex = args.firstIndex(of: KeyboardPreviewController.uiTestClipboardSeedArgument),
           seedIndex + 1 < args.count {
            monitor.ingest(args[seedIndex + 1])
        }
        if let seedIndex = args.firstIndex(of: KeyboardPreviewController.uiTestPasteboardSeedArgument),
           seedIndex + 1 < args.count {
            UIPasteboard.general.string = args[seedIndex + 1]
        }

        // 用类名而不是 `Self.`：这里还在 `super.init` 之前，不碰 self。
        self.panel = KeyboardPanel(controller: controller,
                                   theme: KeyboardPreviewController.makeTheme(isDark: false),
                                   symbolHistoryDefaults: UserDefaults.standard,
                                   clipboard: clipboard,
                                   phrases: phrases,
                                   clipboardMonitor: monitor,
                                   settingsStore: KeyboardSettingsStore(
                                       fileURL: ClipboardStorage.settingsURL(appSupport: appSupport)),
                                   hasFullAccess: true)
        super.init(nibName: nil, bundle: nil)
        panel.onAfterAction = { [weak self] in
            self?.flushTextOutput()
        }
        panel.onRequestDismissKeyboard = { [weak self] in
            self?.textField.resignFirstResponder()
            self?.view.endEditing(true)
            self?.panel.isHidden = true
            self?.hintLabel.text = "键盘已收起"
        }
        panel.onEditCommand = { [weak self] command in
            guard let self else { return nil }
            let host = PreviewEditHost(controller: self)
            return EditCommandExecutor.run(command,
                                           host: host,
                                           hasFullAccess: self.panel.hasFullAccess)
        }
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

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if shouldPollSystemPasteboard {
            clipboardMonitor.poll(SystemPasteboard.shared, hasFullAccess: true)
        }
        panel.refreshClipboardSuggestion()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        if appliedStyle != traitCollection.userInterfaceStyle {
            applyTheme()
        }
    }

    /// 引擎状态变化后刷新（预编译词库加载完成 / 失败）。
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
                let safeOffset = min(max(cursorOffset, 0), composedText.count)
                let index = composedText.index(composedText.startIndex, offsetBy: safeOffset)
                composedText.insert(contentsOf: text, at: index)
                cursorOffset = safeOffset + text.count
            case .deleteBackward:
                let safeOffset = min(max(cursorOffset, 0), composedText.count)
                if safeOffset > 0 {
                    let index = composedText.index(composedText.startIndex, offsetBy: safeOffset - 1)
                    composedText.remove(at: index)
                    cursorOffset = safeOffset - 1
                }
            case let .moveCursor(offset):
                cursorOffset = min(max(cursorOffset + offset, 0), composedText.count)
            }
        }
        textField.text = composedText
        syncTextFieldCursor()
        output.hasText = !composedText.isEmpty
    }

    private func syncTextFieldCursor() {
        let safeOffset = min(max(cursorOffset, 0), composedText.count)
        let index = composedText.index(composedText.startIndex, offsetBy: safeOffset)
        let utf16Offset = composedText[..<index].utf16.count
        if let position = textField.position(from: textField.beginningOfDocument, offset: utf16Offset) {
            textField.selectedTextRange = textField.textRange(from: position, to: position)
        }
    }

    fileprivate var currentSelectedText: String? {
        guard let range = textField.selectedTextRange, !range.isEmpty else { return nil }
        return textField.text(in: range)
    }

    fileprivate func insertTextFromEditCommand(_ text: String) {
        let safeOffset = min(max(cursorOffset, 0), composedText.count)
        let index = composedText.index(composedText.startIndex, offsetBy: safeOffset)
        composedText.insert(contentsOf: text, at: index)
        cursorOffset = safeOffset + text.count
        textField.text = composedText
        syncTextFieldCursor()
        output.hasText = !composedText.isEmpty
    }

    fileprivate func deleteBackwardFromEditCommand() {
        let safeOffset = min(max(cursorOffset, 0), composedText.count)
        if safeOffset > 0 {
            let index = composedText.index(composedText.startIndex, offsetBy: safeOffset - 1)
            composedText.remove(at: index)
            cursorOffset = safeOffset - 1
            textField.text = composedText
            syncTextFieldCursor()
        }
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

/// 预览页的 `EditHost` 适配：仅在主线程回调（`panel.onEditCommand`）中调用。
private final class PreviewEditHost: EditHost {

    private unowned let controller: KeyboardPreviewController

    init(controller: KeyboardPreviewController) {
        self.controller = controller
    }

    var selectedText: String? {
        MainActor.assumeIsolated { controller.currentSelectedText }
    }

    var pasteboardString: String? {
        get { UIPasteboard.general.string }
        set { UIPasteboard.general.string = newValue }
    }

    func insertText(_ text: String) {
        MainActor.assumeIsolated { controller.insertTextFromEditCommand(text) }
    }

    func deleteBackward() {
        MainActor.assumeIsolated { controller.deleteBackwardFromEditCommand() }
    }
}
