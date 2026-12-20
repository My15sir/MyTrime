// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 工具栏：无组字时占据 44pt 候选栏位置。
///
/// 按钮顺序、标题与 `中/En` 状态完全来自 `ToolbarModel`（MyTrimeCore，Linux 可测）。
@MainActor
public final class ToolbarView: UIView {

    public var onAction: (@MainActor (ToolbarAction) -> Void)?

    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }

    private var model = ToolbarModel(isAsciiMode: false,
                                     schemaShortName: SchemaCycle.fallbackShortName)
    private var buttons: [UIButton] = []
    private let stack = UIStackView()

    public init(theme: KeyboardTheme) {
        self.theme = theme
        super.init(frame: .zero)

        stack.axis = .horizontal
        stack.alignment = .fill
        stack.distribution = .fillEqually
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ])

        for (index, item) in model.items.enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            button.accessibilityIdentifier = item.identifier
            button.isAccessibilityElement = true
            button.accessibilityTraits = .button
            button.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.7
            button.layer.cornerRadius = 5
            button.layer.masksToBounds = true
            button.addTarget(self, action: #selector(handleTap(_:)), for: .touchUpInside)
            stack.addArrangedSubview(button)
            buttons.append(button)
        }
        applyTheme()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("ToolbarView 只支持代码构建")
    }

    public func update(model: ToolbarModel) {
        self.model = model
        applyModel()
    }

    private func applyModel() {
        let items = model.items
        for (index, item) in items.enumerated() where buttons.indices.contains(index) {
            let button = buttons[index]
            button.accessibilityIdentifier = item.identifier
            button.accessibilityLabel = item.title
            button.accessibilityValue = {
                switch item.action {
                case .toggleMode: return model.isAsciiMode ? "En" : "中"
                case .switchSchema: return item.title
                case .symbols, .dismiss: return nil
                }
            }()
        }
        applyTheme()
    }

    private func applyTheme() {
        backgroundColor = theme.candidateBarBackground
        let items = model.items
        for (index, button) in buttons.enumerated() where items.indices.contains(index) {
            let item = items[index]
            button.setTitle(item.title, for: .normal)
            let activeMode = item.action == .toggleMode && model.isAsciiMode
            button.backgroundColor = activeMode ? theme.onKeyBackground : theme.offKeyBackground
            button.setTitleColor(activeMode ? theme.onKeyText : theme.keyText, for: .normal)
        }
    }

    @objc private func handleTap(_ sender: UIButton) {
        let items = model.items
        guard items.indices.contains(sender.tag) else { return }
        onAction?(items[sender.tag].action)
    }
}
