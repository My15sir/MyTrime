// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 符号或表情面板：顶部横向 Tab，中间自适应网格，底部返回与删除。
///
/// 按 `category` 仅展示符号或表情两类之一，互不混入对方的 Tab；
/// 数据来自 `gen-symbol-panels.py` 生成的 `symbol_panels.json`，
/// 历史 Tab 使用各自独立的运行时 `SymbolHistory`（符号「常用」空历史时补默认常用符号）。
@MainActor
public final class SymbolPanelView: UIView {

    public let category: SymbolPanelCategory

    public var onBack: (@MainActor () -> Void)?
    public var onDelete: (@MainActor () -> Void)?
    public var onSelectItem: (@MainActor (SymbolItem, SymbolPanel) -> Void)?
    public var onHistoryChanged: (@MainActor (SymbolHistory) -> Void)?

    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }

    private let store: SymbolPanelStore?
    private var history: SymbolHistory
    private let historyDefaults: UserDefaults?
    private var activeTabIndex: Int = 0

    private let tabScrollView = UIScrollView()
    private let tabStack = UIStackView()
    private var tabButtons: [UIButton] = []
    private let collectionView: UICollectionView
    private let bottomBar = UIView()
    private let backButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    private let emptyLabel = UILabel()

    private static let cellIdentifier = "symbol"
    private static let tabHeight: CGFloat = 36
    private static let bottomHeight: CGFloat = 38

    private var identifierPrefix: String {
        category == .emoji ? "emoji" : "symbols"
    }

    private var historyDefaultsKey: String {
        category == .emoji ? SymbolHistory.emojiDefaultsKey : SymbolHistory.defaultsKey
    }

    public init(store: SymbolPanelStore?,
                category: SymbolPanelCategory = .symbols,
                history: SymbolHistory,
                historyDefaults: UserDefaults?,
                theme: KeyboardTheme,
                initialTab: Int = 0) {
        self.store = store
        self.category = category
        self.history = history
        self.historyDefaults = historyDefaults
        self.theme = theme

        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumInteritemSpacing = 6
        layout.minimumLineSpacing = 6
        layout.sectionInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)

        tabScrollView.showsHorizontalScrollIndicator = false
        tabScrollView.alwaysBounceHorizontal = true
        addSubview(tabScrollView)

        tabStack.axis = .horizontal
        tabStack.alignment = .fill
        tabStack.spacing = 6
        tabStack.translatesAutoresizingMaskIntoConstraints = false
        tabScrollView.addSubview(tabStack)
        NSLayoutConstraint.activate([
            tabStack.leadingAnchor.constraint(equalTo: tabScrollView.contentLayoutGuide.leadingAnchor, constant: 8),
            tabStack.trailingAnchor.constraint(equalTo: tabScrollView.contentLayoutGuide.trailingAnchor, constant: -8),
            tabStack.topAnchor.constraint(equalTo: tabScrollView.contentLayoutGuide.topAnchor, constant: 2),
            tabStack.bottomAnchor.constraint(equalTo: tabScrollView.contentLayoutGuide.bottomAnchor, constant: -2),
            tabStack.heightAnchor.constraint(equalTo: tabScrollView.frameLayoutGuide.heightAnchor, constant: -4),
        ])

        collectionView.backgroundColor = .clear
        collectionView.showsVerticalScrollIndicator = true
        collectionView.alwaysBounceVertical = true
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(SymbolCell.self,
                                forCellWithReuseIdentifier: Self.cellIdentifier)
        addSubview(collectionView)

        addSubview(bottomBar)
        backButton.setTitle("返回键盘", for: .normal)
        backButton.accessibilityIdentifier = "\(identifierPrefix).back"
        backButton.accessibilityLabel = "返回键盘"
        backButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        backButton.layer.cornerRadius = 5
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        bottomBar.addSubview(backButton)

        deleteButton.setTitle("⌫", for: .normal)
        deleteButton.accessibilityIdentifier = "\(identifierPrefix).backspace"
        deleteButton.accessibilityLabel = "删除"
        deleteButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .regular)
        deleteButton.layer.cornerRadius = 5
        deleteButton.addTarget(self, action: #selector(deleteTapped), for: .touchUpInside)
        bottomBar.addSubview(deleteButton)

        emptyLabel.text = category == .emoji ? "表情数据缺失" : "符号数据缺失"
        emptyLabel.textAlignment = .center
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.isHidden = true
        addSubview(emptyLabel)

        rebuildTabs()
        applyTheme()
        if !panels.isEmpty {
            selectTab(index: initialTab, reload: true)
        } else {
            updateEmptyState()
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("SymbolPanelView 只支持代码构建")
    }

    // MARK: - 数据

    private var panels: [SymbolPanel] {
        store?.panels(in: category) ?? []
    }

    private var currentPanel: SymbolPanel? {
        guard panels.indices.contains(activeTabIndex) else { return nil }
        return panels[activeTabIndex]
    }

    private var currentItems: [SymbolItem] {
        guard let panel = currentPanel else { return [] }
        switch panel.type {
        case .history:
            let entries = category == .symbols ? history.displayItems : history.items
            return entries.map { SymbolItem(label: $0, text: $0) }
        default:
            return panel.items
        }
    }

    public func reloadHistory() {
        if currentPanel?.type == .history {
            collectionView.reloadData()
            updateEmptyState()
        }
    }

    private func rebuildTabs() {
        tabButtons.forEach { $0.removeFromSuperview() }
        tabButtons.removeAll()
        for (index, panel) in panels.enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            button.setTitle(panel.name, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.7
            button.accessibilityIdentifier = "\(identifierPrefix).tab.\(index)"
            button.accessibilityLabel = panel.name
            button.layer.cornerRadius = 5
            button.layer.masksToBounds = true
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 50).isActive = true
            button.addTarget(self, action: #selector(tabTapped(_:)), for: .touchUpInside)
            tabStack.addArrangedSubview(button)
            tabButtons.append(button)
        }
    }

    private func selectTab(index: Int, reload: Bool) {
        guard panels.indices.contains(index) else { return }
        activeTabIndex = index
        if reload {
            collectionView.reloadData()
            updateEmptyState()
            collectionView.setContentOffset(.zero, animated: false)
        }
        applyTheme()
    }

    private func updateEmptyState() {
        let isEmpty = currentItems.isEmpty
        collectionView.isHidden = isEmpty
        emptyLabel.isHidden = !isEmpty
        if currentPanel?.type == .history && isEmpty {
            emptyLabel.text = category == .emoji ? "暂无最近表情" : "暂无常用符号"
        } else {
            emptyLabel.text = category == .emoji ? "表情数据缺失" : "符号数据缺失"
        }
    }

    // MARK: - 外观与布局

    private func applyTheme() {
        backgroundColor = theme.keyboardBackground
        tabScrollView.backgroundColor = theme.candidateBarBackground
        collectionView.backgroundColor = theme.keyboardBackground
        bottomBar.backgroundColor = theme.candidateBarBackground
        emptyLabel.textColor = theme.commentText

        for (index, button) in tabButtons.enumerated() {
            let selected = index == activeTabIndex
            button.backgroundColor = selected ? theme.onKeyBackground : theme.offKeyBackground
            button.setTitleColor(selected ? theme.onKeyText : theme.keyText, for: .normal)
        }
        backButton.backgroundColor = theme.offKeyBackground
        backButton.setTitleColor(theme.offKeyText, for: .normal)
        deleteButton.backgroundColor = theme.offKeyBackground
        deleteButton.setTitleColor(theme.offKeyText, for: .normal)
        collectionView.reloadData()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let height = bounds.height
        tabScrollView.frame = CGRect(x: 0, y: 0, width: width, height: Self.tabHeight)
        bottomBar.frame = CGRect(x: 0, y: max(0, height - Self.bottomHeight), width: width, height: Self.bottomHeight)
        collectionView.frame = CGRect(x: 0,
                                      y: Self.tabHeight,
                                      width: width,
                                      height: max(0, height - Self.tabHeight - Self.bottomHeight))
        emptyLabel.frame = collectionView.frame.insetBy(dx: 12, dy: 12)
        deleteButton.frame = CGRect(x: 8, y: 4, width: 56, height: Self.bottomHeight - 8)
        backButton.frame = CGRect(x: 72, y: 4, width: 94, height: Self.bottomHeight - 8)
    }

    // MARK: - 动作

    @objc private func tabTapped(_ sender: UIButton) {
        selectTab(index: sender.tag, reload: true)
    }

    @objc private func backTapped() {
        onBack?()
    }

    @objc private func deleteTapped() {
        onDelete?()
    }
}

