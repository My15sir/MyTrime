// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import KeyboardUI
import MyTrimeCore
import RimeBridge
import UIKit

/// P3 / P8 键盘扩展：librime 会话 + 布局 + 候选栏 + 配色。
///
/// 边界（`ios/docs/DEVELOPMENT_PLAN.md` §3.1、`ios/docs/RESEARCH.md` §7）：
/// - 扩展进程内存上限 48–77MB，**只**做 `setup()` + 建一个会话，
///   绝不调用 maintenance / deploy（词库在构建期预编译好，随 IPA 放在
///   主 App 的 `RimeShared/build/`）；
/// - `RimeShared/build/default.yaml` 缺失时返回 `.missingPrebuiltData`，
///   候选栏提示“键盘词库缺失，请重新安装 MyTrime”，键盘仍可输入英文/符号；
/// - App Group 可用时 `user_data_dir` 用其 `Rime/`，不可用时退回扩展自己的
///   `Application Support/Rime`（不再要求 App Group）。
///
/// 引擎初始化放在后台串行队列，界面先装好、英文立即可用，等引擎就绪后再切到
/// 中文布局，因此不会出现“键盘空白几百毫秒”。
@MainActor
final class KeyboardViewController: UIInputViewController {

    /// 竖屏默认总高（pt）：候选栏 44pt + 键盘 216pt。
    static let keyboardHeight: CGFloat = 260

    private var panel: KeyboardPanel?
    private var heightConstraint: NSLayoutConstraint?
    private var engine: RimeInputEngine?
    private var clipboardHistory: ClipboardHistory?
    private var phraseStore: PhraseStore?
    private var clipboardMonitor: ClipboardMonitor?
    /// 键盘显示期间定时比对 `changeCount`：在宿主里复制文字不会触发 `textDidChange`。
    private var clipboardTimer: Timer?
    private static let clipboardPollInterval: TimeInterval = 1
    /// `InputController` 记录的文本操作在这里落盘到 `textDocumentProxy`。
    private let textOutput = TextOutputBuffer()
    private var didStartBootstrap = false
    private weak var globeTargetView: KeyView?
    private var appliedStyle: UIUserInterfaceStyle?
    /// 实际探测到的 App Group（侧载重签名可能改变标识符）。
    private var resolvedAppGroup: ResolvedAppGroup?

