// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 剪贴板 / 常用语双标签面板。
///
/// - 剪贴板页：展示本进程采集的历史记录（未开“允许完全访问”时展示引导文案，不读系统剪贴板）；
///   支持点击上屏、左滑「置顶/取消置顶」「收藏」「删除」、顶栏「清空」二次确认（3 秒自动复原，只清非置顶）。
/// - 常用语页：不依赖完全访问，始终可用；支持点击上屏、左滑「置顶/取消置顶」「删除」、
///   顶栏「排序」拖动调序、顶栏「+」从系统剪贴板按行导入。
@MainActor
public final class ClipboardPanelView: UIView {

    public enum Tab: Int {
        case clipboard = 0
        case phrases = 1
    }

    public var onInsert: (@MainActor (String) -> Void)?
    public var onBack: (@MainActor () -> Void)?

    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }

    public var hasFullAccess: Bool {
        didSet {
            if hasFullAccess != oldValue {
                refreshContent()
            }
        }
    }

    private let history: ClipboardHistory
    private let phrases: PhraseStore
    private let pasteboard: PasteboardReading?

    private var activeTab: Tab = .clipboard
    private var isConfirmingClear = false
    private var clearConfirmTask: Task<Void, Never>?
    private var toastHideTask: Task<Void, Never>?

    private let topBar = UIView()
    private let backButton = UIButton(type: .system)
    private let tabContainer = UIView()
    private let clipboardTabButton = UIButton(type: .system)
    private let phrasesTabButton = UIButton(type: .system)
    private let clearButton = UIButton(type: .system)
    private let confirmClearButton = UIButton(type: .system)
    private let reorderButton = UIButton(type: .system)
    private let addPhraseButton = UIButton(type: .system)

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let noAccessLabel = UILabel()
    private let emptyLabel = UILabel()
    private let toastLabel = UILabel()

    private static let cellIdentifier = "clipboardPanelCell"
    private static let topHeight: CGFloat = 40
    private static let rowHeight: CGFloat = 48

    public init(history: ClipboardHistory,
                phrases: PhraseStore,
                hasFullAccess: Bool,
                theme: KeyboardTheme,
                pasteboard: PasteboardReading? = nil) {
        self.history = history
        self.phrases = phrases
        self.hasFullAccess = hasFullAccess
        self.theme = theme
        self.pasteboard = pasteboard ?? SystemPasteboard.shared
        super.init(frame: .zero)

        configureTopBar()
        configureBody()
        applyTheme()
        refreshContent()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("ClipboardPanelView 只支持代码构建")
    }

    deinit {
        clearConfirmTask?.cancel()
        toastHideTask?.cancel()
    }

    public func reloadData() {
        refreshContent()
    }

    // MARK: - 视图搭建

    private func configureTopBar() {
        addSubview(topBar)

        let backConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        backButton.setImage(UIImage(systemName: "chevron.left", withConfiguration: backConfig), for: .normal)
        backButton.accessibilityIdentifier = "clip.back"
        backButton.accessibilityLabel = "返回键盘"
        backButton.layer.cornerRadius = 5
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        topBar.addSubview(backButton)

        tabContainer.layer.cornerRadius = 6
        tabContainer.clipsToBounds = true
        tabContainer.isAccessibilityElement = false
        topBar.addSubview(tabContainer)

        clipboardTabButton.setTitle("剪贴板", for: .normal)
        clipboardTabButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        clipboardTabButton.accessibilityIdentifier = "clip.tab.clipboard"
        clipboardTabButton.accessibilityLabel = "剪贴板"
        clipboardTabButton.layer.cornerRadius = 5
        clipboardTabButton.addTarget(self, action: #selector(selectClipboardTab), for: .touchUpInside)
        tabContainer.addSubview(clipboardTabButton)

        phrasesTabButton.setTitle("常用语", for: .normal)
        phrasesTabButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        phrasesTabButton.accessibilityIdentifier = "clip.tab.phrases"
        phrasesTabButton.accessibilityLabel = "常用语"
        phrasesTabButton.layer.cornerRadius = 5
        phrasesTabButton.addTarget(self, action: #selector(selectPhrasesTab), for: .touchUpInside)
        tabContainer.addSubview(phrasesTabButton)

        clearButton.setTitle("清空", for: .normal)
        clearButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        clearButton.accessibilityIdentifier = "clip.clear"
        clearButton.accessibilityLabel = "清空"
        clearButton.layer.cornerRadius = 5
        clearButton.addTarget(self, action: #selector(clearTapped), for: .touchUpInside)
        topBar.addSubview(clearButton)

        confirmClearButton.setTitle("确认清空", for: .normal)
        confirmClearButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        confirmClearButton.accessibilityIdentifier = "clip.confirmClear"
        confirmClearButton.accessibilityLabel = "确认清空"
        confirmClearButton.layer.cornerRadius = 5
        confirmClearButton.isHidden = true
        confirmClearButton.addTarget(self, action: #selector(confirmClearTapped), for: .touchUpInside)
        topBar.addSubview(confirmClearButton)

        reorderButton.setTitle("排序", for: .normal)
        reorderButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        reorderButton.accessibilityIdentifier = "phrase.reorder"
        reorderButton.accessibilityLabel = "排序"
        reorderButton.layer.cornerRadius = 5
        reorderButton.isHidden = true
        reorderButton.addTarget(self, action: #selector(reorderTapped), for: .touchUpInside)
        topBar.addSubview(reorderButton)

        addPhraseButton.setTitle("+", for: .normal)
        addPhraseButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .medium)
        addPhraseButton.accessibilityIdentifier = "phrase.add"
        addPhraseButton.accessibilityLabel = "导入常用语"
        addPhraseButton.layer.cornerRadius = 5
        addPhraseButton.isHidden = true
        addPhraseButton.addTarget(self, action: #selector(addPhraseTapped), for: .touchUpInside)
        topBar.addSubview(addPhraseButton)
    }

    private func configureBody() {
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .singleLine
        tableView.rowHeight = Self.rowHeight
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: Self.cellIdentifier)
        tableView.accessibilityIdentifier = "clip.list"
        addSubview(tableView)

        noAccessLabel.text = "开启‘允许完全访问’后才能读取剪贴板：设置 › 通用 › 键盘 › 键盘 › MyTrime"
        noAccessLabel.textAlignment = .center
        noAccessLabel.numberOfLines = 0
        noAccessLabel.font = .systemFont(ofSize: 14)
        noAccessLabel.accessibilityIdentifier = "clip.noAccess"
        noAccessLabel.isHidden = true
        addSubview(noAccessLabel)

        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.isHidden = true
        addSubview(emptyLabel)

        toastLabel.textAlignment = .center
        toastLabel.numberOfLines = 0
        toastLabel.font = .systemFont(ofSize: 12, weight: .medium)
        toastLabel.layer.cornerRadius = 8
        toastLabel.layer.masksToBounds = true
        toastLabel.accessibilityIdentifier = "clip.toast"
        toastLabel.isUserInteractionEnabled = false
        toastLabel.isHidden = true
        addSubview(toastLabel)
    }

    // MARK: - 外观与布局

    private func applyTheme() {
        backgroundColor = theme.keyboardBackground
        topBar.backgroundColor = theme.candidateBarBackground
        tableView.backgroundColor = theme.keyboardBackground
        tableView.separatorColor = theme.commentText.withAlphaComponent(0.3)

        backButton.backgroundColor = theme.offKeyBackground
        backButton.tintColor = theme.offKeyText

        tabContainer.backgroundColor = theme.offKeyBackground
        updateTabAppearance()

        clearButton.backgroundColor = theme.offKeyBackground
        clearButton.setTitleColor(theme.offKeyText, for: .normal)
        confirmClearButton.backgroundColor = theme.onKeyBackground
        confirmClearButton.setTitleColor(theme.onKeyText, for: .normal)

        reorderButton.backgroundColor = tableView.isEditing ? theme.onKeyBackground : theme.offKeyBackground
        reorderButton.setTitleColor(tableView.isEditing ? theme.onKeyText : theme.offKeyText, for: .normal)
        addPhraseButton.backgroundColor = theme.offKeyBackground
        addPhraseButton.setTitleColor(theme.offKeyText, for: .normal)

        noAccessLabel.textColor = theme.commentText
        emptyLabel.textColor = theme.commentText
        toastLabel.backgroundColor = theme.onKeyBackground
        toastLabel.textColor = theme.onKeyText

        tableView.reloadData()
    }

    private func updateTabAppearance() {
        let isClipboard = activeTab == .clipboard
        clipboardTabButton.backgroundColor = isClipboard ? theme.keyBackground : .clear
        clipboardTabButton.setTitleColor(isClipboard ? theme.keyText : theme.offKeyText, for: .normal)
        clipboardTabButton.accessibilityTraits = isClipboard ? [.button, .selected] : .button

        phrasesTabButton.backgroundColor = isClipboard ? .clear : theme.keyBackground
        phrasesTabButton.setTitleColor(isClipboard ? theme.offKeyText : theme.keyText, for: .normal)
        phrasesTabButton.accessibilityTraits = isClipboard ? .button : [.button, .selected]
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let height = bounds.height
        let topH = Self.topHeight
        let buttonH = topH - 10
        let buttonY: CGFloat = 5

        topBar.frame = CGRect(x: 0, y: 0, width: width, height: topH)
        backButton.frame = CGRect(x: 6, y: buttonY, width: 36, height: buttonH)

        let clearW: CGFloat = 50
        let confirmW: CGFloat = 76
        clearButton.frame = CGRect(x: width - 6 - clearW, y: buttonY, width: clearW, height: buttonH)
        confirmClearButton.frame = CGRect(x: width - 6 - confirmW, y: buttonY, width: confirmW, height: buttonH)

        let addW: CGFloat = 34
        let reorderW: CGFloat = 48
        addPhraseButton.frame = CGRect(x: width - 6 - addW, y: buttonY, width: addW, height: buttonH)
        reorderButton.frame = CGRect(x: width - 6 - addW - 4 - reorderW, y: buttonY, width: reorderW, height: buttonH)

        let trailingReserved: CGFloat
        if activeTab == .clipboard {
            trailingReserved = (isConfirmingClear ? confirmW : clearW) + 12
        } else {
            trailingReserved = addW + 4 + reorderW + 12
        }
        let leadingEnd: CGFloat = 48
        let availableCenter = max(0, width - leadingEnd - trailingReserved)
        let tabW = min(152, availableCenter)
        let tabX = leadingEnd + max(0, (availableCenter - tabW) / 2)
        tabContainer.frame = CGRect(x: tabX, y: buttonY, width: tabW, height: buttonH)

        let innerPad: CGFloat = 2
        let halfW = max(0, (tabW - innerPad * 2) / 2)
        let innerH = max(0, buttonH - innerPad * 2)
        clipboardTabButton.frame = CGRect(x: innerPad, y: innerPad, width: halfW, height: innerH)
        phrasesTabButton.frame = CGRect(x: innerPad + halfW, y: innerPad, width: halfW, height: innerH)

        let bodyFrame = CGRect(x: 0, y: topH, width: width, height: max(0, height - topH))
        tableView.frame = bodyFrame

        let messageFrame = CGRect(x: 20,
                                  y: topH + 16,
                                  width: max(0, width - 40),
                                  height: max(0, height - topH - 32))
        noAccessLabel.frame = messageFrame
        emptyLabel.frame = messageFrame

        let toastW = max(0, width - 32)
        let toastH: CGFloat = 34
        toastLabel.frame = CGRect(x: 16, y: max(topH + 4, height - toastH - 8), width: toastW, height: toastH)
    }

    // MARK: - 状态刷新

    private func refreshContent() {
        updateTabAppearance()

        switch activeTab {
        case .clipboard:
            if tableView.isEditing {
                tableView.setEditing(false, animated: false)
            }
            reorderButton.isHidden = true
            addPhraseButton.isHidden = true

            if !hasFullAccess {
                clearButton.isHidden = true
                confirmClearButton.isHidden = true
                tableView.isHidden = true
                emptyLabel.isHidden = true
                noAccessLabel.isHidden = false
            } else {
                noAccessLabel.isHidden = true
                clearButton.isHidden = isConfirmingClear
                confirmClearButton.isHidden = !isConfirmingClear
                let isEmpty = history.entries.isEmpty
                tableView.isHidden = isEmpty
                emptyLabel.isHidden = !isEmpty
                emptyLabel.accessibilityIdentifier = "clip.empty"
                emptyLabel.text = "暂无剪贴板记录"
            }

        case .phrases:
            resetClearConfirm()
            clearButton.isHidden = true
            confirmClearButton.isHidden = true
            noAccessLabel.isHidden = true
            reorderButton.isHidden = false
            addPhraseButton.isHidden = false
            updateReorderButtonTitle()

            let isEmpty = phrases.phrases.isEmpty
            tableView.isHidden = isEmpty
            emptyLabel.isHidden = !isEmpty
            emptyLabel.accessibilityIdentifier = "phrase.empty"
            emptyLabel.text = "暂无常用语：在剪贴板页左滑‘收藏’或点 + 从剪贴板导入"
        }

        tableView.reloadData()
        setNeedsLayout()
    }

    private func updateReorderButtonTitle() {
        let editing = tableView.isEditing
        let title = editing ? "完成" : "排序"
        reorderButton.setTitle(title, for: .normal)
        reorderButton.accessibilityLabel = title
        reorderButton.backgroundColor = editing ? theme.onKeyBackground : theme.offKeyBackground
        reorderButton.setTitleColor(editing ? theme.onKeyText : theme.offKeyText, for: .normal)
    }

    private func resetClearConfirm() {
        clearConfirmTask?.cancel()
        clearConfirmTask = nil
        isConfirmingClear = false
    }

    private func showToast(_ message: String) {
        toastHideTask?.cancel()
        toastLabel.text = "  \(message)  "
        toastLabel.accessibilityLabel = message
        toastLabel.isHidden = false
        bringSubviewToFront(toastLabel)
        toastHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            self?.toastLabel.isHidden = true
        }
    }

    // MARK: - 动作

    @objc private func backTapped() {
        onBack?()
    }

    @objc private func selectClipboardTab() {
        guard activeTab != .clipboard else { return }
        activeTab = .clipboard
        refreshContent()
    }

    @objc private func selectPhrasesTab() {
        guard activeTab != .phrases else { return }
        activeTab = .phrases
        refreshContent()
    }

    @objc private func clearTapped() {
        isConfirmingClear = true
        refreshContent()
        clearConfirmTask?.cancel()
        clearConfirmTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.isConfirmingClear = false
            self?.refreshContent()
        }
    }

    @objc private func confirmClearTapped() {
        history.clearUnpinned()
        resetClearConfirm()
        refreshContent()
    }

    @objc private func reorderTapped() {
        guard activeTab == .phrases else { return }
        tableView.setEditing(!tableView.isEditing, animated: true)
        updateReorderButtonTitle()
    }

    @objc private func addPhraseTapped() {
        guard hasFullAccess,
              let pasteboard,
              pasteboard.hasStrings,
              ClipboardHistory.shouldRecord(types: pasteboard.types),
              let text = pasteboard.string,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showToast("先复制文字并开启‘允许完全访问’，再点 + 导入；也可在剪贴板页左滑‘收藏’")
            return
        }
        let added = phrases.addLines(text)
        refreshContent()
        showToast("已从剪贴板导入 \(added) 条")
    }
}

