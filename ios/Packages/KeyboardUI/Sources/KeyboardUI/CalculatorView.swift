// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 计算器面板：显示区 + 上屏/返回 + 4×5 键盘（与 Android `CalculatorUi` 一致）。
///
/// 表达式编辑、求值与错误文本都在 ``CalculatorState``；这里只负责按键与显示。
@MainActor
public final class CalculatorView: UIView {

    public var onCommit: (@MainActor (String) -> Void)?
    public var onBack: (@MainActor () -> Void)?

    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }

    private var state = CalculatorState()

    private let displayLabel = UILabel()
    private let commitButton = UIButton(type: .system)
    private let backButton = UIButton(type: .system)
    private var keyButtons: [UIButton] = []

    /// Android `CalculatorUi` 的 20 键布局（行优先，4 列 × 5 行）。
    private static let keyOrder: [CalculatorKey] = [
        .clear, .backspace, .percent, .divide,
        .seven, .eight, .nine, .times,
        .four, .five, .six, .minus,
        .one, .two, .three, .plus,
        .parentheses, .zero, .decimal, .equals,
    ]

    public init(theme: KeyboardTheme) {
        self.theme = theme
        super.init(frame: .zero)

        displayLabel.text = state.display
        displayLabel.textAlignment = .right
        displayLabel.font = .monospacedSystemFont(ofSize: 22, weight: .regular)
        displayLabel.adjustsFontSizeToFitWidth = true
        displayLabel.minimumScaleFactor = 0.45
        displayLabel.numberOfLines = 1
        displayLabel.lineBreakMode = .byClipping
        displayLabel.isAccessibilityElement = true
        displayLabel.accessibilityIdentifier = "calc.display"
        displayLabel.accessibilityLabel = state.display
        displayLabel.isUserInteractionEnabled = true
        displayLabel.layer.cornerRadius = 5
        displayLabel.layer.masksToBounds = true
        displayLabel.addGestureRecognizer(UITapGestureRecognizer(target: self,
                                                                 action: #selector(displayTapped)))
        displayLabel.addGestureRecognizer(UILongPressGestureRecognizer(target: self,
                                                                       action: #selector(displayLongPressed(_:))))
        addSubview(displayLabel)

        commitButton.setTitle("上屏", for: .normal)
        commitButton.accessibilityIdentifier = "calc.commit"
        commitButton.accessibilityLabel = "上屏"
        commitButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        commitButton.layer.cornerRadius = 5
        commitButton.addTarget(self, action: #selector(commitTapped), for: .touchUpInside)
        addSubview(commitButton)

        backButton.setTitle("返回键盘", for: .normal)
        backButton.accessibilityIdentifier = "calc.back"
        backButton.accessibilityLabel = "返回键盘"
        backButton.titleLabel?.font = .systemFont(ofSize: 11, weight: .medium)
        backButton.titleLabel?.adjustsFontSizeToFitWidth = true
        backButton.titleLabel?.minimumScaleFactor = 0.6
        backButton.layer.cornerRadius = 5
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        addSubview(backButton)

        for (index, key) in Self.keyOrder.enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            button.setTitle(key.title, for: .normal)
            button.accessibilityIdentifier = key.identifier
            button.accessibilityLabel = key.title
            button.titleLabel?.font = .systemFont(ofSize: 18, weight: .regular)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.layer.cornerRadius = 5
            button.layer.masksToBounds = true
            button.addTarget(self, action: #selector(keyTapped(_:)), for: .touchUpInside)
            addSubview(button)
            keyButtons.append(button)
        }
        applyTheme()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("CalculatorView 只支持代码构建")
    }

    private func applyTheme() {
        backgroundColor = theme.keyboardBackground
        displayLabel.backgroundColor = theme.candidateBarBackground
        displayLabel.textColor = theme.candidateText
        commitButton.backgroundColor = theme.offKeyBackground
        commitButton.setTitleColor(theme.offKeyText, for: .normal)
        backButton.backgroundColor = theme.offKeyBackground
        backButton.setTitleColor(theme.offKeyText, for: .normal)
        for button in keyButtons {
            button.backgroundColor = theme.keyBackground
            button.setTitleColor(theme.keyText, for: .normal)
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let height = bounds.height
        let margin: CGFloat = 6
        let rowTop: CGFloat = 6
        let displayHeight: CGFloat = 34
        let backWidth: CGFloat = 58
        let commitWidth: CGFloat = 48
        let gap: CGFloat = 4

        backButton.frame = CGRect(x: width - margin - backWidth, y: rowTop,
                                  width: backWidth, height: displayHeight)
        commitButton.frame = CGRect(x: backButton.frame.minX - gap - commitWidth, y: rowTop,
                                    width: commitWidth, height: displayHeight)
        displayLabel.frame = CGRect(x: margin, y: rowTop,
                                    width: max(0, commitButton.frame.minX - gap - margin),
                                    height: displayHeight)

        let gridTop = rowTop + displayHeight + gap
        let gridHeight = max(0, height - gridTop - margin)
        let columns = 4
        let rows = 5
        let spacing: CGFloat = 4
        let cellWidth = max(0, (width - margin * 2 - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let cellHeight = max(0, (gridHeight - spacing * CGFloat(rows - 1)) / CGFloat(rows))
        for (index, button) in keyButtons.enumerated() {
            let row = index / columns
            let column = index % columns
            let x = margin + CGFloat(column) * (cellWidth + spacing)
            let y = gridTop + CGFloat(row) * (cellHeight + spacing)
            button.frame = CGRect(x: x, y: y, width: cellWidth, height: cellHeight)
        }
    }

    // MARK: - 更新

    private func render() {
        displayLabel.text = state.display
        displayLabel.accessibilityLabel = state.display
    }

    // MARK: - 动作

    @objc private func keyTapped(_ sender: UIButton) {
        guard Self.keyOrder.indices.contains(sender.tag) else { return }
        state.press(Self.keyOrder[sender.tag])
        render()
    }

    @objc private func commitTapped() {
        commitCurrent()
    }

    @objc private func displayTapped() {
        commitCurrent()
    }

    @objc private func displayLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let text = state.longPressCommitText else { return }
        onCommit?(text)
    }

    private func commitCurrent() {
        guard let text = state.commitText else { return }
        onCommit?(text)
    }

    @objc private func backTapped() {
        onBack?()
    }
}