    /// 引导只在后台串行队列跑一次；librime 的 setup 进程内只生效一次。
    private let bootstrapQueue = DispatchQueue(label: "com.my15sir.mytrime.keyboard.bootstrap",
                                               qos: .userInitiated)

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        installPanel()
        addHeightConstraint()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reassertHeight()
        panel?.reloadSettings()
        panel?.needsInputModeSwitchKey = needsInputModeSwitchKey
        panel?.hasFullAccess = hasFullAccess
        attachGlobeAction()
        updateReturnKeyType()
        updateFieldMode()
        pollClipboard()
        startClipboardTimer()
        startEngineBootstrapIfNeeded()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        clipboardTimer?.invalidate()
        clipboardTimer = nil
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateHeightConstraint()
        // `traitCollectionDidChange` 在 iOS 17 起被弃用，这里用布局时机比对外观，
        // 避免为了一个配色切换引入 `registerForTraitChanges` 的版本分支。
        if appliedStyle != traitCollection.userInterfaceStyle {
            applyTheme()
        }
    }

    override func viewWillTransition(to size: CGSize,
                                     with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { [weak self] _ in
            self?.updateHeightConstraint()
        }, completion: { [weak self] _ in
            self?.updateHeightConstraint()
        })
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        updateReturnKeyType()
        updateFieldMode()
        pollClipboard()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // 只丢候选缓存：重建引擎会重新 setup 并重新读词库，扩展里既慢又吃内存。
        // refresh 是必须的——候选快照在 CandidateBarView 里也有一份，不刷视图
        // 等于没释放。
        panel?.controller.releaseCandidates()
        panel?.refresh()
    }

    // MARK: - 装配

    private func installPanel() {
        let theme = makeTheme()
        let layouts = KeyboardLayoutStore.load(bundle: .main)
        let controller = InputController(engine: nil, output: textOutput, layouts: layouts)
        let resolvedGroup = AppGroupContainerResolver.resolve()
        resolvedAppGroup = resolvedGroup
        // 符号使用历史与方案选择优先写 App Group；不可用时退到扩展本地。
        let defaults = resolvedGroup.makeUserDefaults() ?? UserDefaults.standard
        let symbolDefaults = defaults
        controller.onSchemaSelected = { selected in
            defaults.set(selected, forKey: AppGroup.selectedSchemaIdKey)
        }
        let appSupport = Self.applicationSupportDirectory()
        let clipboard = ClipboardHistory(fileURL: ClipboardStorage.clipboardURL(appSupport: appSupport))
        let phrases = PhraseStore(fileURL: ClipboardStorage.phrasesURL(appSupport: appSupport))
        let monitor = ClipboardMonitor(history: clipboard, defaults: defaults)
        self.clipboardHistory = clipboard
        self.phraseStore = phrases
        self.clipboardMonitor = monitor

        let panel = KeyboardPanel(controller: controller,
                                  theme: theme,
                                  symbolHistoryDefaults: symbolDefaults,
                                  clipboard: clipboard,
                                  phrases: phrases,
                                  clipboardMonitor: monitor,
                                  settingsStore: KeyboardSettingsStore(
                                      fileURL: ClipboardStorage.settingsURL(appSupport: appSupport)),
                                  hasFullAccess: hasFullAccess)
        panel.onStateChange = { [weak self] _ in
            self?.attachGlobeAction()
        }
        panel.onAfterAction = { [weak self] in
            self?.flushTextOutput()
        }
        panel.onWillShowClipboard = { [weak self] in
            self?.pollClipboard(retryFailed: true)
        }
        panel.onRequestDismissKeyboard = { [weak self] in
            self?.dismissKeyboard()
        }
        panel.onEditCommand = { [weak self] command in
            guard let self else { return nil }
            let host = TextDocumentEditHost(proxy: self.textDocumentProxy)
            let message = EditCommandExecutor.run(command,
                                                  host: host,
                                                  hasFullAccess: self.hasFullAccess)
            self.textOutput.hasText = self.textDocumentProxy.hasText
            return message
        }
        view.addSubview(panel)
        // 必须用约束固定，不能只设 frame：根视图里没有带约束的子视图时，系统会忽略
        // 高度约束，键盘高度由宿主决定（iOS 26.5 模拟器实测 444–900pt，且逐次增长）。
        panel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.topAnchor.constraint(equalTo: view.topAnchor),
            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        self.panel = panel
        view.backgroundColor = theme.keyboardBackground
        appliedStyle = traitCollection.userInterfaceStyle
    }

    private func addHeightConstraint() {
        // 999：低于必需，避免与系统的封装高度约束冲突。
        // 只有这条约束还不够，面板也必须用约束固定（见 `installPanel()`）。
        inputView?.allowsSelfSizing = true
        let height = view.heightAnchor.constraint(equalToConstant: targetKeyboardHeight())
        height.priority = UILayoutPriority(999)
        height.isActive = true
        heightConstraint = height
    }

    /// 每次弹出都重新登记高度：换宿主或重新弹出时系统可能仍用上一次的默认高度。
    private func reassertHeight() {
        guard let heightConstraint else { return }
        heightConstraint.isActive = false
        heightConstraint.constant = targetKeyboardHeight()
        heightConstraint.isActive = true
    }

    private func targetKeyboardHeight() -> CGFloat {
        let screenBounds = UIScreen.main.bounds
        return CGFloat(KeyboardSizing.totalHeight(
            containerWidth: Double(view.bounds.width),
            screenWidth: Double(screenBounds.width),
            screenHeight: Double(screenBounds.height),
            isPad: traitCollection.userInterfaceIdiom == .pad
        ))
    }

    private func updateHeightConstraint() {
        guard let heightConstraint else { return }
        let target = targetKeyboardHeight()
        if heightConstraint.constant != target {
            heightConstraint.constant = target
        }
    }

    /// 地球键必须走 `handleInputModeList(from:with:)`，系统会把手势事件一并传进来。
    ///
    /// 切换布局会重建按键视图，所以每次状态变化后都要重新挂一次 target-action。
    private func attachGlobeAction() {
        guard let globe = panel?.globeKeyView else { return }
        guard globe !== globeTargetView else { return }
        globe.addTarget(self,
                        action: #selector(handleInputModeList(from:with:)),
                        for: .allTouchEvents)
        globeTargetView = globe
    }

    private func updateReturnKeyType() {
        panel?.updateReturnKeyType(textDocumentProxy.returnKeyType ?? .default)
    }

    private func updateFieldMode() {
        panel?.controller.applyFieldMode(Self.fieldMode(for: textDocumentProxy.keyboardType))
        panel?.refresh()
    }

    private static func fieldMode(for keyboardType: UIKeyboardType?) -> InputFieldMode {
        switch keyboardType {
        case .numberPad, .decimalPad, .phonePad, .numbersAndPunctuation:
            return .number
        case .emailAddress, .URL, .asciiCapable:
            return .ascii
        default:
            return .normal
        }
    }

    private func startClipboardTimer() {
        clipboardTimer?.invalidate()
        clipboardTimer = Timer.scheduledTimer(timeInterval: Self.clipboardPollInterval,
                                              target: self,
                                              selector: #selector(handleClipboardTimer),
                                              userInfo: nil,
                                              repeats: true)
    }

    @objc private func handleClipboardTimer() {
        pollClipboard()
    }

    private func pollClipboard(retryFailed: Bool = false) {
        let fullAccess = hasFullAccess
        if panel?.hasFullAccess != fullAccess {
            panel?.hasFullAccess = fullAccess
        }
        let recorded = clipboardMonitor?.poll(fullAccess ? SystemPasteboard.shared : nil,
                                              hasFullAccess: fullAccess,
                                              retryFailed: retryFailed) ?? false
        if recorded {
            panel?.reloadClipboardPanel()
        }
        panel?.refreshClipboardSuggestion()
    }

    private static func applicationSupportDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("ApplicationSupport", isDirectory: true)
    }

    // MARK: - 配色

    private func makeTheme() -> KeyboardTheme {
        let isDark = traitCollection.userInterfaceStyle == .dark
        if let store = try? ColorSchemeStore.load(),
           let theme = KeyboardTheme(store: store,
                                     schemeId: ColorSchemeStore.defaultSchemeId,
                                     isDark: isDark) {
            return theme
        }
        #if DEBUG
        NSLog("[MyTrime] 键盘配色资源缺失，使用 systemFallback")
        #endif
        return KeyboardTheme(scheme: .systemFallback, isDark: isDark)
    }

    private func applyTheme() {
        let theme = makeTheme()
        appliedStyle = traitCollection.userInterfaceStyle
        view.backgroundColor = theme.keyboardBackground
        panel?.theme = theme
    }

    // MARK: - 引擎

    /// 后台完成“加载预编译词库 → setup → 建会话”，完成前键盘可用英文。
    private func startEngineBootstrapIfNeeded() {
        guard !didStartBootstrap else { return }
        didStartBootstrap = true

        let resolvedGroup = resolvedAppGroup ?? AppGroupContainerResolver.resolve()
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory,
                                                  in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("ApplicationSupport", isDirectory: true)
        let paths = RimePaths(appGroupContainer: resolvedGroup.containerURL,
                              appSupportDirectory: appSupport)
        let sharedDataDir = KeyboardRimeBootstrap.extensionSharedDataDir(
            extensionBundleURL: Bundle.main.bundleURL
        )
        let defaults = resolvedGroup.makeUserDefaults() ?? UserDefaults.standard
        let bootstrap = KeyboardRimeBootstrap(paths: paths,
                                              sharedDataDir: sharedDataDir,
                                              userDefaults: defaults)
        panel?.controller.setStatusMessage("正在加载词库…")
        panel?.refresh()

        bootstrapQueue.async { [weak self] in
            let result = bootstrap.start()
            Task { @MainActor in
                self?.apply(result)
            }
        }
    }

    private func apply(_ result: Result<RimeInputEngine, KeyboardBootstrapFailure>) {
        switch result {
        case let .success(engine):
            self.engine = engine
            panel?.controller.setEngine(engine)
            panel?.refresh()
        case let .failure(reason):
            engine = nil
            panel?.controller.setEngine(nil)
            panel?.controller.setStatusMessage(reason.userMessage)
            panel?.refresh()
            #if DEBUG
            NSLog("[MyTrime] 键盘引擎不可用：\(reason.description)")
            #endif
        }
    }
}