// MARK: - Table

extension ClipboardPanelView: UITableViewDataSource, UITableViewDelegate {

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch activeTab {
        case .clipboard:
            return hasFullAccess ? history.entries.count : 0
        case .phrases:
            return phrases.phrases.count
        }
    }

    public func tableView(_ tableView: UITableView,
                          cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.cellIdentifier,
                                                 for: indexPath)
        let text: String
        let isPinned: Bool
        switch activeTab {
        case .clipboard:
            guard history.entries.indices.contains(indexPath.row) else { return cell }
            let entry = history.entries[indexPath.row]
            text = entry.text
            isPinned = entry.isPinned
        case .phrases:
            guard phrases.phrases.indices.contains(indexPath.row) else { return cell }
            let phrase = phrases.phrases[indexPath.row]
            text = phrase.text
            isPinned = phrase.isPinned
        }

        cell.textLabel?.text = text
        cell.textLabel?.font = .systemFont(ofSize: 14)
        cell.textLabel?.numberOfLines = 2
        cell.textLabel?.lineBreakMode = .byTruncatingTail
        cell.textLabel?.textColor = theme.keyText

        if isPinned {
            let pinConfig = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            cell.imageView?.image = UIImage(systemName: "pin.fill", withConfiguration: pinConfig)
            cell.imageView?.tintColor = theme.hilitedCandidateText
        } else {
            cell.imageView?.image = nil
        }

        cell.backgroundColor = theme.keyBackground
        cell.contentView.backgroundColor = .clear
        cell.accessibilityIdentifier = "clip.item.\(indexPath.row)"
        cell.accessibilityLabel = text
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        switch activeTab {
        case .clipboard:
            guard history.entries.indices.contains(indexPath.row) else { return }
            onInsert?(history.entries[indexPath.row].text)
        case .phrases:
            guard phrases.phrases.indices.contains(indexPath.row) else { return }
            onInsert?(phrases.phrases[indexPath.row].text)
        }
    }

    public func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        activeTab == .phrases
    }

    public func tableView(_ tableView: UITableView,
                          moveRowAt sourceIndexPath: IndexPath,
                          to destinationIndexPath: IndexPath) {
        guard activeTab == .phrases,
              phrases.phrases.indices.contains(sourceIndexPath.row) else { return }
        let id = phrases.phrases[sourceIndexPath.row].id
        phrases.move(id: id, to: destinationIndexPath.row)
        tableView.reloadData()
    }

    public func tableView(_ tableView: UITableView,
                          editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        .none
    }

    public func tableView(_ tableView: UITableView,
                          shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool {
        false
    }

    public func tableView(_ tableView: UITableView,
                          trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath)
        -> UISwipeActionsConfiguration? {
        switch activeTab {
        case .clipboard:
            guard history.entries.indices.contains(indexPath.row) else { return nil }
            let entry = history.entries[indexPath.row]

            let deleteAction = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, completion in
                self?.history.delete(id: entry.id)
                self?.refreshContent()
                completion(true)
            }

            let favoriteAction = UIContextualAction(style: .normal, title: "收藏") { [weak self] _, _, completion in
                guard let self else {
                    completion(false)
                    return
                }
                let added = self.phrases.add(entry.text)
                self.showToast(added ? "已收藏到常用语" : "常用语中已存在")
                completion(true)
            }
            favoriteAction.backgroundColor = .systemBlue

            let pinTitle = entry.isPinned ? "取消置顶" : "置顶"
            let pinAction = UIContextualAction(style: .normal, title: pinTitle) { [weak self] _, _, completion in
                guard let self,
                      let currentIndex = self.history.entries.firstIndex(where: { $0.id == entry.id }) else {
                    completion(false)
                    return
                }
                self.history.togglePinned(at: currentIndex)
                self.refreshContent()
                completion(true)
            }
            pinAction.backgroundColor = .systemOrange

            let configuration = UISwipeActionsConfiguration(actions: [deleteAction, favoriteAction, pinAction])
            configuration.performsFirstActionWithFullSwipe = false
            return configuration

        case .phrases:
            guard phrases.phrases.indices.contains(indexPath.row) else { return nil }
            let phrase = phrases.phrases[indexPath.row]

            let deleteAction = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, completion in
                self?.phrases.delete(id: phrase.id)
                self?.refreshContent()
                completion(true)
            }

            let pinTitle = phrase.isPinned ? "取消置顶" : "置顶"
            let pinAction = UIContextualAction(style: .normal, title: pinTitle) { [weak self] _, _, completion in
                self?.phrases.setPinned(!phrase.isPinned, id: phrase.id)
                self?.refreshContent()
                completion(true)
            }
            pinAction.backgroundColor = .systemOrange

            let configuration = UISwipeActionsConfiguration(actions: [deleteAction, pinAction])
            configuration.performsFirstActionWithFullSwipe = false
            return configuration
        }
    }
}
