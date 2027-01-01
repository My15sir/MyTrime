// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 键盘面板：候选栏/工具栏 + 键盘 + `InputController` 的装配体。
///
/// 键盘扩展（`KeyboardViewController`）与主 App 的“键盘预览”共用这一个类，
/// 保证两条路径的布局、配色与交互完全一致——UI 测试跑的预览页因此能代表
/// 真实键盘的行为。
@MainActor
public final class KeyboardPanel: UIView {

    public let candidateBar: CandidateBarView
    public let keyboardView: KeyboardView
    public let toolbar: ToolbarView
    public let controller: InputController

    public var theme: KeyboardTheme {
        didSet {
            backgroundColor = theme.keyboardBackground
            candidateBar.theme = theme
            keyboardView.theme = theme
            toolbar.theme = theme
            activePanelThemeUpdater?(theme)
        }
    }

    /// 状态变化回调（面板已经把状态刷到视图上，这里只是转发给宿主）。
    public var onStateChange: (@MainActor (InputControllerState) -> Void)?

    /// 按键回调（在面板处理完之后额外通知宿主，例如地球键要交给系统）。
    public var onKey: (@MainActor (KeyAction) -> Void)?

    /// 每次按键/选候选处理完之后、界面刷新之前回调。
    ///
    /// 宿主在这里把 ``TextOutputBuffer`` 里记录的上屏/删除操作落盘到真实的
    /// `textDocumentProxy` / `UITextField`（主线程、顺序不变）。
    public var onAfterAction: (@MainActor () -> Void)?

    /// 工具栏“收起”按钮：扩展调用 `dismissKeyboard()`；预览页让文本框失焦。
    public var onRequestDismissKeyboard: (@MainActor () -> Void)?

    /// 剪切 / 复制 / 粘贴：由宿主执行（调用 `EditCommandExecutor`），返回要提示用户的文案（成功返回 nil）。
    public var onEditCommand: (@MainActor (EditCommand) -> String?)?

    /// 打开剪贴板面板前回调，宿主在这里立即检查一次系统剪贴板。
    public var onWillShowClipboard: (@MainActor () -> Void)?

    private static let transientNoticeDuration: TimeInterval = 2.0

    private let symbolStore: SymbolPanelStore?
    private let symbolHistoryDefaults: UserDefaults?
    private var symbolHistory: SymbolHistory
    private var emojiHistory: SymbolHistory
    private let clipboardHistory: ClipboardHistory
    private let phraseStore: PhraseStore
    private let clipboardMonitor: ClipboardMonitor?
    private let settingsStore: KeyboardSettingsStore

    /// 宿主当前是否拥有「允许完全访问」权限（扩展每次 `viewWillAppear` 刷新）。
    public var hasFullAccess: Bool {
        didSet {
            activeClipboardView?.hasFullAccess = hasFullAccess
            activeSettingsView?.hasFullAccess = hasFullAccess
        }
    }

    private var activePanel: UIView?
    private var activePanelThemeUpdater: ((KeyboardTheme) -> Void)?
    private var activeSymbolView: SymbolPanelView?
    private var activeClipboardView: ClipboardPanelView?
    private var activeSettingsView: SettingsPanelView?
    private var transientNotice: String?
    private var noticeTimer: Timer?
    private var cachedSchemaId: String?
    private var cachedSchemaShortName = SchemaCycle.fallbackShortName

