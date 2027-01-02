// SPDX-FileCopyrightText: 2027 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 键盘内设置面板（长按工具栏 `中/En` 打开）。
///
/// 列表页用 `UITableView`，选内容用 `UICollectionView`。每次修改都经 `onUpdate` 立即保存并生效；
/// 列表里没有的内容从系统剪贴板填入（键盘扩展里无法再弹出键盘打字）。
@MainActor
public final class SettingsPanelView: UIView {

    /// 正在选内容的对象。
    private enum PickTarget: Equatable {
        case tap(String)
        case longPress(String)
        case title(ToolbarAction)
    }

    private enum Page: Equatable {
        case home
        case toolbar
        case toolbarItem(ToolbarAction)
        case numberKeys
        case numberKey(String)
        case letters
        case picker(PickTarget)
    }

    private struct Row {
        let identifier: String
        let title: String
        var detail = ""
        var showsArrow = false
        let action: @MainActor () -> Void
    }

    private enum Choice: Equatable {
        case paste
        case none
        case standard
        case text(String)

        var label: String {
            switch self {
            case .paste: return "从剪贴板填入"
            case .none: return "无"
            case .standard: return "默认"
            case let .text(text): return text
            }
        }

        var identifier: String {
            switch self {
            case .paste: return "settings.choice.paste"
            case .none: return "settings.choice.none"
            case .standard: return "settings.choice.default"
            case let .text(text): return "settings.choice.\(text)"
            }
        }
    }