// MARK: - Collection

extension SymbolPanelView: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    public func collectionView(_ collectionView: UICollectionView,
                               numberOfItemsInSection section: Int) -> Int {
        currentItems.count
    }

    public func collectionView(_ collectionView: UICollectionView,
                               cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: Self.cellIdentifier,
                                                     for: indexPath)
        guard let symbolCell = cell as? SymbolCell,
              currentItems.indices.contains(indexPath.item)
        else {
            return cell
        }
        symbolCell.configure(item: currentItems[indexPath.item],
                             identifierPrefix: identifierPrefix,
                             tabIndex: activeTabIndex,
                             itemIndex: indexPath.item,
                             theme: theme)
        return symbolCell
    }

    public func collectionView(_ collectionView: UICollectionView,
                               layout collectionViewLayout: UICollectionViewLayout,
                               sizeForItemAt indexPath: IndexPath) -> CGSize {
        guard currentItems.indices.contains(indexPath.item) else {
            return CGSize(width: 48, height: 36)
        }
        let label = currentItems[indexPath.item].label
        let font = UIFont.systemFont(ofSize: 18, weight: .regular)
        let measured = (label as NSString).size(withAttributes: [.font: font]).width
        let width = min(max(46, ceil(measured) + 22), 148)
        return CGSize(width: width, height: 36)
    }

    public func collectionView(_ collectionView: UICollectionView,
                               didSelectItemAt indexPath: IndexPath) {
        guard let panel = currentPanel,
              currentItems.indices.contains(indexPath.item)
        else { return }
        let item = currentItems[indexPath.item]
        // 与 Android `LiquidWindow` 一致：SYMBOL 不记历史，HISTORY 点选也不重排。
        if panel.type != .symbol && panel.type != .history {
            history.record(item.text)
            history.save(to: historyDefaults, key: historyDefaultsKey)
            onHistoryChanged?(history)
        }
        onSelectItem?(item, panel)
    }
}

/// 单个符号或表情格子：文字自适应宽度，identifier 为 `<prefix>.item.<tab>.<index>`。
@MainActor
final class SymbolCell: UICollectionViewCell {

    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 18, weight: .regular)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.55
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingMiddle
        contentView.addSubview(label)
        contentView.layer.cornerRadius = 5
        contentView.layer.masksToBounds = true
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SymbolCell 只支持代码构建")
    }

    func configure(item: SymbolItem,
                   identifierPrefix: String,
                   tabIndex: Int,
                   itemIndex: Int,
                   theme: KeyboardTheme) {
        configure(text: item.label,
                  identifier: "\(identifierPrefix).item.\(tabIndex).\(itemIndex)",
                  isSelected: false,
                  theme: theme)
    }

    func configure(text: String, identifier: String, isSelected: Bool, theme: KeyboardTheme) {
        label.text = text
        label.textColor = isSelected ? theme.onKeyText : theme.keyText
        contentView.backgroundColor = isSelected ? theme.onKeyBackground : theme.keyBackground
        accessibilityIdentifier = identifier
        accessibilityLabel = text
        accessibilityValue = isSelected ? "已选" : nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds.insetBy(dx: 6, dy: 4)
    }
}