    /// - Parameter metrics: 按键间距等参数；传 nil 用默认值。
    ///   不用默认参数表达式 `KeyboardView.Metrics()`：项目是 Swift 5 语言模式，
    ///   默认参数在 nonisolated 上下文求值，构造 `@MainActor` 类型会踩隔离检查。
    public init(controller: InputController,
                theme: KeyboardTheme,
                metrics: KeyboardView.Metrics? = nil,
                symbolHistoryDefaults: UserDefaults? = nil,
                clipboard: ClipboardHistory? = nil,
                phrases: PhraseStore? = nil,
                clipboardMonitor: ClipboardMonitor? = nil,
                settingsStore: KeyboardSettingsStore? = nil,
                hasFullAccess: Bool = false) {
        let settingsStore = settingsStore ?? KeyboardSettingsStore()
        self.settingsStore = settingsStore
        // 先叠加设置再建按键视图，避免首次显示时重建一遍。
        controller.applySettings(settingsStore.settings)
        self.controller = controller
        self.theme = theme
        self.candidateBar = CandidateBarView(theme: theme)
        self.keyboardView = KeyboardView(layout: controller.layout, theme: theme)
        self.toolbar = ToolbarView(theme: theme)
        self.symbolHistoryDefaults = symbolHistoryDefaults
        let loadedStore = Self.loadBundledSymbolStore()
        self.symbolStore = loadedStore
        let histories = Self.loadAndMigrateHistories(from: symbolHistoryDefaults, store: loadedStore)
        self.symbolHistory = histories.symbols
        self.emojiHistory = histories.emoji
        self.clipboardHistory = clipboard ?? ClipboardHistory()
        self.phraseStore = phrases ?? PhraseStore()
        self.clipboardMonitor = clipboardMonitor
        self.hasFullAccess = hasFullAccess
        super.init(frame: .zero)

        backgroundColor = theme.keyboardBackground
        addSubview(candidateBar)
        addSubview(toolbar)
        addSubview(keyboardView)
        keyboardView.popupHost = self
        if let metrics {
            keyboardView.metrics = metrics
        }

        // 不用 `controller.onStateChange` 订阅：那是非隔离回调，在这里赋一个
        // 会碰 UIKit 的闭包会踩全局 actor 隔离检查。面板本身就是唯一的驱动方，
        // 每次操作后同步 pull 一次 `controller.state` 即可，顺序也更好推理。
        candidateBar.onSelectCandidate = { [weak self] index in
            guard let self else { return }
            self.controller.selectCandidate(at: index)
            self.commitThenRefresh()
        }
        keyboardView.onKey = { [weak self] action in
            guard let self else { return }
            switch action {
            case .showPanel(.symbols):
                self.clearTransientNotice()
                self.showSymbolPanel(category: .symbols)
            case .showPanel(.clipboard):
                self.clearTransientNotice()
                self.showClipboardPanel(.clipboard)
            case .nextSchema:
                self.clearTransientNotice()
                self.switchToNextSchema()
            case .dismiss:
                self.clearTransientNotice()
                self.onRequestDismissKeyboard?()
            case let .edit(command):
                self.runEditCommand(command)
            default:
                self.clearTransientNotice()
                self.controller.handle(action)
                self.commitThenRefresh()
            }
            self.onKey?(action)
        }
        toolbar.onAction = { [weak self] action in
            self?.handleToolbarAction(action)
        }
        toolbar.onOpenSettings = { [weak self] in
            self?.showSettingsPanel()
        }
        toolbar.onTapClipboardSuggestion = { [weak self] in
            guard let self, let entry = self.clipboardMonitor?.freshEntry else { return }
            self.controller.insertLiteral(entry.text)
            self.clipboardMonitor?.dismissFresh()
            self.commitThenRefresh()
        }
        toolbar.onDismissClipboardSuggestion = { [weak self] in
            guard let self else { return }
            self.clipboardMonitor?.dismissFresh()
            self.refreshClipboardSuggestion()
        }
        applySettings()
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

    /// 重新读取设置：在别的 App 里改过后，已经存在的键盘实例也要跟上。
    public func reloadSettings() {
        let previous = settingsStore.settings
        settingsStore.reload()
        guard settingsStore.settings != previous else { return }
        applySettings()
    }

    /// 刷新工具栏上的剪贴板快捷条（从 `ClipboardMonitor.freshEntry` 读取，过期自动隐藏）。
    public func refreshClipboardSuggestion() {
        toolbar.updateClipboardSuggestion(clipboardMonitor?.freshEntry?.text)
    }

    /// 采集到新条目后刷新正在显示的剪贴板面板。
    public func reloadClipboardPanel() {
        activeClipboardView?.reloadData()
    }

    // MARK: - 布局

    public override func layoutSubviews() {
        super.layoutSubviews()
        let barHeight = min(CandidateBarView.preferredHeight, bounds.height)
        candidateBar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: barHeight)
        toolbar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: barHeight)
        keyboardView.frame = CGRect(x: 0,
                                    y: barHeight,
                                    width: bounds.width,
                                    height: max(0, bounds.height - barHeight))
        activePanel?.frame = bounds
    }

    public override func willMove(toSuperview newSuperview: UIView?) {
        super.willMove(toSuperview: newSuperview)
        if newSuperview == nil {
            clearTransientNotice()
        }
    }

    // MARK: - 内部

    private static func loadBundledSymbolStore() -> SymbolPanelStore? {
        guard let url = Bundle.main.url(forResource: "symbol_panels", withExtension: "json") else {
            return nil
        }
        return try? SymbolPanelStore(contentsOf: url)
    }

    private static func loadAndMigrateHistories(
        from defaults: UserDefaults?,
        store: SymbolPanelStore?
    ) -> (symbols: SymbolHistory, emoji: SymbolHistory) {
        let rawSymbols = SymbolHistory.load(from: defaults, key: SymbolHistory.defaultsKey)
        let rawEmoji = SymbolHistory.load(from: defaults, key: SymbolHistory.emojiDefaultsKey)
        guard let store else {
            return (rawSymbols, rawEmoji)
        }
        let migrated = SymbolHistory.migrate(symbols: rawSymbols,
                                             emoji: rawEmoji,
                                             emojiTexts: store.emojiItemTexts())
        if migrated.symbols != rawSymbols {
            migrated.symbols.save(to: defaults, key: SymbolHistory.defaultsKey)
        }
        if migrated.emoji != rawEmoji {
            migrated.emoji.save(to: defaults, key: SymbolHistory.emojiDefaultsKey)
        }
        return migrated
    }

    /// 先让宿主把文字写进输入框，再刷新键盘界面：上屏不必等候选栏与按键重绘。
    private func commitThenRefresh() {
        onAfterAction?()
        apply(controller.state)
    }

    private func runEditCommand(_ command: EditCommand) {
        if let message = onEditCommand?(command) {
            showTransientNotice(message)
        } else {
            clearTransientNotice()
            apply(controller.state)
        }
    }

    private func apply(_ state: InputControllerState) {
        keyboardView.update(layout: controller.layout,
                            shiftState: state.rendersUppercase ? state.shift : .off,
                            isAsciiMode: state.asciiMode || controller.usesHalfWidthPunctuation,
                            isComposing: state.snapshot.isComposing)
        let effectiveStatus = transientNotice ?? state.statusMessage
        candidateBar.update(snapshot: state.snapshot, statusMessage: effectiveStatus)
        toolbar.update(model: ToolbarModel(isAsciiMode: state.asciiMode,
                                           schemaShortName: currentSchemaShortName(),
                                           entries: settingsStore.settings.toolbar))
        refreshClipboardSuggestion()
        updateTopVisibility(for: state, effectiveStatus: effectiveStatus)
        onStateChange?(state)
    }

    private func showTransientNotice(_ message: String) {
        noticeTimer?.invalidate()
        transientNotice = message
        apply(controller.state)
        noticeTimer = Timer.scheduledTimer(timeInterval: Self.transientNoticeDuration,
                                           target: self,
                                           selector: #selector(handleNoticeTimerExpired),
                                           userInfo: nil,
                                           repeats: false)
    }

    private func clearTransientNotice() {
        noticeTimer?.invalidate()
        noticeTimer = nil
        transientNotice = nil
    }

    @objc private func handleNoticeTimerExpired() {
        clearTransientNotice()
        apply(controller.state)
    }

    /// 当前方案短名（小鹤双拼→“鹤”、虎码→“虎”）。
    ///
    /// 每次 `apply` 都会调它（每键一次），缓存住上次的 schema id，
    /// 只有换方案时才重新向引擎要 `schema_list`。
    private func currentSchemaShortName() -> String {
        let current = controller.currentSchemaId()
        if current == cachedSchemaId { return cachedSchemaShortName }
        cachedSchemaId = current
        let displayName = controller.schemas().first { $0.schemaId == current }?.name ?? ""
        cachedSchemaShortName = SchemaCycle.shortName(for: current, displayName: displayName)
        return cachedSchemaShortName
    }

    private func updateTopVisibility(for state: InputControllerState, effectiveStatus: String?) {
        if activePanel != nil {
            toolbar.isHidden = true
            candidateBar.isHidden = true
            keyboardView.isHidden = true
            return
        }
        keyboardView.isHidden = false
        let hasComposition = state.snapshot.isComposing || !state.snapshot.candidates.isEmpty
        let showCandidateBar = hasComposition || effectiveStatus != nil
        candidateBar.isHidden = !showCandidateBar
        toolbar.isHidden = showCandidateBar
    }

    private func handleToolbarAction(_ action: ToolbarAction) {
        switch action {
        case .toggleMode:
            controller.toggleMode()
            commitThenRefresh()
        case .paste:
            runEditCommand(.paste)
        case .switchSchema:
            switchToNextSchema()
        case .clipboard:
            showClipboardPanel(.clipboard)
        case .phrases:
            showClipboardPanel(.phrases)
        case .symbols:
            showSymbolPanel(category: .symbols)
        case .emoji:
            showSymbolPanel(category: .emoji)
        case .dismiss:
            onRequestDismissKeyboard?()
        }
    }

    /// 在 `schema_list` 的方案间循环切换（小鹤双拼 ⇄ 虎码）。
    private func switchToNextSchema() {
        let ids = controller.schemas().map(\.schemaId)
        guard let next = SchemaCycle.next(after: controller.currentSchemaId(), in: ids) else {
            return
        }
        controller.selectSchema(next)
        apply(controller.state)
    }

    // MARK: - 面板管理

    private func applySettings() {
        let settings = settingsStore.settings
        controller.applySettings(settings)
        keyboardView.longPressDelay = settings.longPressDelay
        keyboardView.isHapticsEnabled = settings.isHapticsEnabled
        activeSettingsView?.update(settings: settings)
        apply(controller.state)
    }

    private func showSettingsPanel() {
        clearTransientNotice()
        settingsStore.reload()
        applySettings()
        let panel = SettingsPanelView(settings: settingsStore.settings,
                                      baseLayouts: controller.baseLayouts,
                                      hasFullAccess: hasFullAccess,
                                      theme: theme)
        panel.onBack = { [weak self] in
            self?.closePanel()
        }
        panel.onUpdate = { [weak self] change in
            guard let self else { return false }
            let saved = self.settingsStore.update(change)
            self.applySettings()
            return saved
        }
        presentPanel(panel, themeUpdater: { [weak panel] theme in
            panel?.theme = theme
        })
        activeSettingsView = panel
    }

    private func presentPanel(_ panel: UIView, themeUpdater: ((KeyboardTheme) -> Void)?) {
        activePanel?.removeFromSuperview()
        activeSymbolView = nil
        activeClipboardView = nil
        activeSettingsView = nil
        activePanel = panel
        activePanelThemeUpdater = themeUpdater
        addSubview(panel)
        panel.frame = bounds
        bringSubviewToFront(panel)
        apply(controller.state)
        setNeedsLayout()
    }

    private func closePanel() {
        activePanel?.removeFromSuperview()
        activePanel = nil
        activePanelThemeUpdater = nil
        activeSymbolView = nil
        activeClipboardView = nil
        activeSettingsView = nil
        apply(controller.state)
        setNeedsLayout()
    }

    private func showClipboardPanel(_ content: ClipboardPanelView.Content) {
        if content == .clipboard {
            onWillShowClipboard?()
            clipboardHistory.reload()
        }
        let clipboardPanel = ClipboardPanelView(content: content,
                                                history: clipboardHistory,
                                                phrases: phraseStore,
                                                hasFullAccess: hasFullAccess,
                                                theme: theme)
        clipboardPanel.onBack = { [weak self] in
            self?.closePanel()
        }
        clipboardPanel.onInsert = { [weak self] text in
            guard let self else { return }
            self.controller.insertLiteral(text)
            self.closePanel()
            self.onAfterAction?()
        }
        presentPanel(clipboardPanel, themeUpdater: { [weak clipboardPanel] theme in
            clipboardPanel?.theme = theme
        })
        activeClipboardView = clipboardPanel
    }

    private func showSymbolPanel(category: SymbolPanelCategory) {
        let histories = Self.loadAndMigrateHistories(from: symbolHistoryDefaults, store: symbolStore)
        symbolHistory = histories.symbols
        emojiHistory = histories.emoji
        let activeHistory = category == .emoji ? emojiHistory : symbolHistory
        let symbols = SymbolPanelView(store: symbolStore,
                                      category: category,
                                      history: activeHistory,
                                      historyDefaults: symbolHistoryDefaults,
                                      theme: theme)
        symbols.onBack = { [weak self] in
            self?.closePanel()
        }
        symbols.onHistoryChanged = { [weak self] history in
            switch category {
            case .symbols:
                self?.symbolHistory = history
            case .emoji:
                self?.emojiHistory = history
            }
        }
        symbols.onDelete = { [weak self] in
            guard let self else { return }
            self.controller.handle(.backspace)
            self.commitThenRefresh()
        }
        symbols.onSelectItem = { [weak self] item, panel in
            guard let self else { return }
            switch panel.type {
            case .symbol:
                self.controller.insertSymbolCode(item.text)
                self.closePanel()
            case .history, .single, .variableLength:
                self.controller.insertSymbol(item.text)
                self.apply(self.controller.state)
                if panel.type == .history {
                    self.activeSymbolView?.reloadHistory()
                }
            }
            self.onAfterAction?()
        }
        presentPanel(symbols, themeUpdater: { [weak symbols] theme in
            symbols?.theme = theme
        })
        activeSymbolView = symbols
    }
}