// MARK: - 文本落盘

extension KeyboardViewController {

    /// 把状态机记录的上屏/删除操作按序写进宿主文档。
    ///
    /// 顺序由 ``TextOutputBuffer`` 保证；这里只在主线程跑（面板的所有回调都是
    /// `@MainActor`），因此可以直接访问 `textDocumentProxy`。
    fileprivate func flushTextOutput() {
        let effects = textOutput.drain()
        guard !effects.isEmpty else { return }
        for effect in effects {
            switch effect {
            case let .insert(text):
                textDocumentProxy.insertText(text)
            case .deleteBackward:
                textDocumentProxy.deleteBackward()
            case let .moveCursor(offset):
                textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
            }
        }
        textOutput.hasText = textDocumentProxy.hasText
    }
}

/// 把 `UITextDocumentProxy` 与 `UIPasteboard.general` 适配成 `EditHost`。
/// 仅在主线程回调（`panel.onEditCommand`）中调用。
private final class TextDocumentEditHost: EditHost {

    private let proxy: UITextDocumentProxy

    init(proxy: UITextDocumentProxy) {
        self.proxy = proxy
    }

    var selectedText: String? {
        MainActor.assumeIsolated { proxy.selectedText }
    }

    var pasteboardString: String? {
        get { UIPasteboard.general.string }
        set { UIPasteboard.general.string = newValue }
    }

    func insertText(_ text: String) {
        MainActor.assumeIsolated { proxy.insertText(text) }
    }

    func deleteBackward() {
        MainActor.assumeIsolated { proxy.deleteBackward() }
    }
}