    public var onBack: (@MainActor () -> Void)?
    /// 保存并应用一次修改；返回是否已写入存储。
    public var onUpdate: (@MainActor ((inout KeyboardSettings) -> Void) -> Bool)?

    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }
    public var hasFullAccess: Bool

    private var settings: KeyboardSettings
    private let baseLayouts: KeyboardLayoutStore
    private let pasteboard: PasteboardReading

    private var page = Page.home
    /// 上级页面及其滚动位置，返回时还原。
    private var history: [(page: Page, offset: CGPoint)] = []
    private var rows: [Row] = []
    private var choices: [Choice] = []
    private var isConfirmingReset = false
    private var confirmTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    private let topBar = UIView()
    private let backButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let choiceView: UICollectionView
    private let toastLabel = UILabel()

    private static let rowIdentifier = "settingsRow"
    private static let choiceIdentifier = "settingsChoice"
    private static let topHeight: CGFloat = 40
    private static let rowHeight: CGFloat = 36

    private static let symbolChoices: [String] = [
        "()", "[]", "{}", "<>", "\"\"", "''", "（）", "【】", "《》", "「」", "“”", "‘’",
        "+", "-", "*", "/", "=", "%", "@", "#", "&", "_", "~", "^", "|", "\\", "$",
        ",", ".", "?", "!", ":", ";", "'", "\"", "`", "(", ")", "[", "]", "{", "}", "<", ">",
        "，", "。", "？", "！", "：", "；", "、", "…", "……", "—", "——", "·", "￥",
        "×", "÷", "±", "≈", "≠", "≤", "≥", "°", "℃", "→", "←", "↑", "↓", "√", "★", "※",
        "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ".com", "https://",
    ]
    private static let titleChoices: [String] = [
        "剪", "贴", "复", "粘", "板", "常", "语", "词", "短", "符", "号", "标", "表", "情", "笑", "颜", "收", "隐", "关",
        "剪贴", "粘贴", "短语", "符号", "表情", "收起",
    ]

    public init(settings: KeyboardSettings,
                baseLayouts: KeyboardLayoutStore,
                hasFullAccess: Bool,
                theme: KeyboardTheme,
                pasteboard: PasteboardReading? = nil) {
        self.settings = settings
        self.baseLayouts = baseLayouts
        self.hasFullAccess = hasFullAccess
        self.theme = theme
        self.pasteboard = pasteboard ?? SystemPasteboard.shared
        let flow = UICollectionViewFlowLayout()
        flow.minimumInteritemSpacing = 6
        flow.minimumLineSpacing = 6
        flow.sectionInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        choiceView = UICollectionView(frame: .zero, collectionViewLayout: flow)
        super.init(frame: .zero)
        configureViews()
        applyTheme()
        reload()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("SettingsPanelView 只支持代码构建")
    }

    deinit {
        confirmTask?.cancel()
        toastTask?.cancel()
    }

    // MARK: - 视图

    private func configureViews() {
        addSubview(topBar)
        let backConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        backButton.setImage(UIImage(systemName: "chevron.left", withConfiguration: backConfig), for: .normal)
        backButton.accessibilityIdentifier = "settings.back"
        backButton.accessibilityLabel = "返回"
        backButton.layer.cornerRadius = 5
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        topBar.addSubview(backButton)

        titleLabel.textAlignment = .center
        titleLabel.font = .systemFont(ofSize: 15, weight: .medium)
        titleLabel.accessibilityIdentifier = "settings.title"
        topBar.addSubview(titleLabel)

        tableView.rowHeight = Self.rowHeight
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(SettingsRowCell.self, forCellReuseIdentifier: Self.rowIdentifier)
        tableView.accessibilityIdentifier = "settings.list"
        addSubview(tableView)

        choiceView.alwaysBounceVertical = true
        choiceView.dataSource = self
        choiceView.delegate = self
        choiceView.register(SymbolCell.self, forCellWithReuseIdentifier: Self.choiceIdentifier)
        addSubview(choiceView)

        toastLabel.textAlignment = .center
        toastLabel.numberOfLines = 0
        toastLabel.font = .systemFont(ofSize: 12, weight: .medium)
        toastLabel.layer.cornerRadius = 8
        toastLabel.layer.masksToBounds = true
        toastLabel.accessibilityIdentifier = "settings.toast"
        toastLabel.isUserInteractionEnabled = false
        toastLabel.isHidden = true
        addSubview(toastLabel)
    }

    private func applyTheme() {
        backgroundColor = theme.keyboardBackground
        topBar.backgroundColor = theme.candidateBarBackground
        backButton.backgroundColor = theme.offKeyBackground
        backButton.tintColor = theme.offKeyText
        titleLabel.textColor = theme.keyText
        tableView.backgroundColor = theme.keyboardBackground
        tableView.separatorColor = theme.commentText.withAlphaComponent(0.3)
        choiceView.backgroundColor = theme.keyboardBackground
        toastLabel.backgroundColor = theme.onKeyBackground
        toastLabel.textColor = theme.onKeyText
        tableView.reloadData()
        choiceView.reloadData()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let top = Self.topHeight
        topBar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: top)
        backButton.frame = CGRect(x: 6, y: 5, width: 36, height: top - 10)
        titleLabel.frame = CGRect(x: 48, y: 5, width: max(0, bounds.width - 96), height: top - 10)
        let body = CGRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
        tableView.frame = body
        choiceView.frame = body
        toastLabel.frame = CGRect(x: 16,
                                  y: max(top + 4, bounds.height - 42),
                                  width: max(0, bounds.width - 32),
                                  height: 34)
    }

    // MARK: - 导航与刷新

    /// 设置在面板之外变化后同步显示。
    public func update(settings: KeyboardSettings) {
        guard settings != self.settings else { return }
        self.settings = settings
        reload()
    }

    private func open(_ next: Page) {
        history.append((page, tableView.contentOffset))
        page = next
        isConfirmingReset = false
        reload()
        tableView.setContentOffset(.zero, animated: false)
        choiceView.setContentOffset(.zero, animated: false)
    }

    private func goBack() {
        guard let previous = history.popLast() else {
            onBack?()
            return
        }
        page = previous.page
        reload()
        tableView.layoutIfNeeded()
        tableView.setContentOffset(previous.offset, animated: false)
    }

    private func reload() {
        if case let .picker(target) = page {
            choices = makeChoices(for: target)
            tableView.isHidden = true
            choiceView.isHidden = false
            choiceView.reloadData()
        } else {
            rows = makeRows()
            tableView.isHidden = false
            choiceView.isHidden = true
            tableView.reloadData()
        }
        titleLabel.text = title(for: page)
    }

    private func title(for page: Page) -> String {
        switch page {
        case .home: return "键盘设置"
        case .toolbar: return "工具栏按钮"
        case let .toolbarItem(action): return name(of: action)
        case .numberKeys: return "数字页符号键"
        case let .numberKey(id): return "\(baseKey(id)?.label ?? "") 键"
        case .letters: return "字母与标点长按"
        case let .picker(.tap(id)): return "\(baseKey(id)?.label ?? "") 键点按"
        case let .picker(.longPress(id)): return "\(baseKey(id)?.label ?? "") 键长按"
        case let .picker(.title(action)): return "\(name(of: action))按钮文字"
        }
    }

    // MARK: - 列表内容

    private func makeRows() -> [Row] {
        switch page {
        case .home: return homeRows()
        case .toolbar:
            return settings.toolbar.map { entry in
                let action = entry.action
                return Row(identifier: "settings.toolbar.\(action.rawValue)",
                           title: name(of: action),
                           detail: entry.isHidden ? "已隐藏" : (entry.title ?? "显示"),
                           showsArrow: true) { [weak self] in self?.open(.toolbarItem(action)) }
            }
        case let .toolbarItem(action): return toolbarItemRows(action)
        case .numberKeys:
            return KeyboardSettings.numberKeyIds.map { id in
                let key = currentKey(id)
                return Row(identifier: "settings.number.\(id)",
                           title: "\(baseKey(id)?.label ?? "") 键",
                           detail: "点按 \(key?.label ?? "")  长按 \(longPressText(key))",
                           showsArrow: true) { [weak self] in self?.open(.numberKey(id)) }
            }
        case let .numberKey(id):
            let key = currentKey(id)
            return [
                Row(identifier: "settings.tap", title: "点按", detail: key?.label ?? "", showsArrow: true) {
                    [weak self] in self?.open(.picker(.tap(id)))
                },
                Row(identifier: "settings.longPress", title: "长按", detail: longPressText(key), showsArrow: true) {
                    [weak self] in self?.open(.picker(.longPress(id)))
                },
            ]
        case .letters:
            return KeyboardSettings.mainKeyIds.map { id in
                Row(identifier: "settings.letter.\(id)",
                    title: baseKey(id)?.label ?? "",
                    detail: longPressText(currentKey(id)),
                    showsArrow: true) { [weak self] in self?.open(.picker(.longPress(id))) }
            }
        case .picker:
            return []
        }
    }

    private func homeRows() -> [Row] {
        [
            Row(identifier: "settings.toolbar", title: "工具栏按钮", detail: "显示、顺序、文字", showsArrow: true) {
                [weak self] in self?.open(.toolbar)
            },
            Row(identifier: "settings.numberKeys", title: "数字页符号键", detail: "点按、长按", showsArrow: true) {
                [weak self] in self?.open(.numberKeys)
            },
            Row(identifier: "settings.letters", title: "字母与标点长按", detail: "a–z ， 。", showsArrow: true) {
                [weak self] in self?.open(.letters)
            },
            Row(identifier: "settings.delay", title: "长按触发时间（点按切换）",
                detail: String(format: "%.1f 秒", settings.longPressDelay)) { [weak self] in
                self?.change { settings in
                    let options = KeyboardSettings.longPressDelays
                    let index = options.firstIndex(of: settings.longPressDelay) ?? 0
                    settings.setLongPressDelay(options[(index + 1) % options.count])
                }
            },
            Row(identifier: "settings.haptics", title: "按键震动",
                detail: settings.isHapticsEnabled ? "开" : "关") { [weak self] in
                self?.change { $0.isHapticsEnabled.toggle() }
            },
            Row(identifier: "settings.reset",
                title: isConfirmingReset ? "再点一次，恢复全部默认设置" : "恢复默认设置") { [weak self] in
                self?.resetTapped()
            },
        ]
    }

    private func toolbarItemRows(_ action: ToolbarAction) -> [Row] {
        guard let index = settings.toolbar.firstIndex(where: { $0.action == action }) else { return [] }
        let entry = settings.toolbar[index]
        var rows: [Row] = []
        if entry.canHide {
            rows.append(Row(identifier: "settings.visible", title: "在工具栏显示",
                            detail: entry.isHidden ? "关" : "开") { [weak self] in
                self?.change { $0.setHidden(!entry.isHidden, for: action) }
            })
        }
        let position = "第 \(index + 1) 位，共 \(settings.toolbar.count) 个"
        rows.append(Row(identifier: "settings.moveLeft", title: "左移一位", detail: position) { [weak self] in
            self?.change { $0.moveToolbarEntry(action, by: -1) }
        })
        rows.append(Row(identifier: "settings.moveRight", title: "右移一位", detail: position) { [weak self] in
            self?.change { $0.moveToolbarEntry(action, by: 1) }
        })
        if entry.canRename {
            rows.append(Row(identifier: "settings.rename", title: "按钮文字",
                            detail: entry.title ?? "默认", showsArrow: true) { [weak self] in
                self?.open(.picker(.title(action)))
            })
        }
        return rows
    }

    private func name(of action: ToolbarAction) -> String {
        switch action {
        case .toggleMode: return "中/En"
        case .paste: return "粘贴"
        case .clipboard: return "剪贴板"
        case .phrases: return "常用语"
        case .symbols: return "符号"
        case .emoji: return "表情"
        case .switchSchema: return "切换方案"
        case .dismiss: return "收起键盘"
        }
    }

    private func baseKey(_ id: String) -> Key? {
        key(id, in: baseLayouts)
    }

    private func currentKey(_ id: String) -> Key? {
        guard let key = baseKey(id) else { return nil }
        return settings.override(forKey: id).map(key.applying) ?? key
    }

    private func key(_ id: String, in store: KeyboardLayoutStore) -> Key? {
        let kind: LayoutKind = KeyboardSettings.numberKeyIds.contains(id) ? .number : .chinese
        return store.layout(kind, needsInputModeSwitchKey: false).key(id: id)
    }

    private func longPressText(_ key: Key?) -> String {
        guard let key, key.gestures[.longPress] != nil else { return "无" }
        return key.symbolLabel ?? "有"
    }

    // MARK: - 选择内容

    private func makeChoices(for target: PickTarget) -> [Choice] {
        switch target {
        case .tap: return [.paste, .standard] + Self.symbolChoices.map(Choice.text)
        case .longPress: return [.paste, .none, .standard] + Self.symbolChoices.map(Choice.text)
        case .title: return [.paste, .standard] + Self.titleChoices.map(Choice.text)
        }
    }

    private func currentChoice(for target: PickTarget) -> Choice {
        let text: String?
        switch target {
        case let .tap(id): text = settings.override(forKey: id)?.tap
        case let .longPress(id): text = settings.override(forKey: id)?.longPress
        case let .title(action): text = settings.toolbar.first { $0.action == action }?.title
        }
        guard let text else { return .standard }
        return text.isEmpty ? .none : .text(text)
    }

    private func pick(_ choice: Choice, for target: PickTarget) {
        let text: String?
        switch choice {
        case .paste:
            guard let pasted = pastedText(for: target) else { return }
            text = pasted
        case .none: text = ""
        case .standard: text = nil
        case let .text(value): text = value
        }
        goBack()
        change { settings in
            switch target {
            case let .tap(id): settings.setTap(text, forNumberKey: id)
            case let .longPress(id): settings.setLongPress(text, forKey: id)
            case let .title(action): settings.setTitle(text, for: action)
            }
        }
    }

    /// 读取系统剪贴板；不可用时提示原因并返回 nil。
    private func pastedText(for target: PickTarget) -> String? {
        guard hasFullAccess else {
            showToast("需要在系统设置里为 MyTrime 开启“允许完全访问”")
            return nil
        }
        guard pasteboard.hasStrings,
              ClipboardHistory.shouldRecord(types: pasteboard.types),
              let raw = pasteboard.string else {
            showToast("剪贴板里没有可用的文字")
            return nil
        }
        let limit: Int
        if case .title = target {
            limit = KeyboardSettings.maximumTitleLength
        } else {
            limit = KeyboardSettings.maximumKeyTextLength
        }
        guard let text = KeyboardSettings.sanitize(raw, maxLength: limit) else {
            showToast("请先复制一行文字，最多 \(limit) 个字")
            return nil
        }
        return text
    }

    // MARK: - 修改

    private func change(_ mutation: @escaping (inout KeyboardSettings) -> Void) {
        let saved = onUpdate?(mutation) ?? true
        // 宿主通常已经回推最新设置；没有宿主时就地修改。
        if onUpdate == nil {
            mutation(&settings)
            reload()
        }
        if !saved {
            showToast("已生效，但没能保存，下次打开键盘会还原")
        }
    }

    private func resetTapped() {
        confirmTask?.cancel()
        guard isConfirmingReset else {
            isConfirmingReset = true
            reload()
            confirmTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                self?.isConfirmingReset = false
                self?.reload()
            }
            return
        }
        isConfirmingReset = false
        change { $0 = KeyboardSettings() }
        reload()
        showToast("已恢复默认设置")
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        toastLabel.text = message
        toastLabel.isHidden = false
        bringSubviewToFront(toastLabel)
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            self?.toastLabel.isHidden = true
        }
    }

    @objc private func backTapped() {
        goBack()
    }
}

