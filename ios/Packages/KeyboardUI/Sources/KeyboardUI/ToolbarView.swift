// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 工具栏：无组字时占据 44pt 候选栏位置。
///
/// 按钮顺序、标题与 `中/En` 状态完全来自 `ToolbarModel`（MyTrimeCore，Linux 可测）。
/// 左侧两键（中/En、鹤/虎）左对齐，右侧三键（剪贴板、符、收起）右对齐，每键固定 44×32pt，
/// 中间留空供剪贴板快捷条使用。
@MainActor
public final class ToolbarView: UIView {

    public static let buttonWidth: CGFloat = 44
    public static let buttonHeight: CGFloat = 32
    private static let horizontalInset: CGFloat = 6
    private static let buttonSpacing: CGFloat = 6
    private static let leadingCount = 2

    public var onAction: (@MainActor (ToolbarAction) -> Void)?

    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }

    private var model = ToolbarModel(isAsciiMode: false,
                                     schemaShortName: SchemaCycle.fallbackShortName)
    private var buttons: [UIButton] = []

    public init(theme: KeyboardTheme) {
        self.theme = theme
        super.init(frame: .zero)

        for (index, item) in model.items.enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            button.accessibilityIdentifier = item.identifier
            button.accessibilityLabel = item.title
            button.isAccessibilityElement = true
            button.accessibilityTraits = .button
            button.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.7
            button.layer.cornerRadius = 5
            button.layer.masksToBounds = true
            button.addTarget(self, action: #selector(handleTap(_:)), for: .touchUpInside)
            addSubview(button)
            buttons.append(button)
        }
        applyModel()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("ToolbarView 只支持代码构建")
    }

    public func update(model: ToolbarModel) {
        self.model = model
        applyModel()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let y = max(0, (bounds.height - Self.buttonHeight) / 2)
        let leadingCount = min(Self.leadingCount, buttons.count)
        for index in 0..<leadingCount {
            let x = Self.horizontalInset + CGFloat(index) * (Self.buttonWidth + Self.buttonSpacing)
            buttons[index].frame = CGRect(x: x, y: y, width: Self.buttonWidth, height: Self.buttonHeight)
        }
        let trailingCount = buttons.count - leadingCount
        if trailingCount > 0 {
            let trailingWidth = CGFloat(trailingCount) * Self.buttonWidth
                + CGFloat(trailingCount - 1) * Self.buttonSpacing
            let startX = max(Self.horizontalInset, bounds.width - Self.horizontalInset - trailingWidth)
            for offset in 0..<trailingCount {
                let x = startX + CGFloat(offset) * (Self.buttonWidth + Self.buttonSpacing)
                buttons[leadingCount + offset].frame = CGRect(x: x,
                                                              y: y,
                                                              width: Self.buttonWidth,
                                                              height: Self.buttonHeight)
            }
        }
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
                case .clipboard, .symbols, .dismiss: return nil
                }
            }()
        }
        applyTheme()
    }

    private func applyTheme() {
        backgroundColor = theme.candidateBarBackground
        let items = model.items
        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)
        for (index, button) in buttons.enumerated() where items.indices.contains(index) {
            let item = items[index]
            let activeMode = item.action == .toggleMode && model.isAsciiMode
            let foreground = activeMode ? theme.onKeyText : theme.offKeyText
            button.backgroundColor = activeMode ? theme.onKeyBackground : theme.offKeyBackground
            if let symbolName = item.systemImage {
                button.setTitle(nil, for: .normal)
                button.setImage(UIImage(systemName: symbolName, withConfiguration: symbolConfig), for: .normal)
                button.tintColor = foreground
            } else {
                button.setImage(nil, for: .normal)
                button.setTitle(item.title, for: .normal)
                button.setTitleColor(foreground, for: .normal)
            }
        }
    }

    @objc private func handleTap(_ sender: UIButton) {
        let items = model.items
        guard items.indices.contains(sender.tag) else { return }
        onAction?(items[sender.tag].action)
    }
}
