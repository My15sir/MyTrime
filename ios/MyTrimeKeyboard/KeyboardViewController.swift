// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import KeyboardUI
import MyTrimeCore
import RimeBridge
import UIKit

/// P3 键盘扩展：librime 会话 + 布局 + 候选栏 + 配色。
///
/// 边界（`ios/docs/DEVELOPMENT_PLAN.md` §3.1、`ios/docs/RESEARCH.md` §7）：
/// - 扩展进程内存上限 48–77MB，**只**做 `setup()` + 建一个会话，
///   绝不调用 maintenance / deploy（部署由主 App 完成，扩展只读版本戳）；
/// - 版本戳缺失或与当前 `appBuild` / `librimeVersion` 不符时不 setup，
///   候选栏显示“请打开 MyTrime 完成部署”，键盘仍可输入英文/符号；
/// - App Group 不可用（未签名构建）时同样降级。
///
/// 引擎初始化放在后台串行队列，界面先装好、英文立即可用，等引擎就绪后再切到
/// 中文布局，因此不会出现“键盘空白几百毫秒”。
@MainActor
final class KeyboardViewController: UIInputViewController {

    /// 键盘总高：候选栏 44pt + 键盘 216pt，接近系统中文键盘。
    static let keyboardHeight: CGFloat = 260

    private var panel: KeyboardPanel?
    private var engine: RimeInputEngine?
    /// `InputController` 记录的文本操作在这里落盘到 `textDocumentProxy`。
    private let textOutput = TextOutputBuffer()
    private var didStartBootstrap = false
    private weak var globeTargetView: KeyView?
    private var appliedStyle: UIUserInterfaceStyle?
    /// 上一次成功读取的剪贴板 changeCount（仅在 `hasFullAccess` 时访问）。
    private var lastPasteboardChangeCount: Int?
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
        panel?.needsInputModeSwitchKey = needsInputModeSwitchKey
        attachGlobeAction()
        updateReturnKeyType()
        recordClipboardIfNeeded()
        startEngineBootstrapIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        panel?.frame = view.bounds
        // `traitCollectionDidChange` 在 iOS 17 起被弃用，这里用布局时机比对外观，
        // 避免为了一个配色切换引入 `registerForTraitChanges` 的版本分支。
        if appliedStyle != traitCollection.userInterfaceStyle {
            applyTheme()
        }
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        updateReturnKeyType()
        recordClipboardIfNeeded()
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
        let controller = InputController(engine: nil, output: textOutput)
        let resolvedGroup = AppGroupContainerResolver.resolve()
        resolvedAppGroup = resolvedGroup
        // 与 `Rime/` 同级放在 App Group 根目录：不属于 librime 用户数据。
        let clipboardFileURL = resolvedGroup.containerURL?.appendingPathComponent("clipboard.json")
        let clipboardHistory = ClipboardHistory(fileURL: clipboardFileURL)
        let defaults = resolvedGroup.makeUserDefaults()
        // 符号使用历史优先写 App Group；未签名构建 App Group 不可用时退到扩展本地。
        let symbolDefaults = defaults ?? UserDefaults.standard
        controller.onSchemaSelected = { selected in
            defaults?.set(selected, forKey: AppGroup.selectedSchemaIdKey)
        }
        let panel = KeyboardPanel(controller: controller,
                                  theme: theme,
                                  clipboardHistory: clipboardHistory,
                                  clipboardHasFullAccess: hasFullAccess,
                                  symbolHistoryDefaults: symbolDefaults)
        panel.frame = view.bounds
        panel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        panel.onStateChange = { [weak self] _ in
            self?.attachGlobeAction()
        }
        panel.onAfterAction = { [weak self] in
            self?.flushTextOutput()
        }
        panel.onRequestDismissKeyboard = { [weak self] in
            self?.dismissKeyboard()
        }
        view.addSubview(panel)
        self.panel = panel
        view.backgroundColor = theme.keyboardBackground
        appliedStyle = traitCollection.userInterfaceStyle
    }

    /// 只在“允许完全访问”时读取系统剪贴板；changeCount 变化才记录新文本。
    /// 无 App Group（未签名构建）时 `ClipboardHistory` 只在内存里保存。
    private func recordClipboardIfNeeded() {
        panel?.clipboardHasFullAccess = hasFullAccess
        guard hasFullAccess else {
            lastPasteboardChangeCount = nil
            return
        }
        let pasteboard = UIPasteboard.general
        guard lastPasteboardChangeCount != pasteboard.changeCount else { return }
        lastPasteboardChangeCount = pasteboard.changeCount
        // 密码管理器复制密码时会标记为隐藏/临时内容（nspasteboard.org 约定），
        // 这类内容不进历史，避免密码被持久化到 App Group。
        let sensitiveTypes: Set<String> = ["org.nspasteboard.ConcealedType",
                                           "org.nspasteboard.TransientType"]
        guard !pasteboard.types.contains(where: sensitiveTypes.contains) else { return }
        guard let text = pasteboard.string, !text.isEmpty else { return }
        panel?.clipboardHistory.record(text)
    }

    private func addHeightConstraint() {
        // 高优先级而非必需：系统对 inputView 高度有自己的约束，必需约束会冲突。
        let height = view.heightAnchor.constraint(equalToConstant: Self.keyboardHeight)
        height.priority = .defaultHigh
        height.isActive = true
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

    /// 后台完成“读版本戳 → setup → 建会话”，完成前键盘可用英文。
    private func startEngineBootstrapIfNeeded() {
        guard !didStartBootstrap else { return }
        didStartBootstrap = true

        let resolvedGroup = resolvedAppGroup ?? AppGroupContainerResolver.resolve()
        guard let container = resolvedGroup.containerURL else {
            panel?.controller.setStatusMessage(KeyboardBootstrapFailure.appGroupUnavailable.userMessage)
            panel?.refresh()
            return
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory,
                                                  in: .userDomainMask).first ?? container
        let paths = RimePaths(appGroupContainer: container, appSupportDirectory: appSupport)
        let sharedDataDir = KeyboardRimeBootstrap.extensionSharedDataDir(
            extensionBundleURL: Bundle.main.bundleURL
        )
        let appBuild = KeyboardRimeBootstrap.currentAppBuild()
        let defaults = resolvedGroup.makeUserDefaults()
        let bootstrap = KeyboardRimeBootstrap(paths: paths,
                                              sharedDataDir: sharedDataDir,
                                              appBuild: appBuild,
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
            }
        }
        textOutput.hasText = textDocumentProxy.hasText
    }
}