// MARK: - 列表

extension SettingsPanelView: UITableViewDataSource, UITableViewDelegate {

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows.count
    }

    public func tableView(_ tableView: UITableView,
                          cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.rowIdentifier, for: indexPath)
        guard rows.indices.contains(indexPath.row) else { return cell }
        let row = rows[indexPath.row]
        cell.textLabel?.text = row.title
        cell.textLabel?.font = .systemFont(ofSize: 15)
        cell.textLabel?.textColor = theme.keyText
        cell.detailTextLabel?.text = row.detail
        cell.detailTextLabel?.font = .systemFont(ofSize: 14)
        cell.detailTextLabel?.textColor = theme.commentText
        cell.accessoryType = row.showsArrow ? .disclosureIndicator : .none
        cell.backgroundColor = theme.keyBackground
        cell.accessibilityIdentifier = row.identifier
        cell.accessibilityLabel = row.detail.isEmpty ? row.title : "\(row.title)，\(row.detail)"
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard rows.indices.contains(indexPath.row) else { return }
        rows[indexPath.row].action()
    }
}

// MARK: - 选择页

extension SettingsPanelView: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    public func collectionView(_ collectionView: UICollectionView,
                               numberOfItemsInSection section: Int) -> Int {
        choices.count
    }

    public func collectionView(_ collectionView: UICollectionView,
                               cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: Self.choiceIdentifier, for: indexPath)
        guard let choiceCell = cell as? SymbolCell,
              case let .picker(target) = page,
              choices.indices.contains(indexPath.item) else { return cell }
        let choice = choices[indexPath.item]
        choiceCell.configure(text: choice.label,
                             identifier: choice.identifier,
                             isSelected: choice == currentChoice(for: target),
                             theme: theme)
        return choiceCell
    }

    public func collectionView(_ collectionView: UICollectionView,
                               layout collectionViewLayout: UICollectionViewLayout,
                               sizeForItemAt indexPath: IndexPath) -> CGSize {
        guard choices.indices.contains(indexPath.item) else { return CGSize(width: 46, height: 36) }
        let font = UIFont.systemFont(ofSize: 18, weight: .regular)
        let measured = (choices[indexPath.item].label as NSString).size(withAttributes: [.font: font]).width
        return CGSize(width: min(max(46, ceil(measured) + 22), 148), height: 36)
    }

    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard case let .picker(target) = page, choices.indices.contains(indexPath.item) else { return }
        pick(choices[indexPath.item], for: target)
    }
}

/// 左标题右内容的设置行。
@MainActor
final class SettingsRowCell: UITableViewCell {

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .value1, reuseIdentifier: reuseIdentifier)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SettingsRowCell 只支持代码构建")
    }
}
