// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 剪贴板历史面板：列表点击上屏、左滑/长按删除、全部删除二次确认。
@MainActor
public final class ClipboardView: UIView {

    public var onInsert: (@MainActor (String) -> Void)?
    public var onBack: (@MainActor () -> Void)?

    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }

    private let history: ClipboardHistory
    private let hasFullAccess: Bool

    private let topBar = UIView()
    private let backButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let clearAllButton = UIButton(type: .system)
    private let confirmClearButton = UIButton(type: .system)
    private let noAccessLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .plain)

    private static let cellIdentifier = "clipboardCell"
    private static let topHeight: CGFloat = 40

    public init(history: ClipboardHistory, hasFullAccess: Bool, theme: KeyboardTheme) {
        self.history = history
        self.hasFullAccess = hasFullAccess
        self.theme = theme
        super.init(frame: .zero)

        addSubview(topBar)

        backButton.setTitle("返回键盘", for: .normal)
        backButton.accessibilityIdentifier = "clipboard.back"
        backButton.accessibilityLabel = "返回键盘"
        backButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        backButton.layer.cornerRadius = 5
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        topBar.addSubview(backButton)

        titleLabel.text = "剪贴板"
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        topBar.addSubview(titleLabel)

        clearAllButton.setTitle("全部删除", for: .normal)
        clearAllButton.accessibilityIdentifier = "clipboard.clearAll"
        clearAllButton.accessibilityLabel = "全部删除"
        clearAllButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        clearAllButton.layer.cornerRadius = 5
        clearAllButton.addTarget(self, action: #selector(clearAllTapped), for: .touchUpInside)
        topBar.addSubview(clearAllButton)

        confirmClearButton.setTitle("确认全部删除", for: .normal)
        confirmClearButton.accessibilityIdentifier = "clipboard.confirmClear"
        confirmClearButton.accessibilityLabel = "确认全部删除"
        confirmClearButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        confirmClearButton.layer.cornerRadius = 5
        confirmClearButton.isHidden = true
        confirmClearButton.addTarget(self, action: #selector(confirmClearTapped), for: .touchUpInside)
        topBar.addSubview(confirmClearButton)

        tableView.backgroundColor = .clear
        tableView.separatorStyle = .singleLine
        tableView.rowHeight = 42
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: Self.cellIdentifier)
        tableView.accessibilityIdentifier = "clipboard.list"
        tableView.addGestureRecognizer(UILongPressGestureRecognizer(target: self,
                                                                   action: #selector(handleLongPress(_:))))
        addSubview(tableView)

        noAccessLabel.text = "开启“允许完全访问”后可使用剪贴板历史"
        noAccessLabel.textAlignment = .center
        noAccessLabel.numberOfLines = 2
        noAccessLabel.font = .systemFont(ofSize: 14)
        noAccessLabel.accessibilityIdentifier = "clipboard.noAccess"
        noAccessLabel.isHidden = hasFullAccess
        addSubview(noAccessLabel)

        if !hasFullAccess {
            tableView.isHidden = true
            clearAllButton.isHidden = true
        }
        applyTheme()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("ClipboardView 只支持代码构建")
    }

    public func reloadData() {
        tableView.reloadData()
    }

    // MARK: - 外观与布局

    private func applyTheme() {
        backgroundColor = theme.keyboardBackground
        topBar.backgroundColor = theme.candidateBarBackground
        tableView.backgroundColor = theme.keyboardBackground
        tableView.separatorColor = theme.commentText.withAlphaComponent(0.3)
        titleLabel.textColor = theme.candidateText
        noAccessLabel.textColor = theme.commentText
        backButton.backgroundColor = theme.keyBackground
        backButton.setTitleColor(theme.keyText, for: .normal)
        clearAllButton.backgroundColor = theme.keyBackground
        clearAllButton.setTitleColor(theme.keyText, for: .normal)
        confirmClearButton.backgroundColor = theme.hilitedCandidateBackground
        confirmClearButton.setTitleColor(theme.hilitedCandidateText, for: .normal)
        tableView.reloadData()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let height = bounds.height
        topBar.frame = CGRect(x: 0, y: 0, width: width, height: Self.topHeight)
        backButton.frame = CGRect(x: 6, y: 5, width: 82, height: Self.topHeight - 10)
        clearAllButton.frame = CGRect(x: width - 86, y: 5, width: 80, height: Self.topHeight - 10)
        confirmClearButton.frame = CGRect(x: width - 126, y: 5, width: 120, height: Self.topHeight - 10)
        titleLabel.frame = CGRect(x: 96, y: 0,
                                  width: max(0, width - 96 - 94), height: Self.topHeight)
        tableView.frame = CGRect(x: 0, y: Self.topHeight, width: width,
                                 height: max(0, height - Self.topHeight))
        noAccessLabel.frame = CGRect(x: 16, y: Self.topHeight + 16,
                                     width: max(0, width - 32),
                                     height: max(0, height - Self.topHeight - 32))
    }

    // MARK: - 动作

    @objc private func backTapped() {
        onBack?()
    }

    @objc private func clearAllTapped() {
        clearAllButton.isHidden = true
        confirmClearButton.isHidden = false
        confirmClearButton.accessibilityIdentifier = "clipboard.confirmClear"
    }

    @objc private func confirmClearTapped() {
        history.clearUnpinned()
        confirmClearButton.isHidden = true
        clearAllButton.isHidden = false
        tableView.reloadData()
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let location = gesture.location(in: tableView)
        guard let indexPath = tableView.indexPathForRow(at: location),
              history.entries.indices.contains(indexPath.row)
        else { return }
        history.delete(at: indexPath.row)
        tableView.reloadData()
    }

    private func deleteRow(_ row: Int) {
        guard history.entries.indices.contains(row) else { return }
        history.delete(at: row)
        tableView.reloadData()
    }
}

// MARK: - Table

extension ClipboardView: UITableViewDataSource, UITableViewDelegate {

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        history.entries.count
    }

    public func tableView(_ tableView: UITableView,
                          cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.cellIdentifier,
                                                 for: indexPath)
        guard history.entries.indices.contains(indexPath.row) else { return cell }
        let entry = history.entries[indexPath.row]
        cell.textLabel?.text = entry.text
        cell.textLabel?.font = .systemFont(ofSize: 15)
        cell.textLabel?.textColor = theme.keyText
        cell.backgroundColor = theme.keyBackground
        cell.accessibilityIdentifier = "clipboard.item.\(indexPath.row)"
        cell.accessibilityLabel = entry.text
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard history.entries.indices.contains(indexPath.row) else { return }
        onInsert?(history.entries[indexPath.row].text)
    }

    public func tableView(_ tableView: UITableView,
                          trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath)
        -> UISwipeActionsConfiguration? {
        let action = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, completion in
            self?.deleteRow(indexPath.row)
            completion(true)
        }
        return UISwipeActionsConfiguration(actions: [action])
    }
}
