// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 工具栏：无组字时占据 44pt 候选栏位置。
///
/// 按钮顺序、显隐、标题与 `中/En` 状态完全来自 `ToolbarModel`（MyTrimeCore，Linux 可测）。
/// 默认左侧五键（中/En、粘贴、剪贴板、常用语、符）左对齐，右侧三键（表情、鹤/虎、收起）右对齐，每键固定 36×32pt，
/// 中间留空供剪贴板快捷条使用（375pt 宽时槽位 55pt ≥ 48pt；320pt 宽时八键仍不重叠）。
@MainActor
public final class ToolbarView: UIView {

    public static let buttonWidth: CGFloat = 36
    public static let buttonHeight: CGFloat = 32
    private static let horizontalInset: CGFloat = 4
    private static let buttonSpacing: CGFloat = 3

    public var onAction: (@MainActor (ToolbarAction) -> Void)?
    /// 长按 `中/En`：打开键盘设置。
    public var onOpenSettings: (@MainActor () -> Void)?
    public var onTapClipboardSuggestion: (@MainActor () -> Void)?
    public var onDismissClipboardSuggestion: (@MainActor () -> Void)?

    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }

    private var model = ToolbarModel(isAsciiMode: false,
                                     schemaShortName: SchemaCycle.fallbackShortName)
    private var buttons: [UIButton] = []
    private var suggestionText: String?

    private let suggestionContainer = UIView()
    private let suggestionButton = UIButton(type: .system)
    private let suggestionCloseButton = UIButton(type: .system)

    public init(theme: KeyboardTheme) {
        self.theme = theme
        super.init(frame: .zero)

        rebuildButtons()

        suggestionContainer.layer.cornerRadius = 6
        suggestionContainer.layer.masksToBounds = true
        suggestionContainer.isAccessibilityElement = false
        suggestionContainer.isHidden = true
        addSubview(suggestionContainer)

        suggestionButton.accessibilityIdentifier = "toolbar.clipSuggestion"
        suggestionButton.isAccessibilityElement = true
        suggestionButton.accessibilityTraits = .button
        suggestionButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .regular)
        suggestionButton.titleLabel?.lineBreakMode = .byTruncatingTail
        suggestionButton.contentHorizontalAlignment = .leading
        suggestionButton.addTarget(self, action: #selector(handleSuggestionTap), for: .touchUpInside)
        suggestionContainer.addSubview(suggestionButton)

        suggestionCloseButton.accessibilityIdentifier = "toolbar.clipSuggestion.close"
        suggestionCloseButton.accessibilityLabel = "关闭剪贴板快捷条"
        suggestionCloseButton.isAccessibilityElement = true
        suggestionCloseButton.accessibilityTraits = .button
        suggestionCloseButton.addTarget(self, action: #selector(handleSuggestionCloseTap), for: .touchUpInside)
        suggestionContainer.addSubview(suggestionCloseButton)

        applyModel()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("ToolbarView 只支持代码构建")
    }

    private func rebuildButtons() {
        buttons.forEach { $0.removeFromSuperview() }
        buttons.removeAll()
        for (index, item) in model.items.enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            button.accessibilityIdentifier = item.identifier
            button.accessibilityLabel = item.accessibilityLabel
            button.isAccessibilityElement = true
            button.accessibilityTraits = .button
            button.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.7
            button.layer.cornerRadius = 5
            button.layer.masksToBounds = true
            button.addTarget(self, action: #selector(handleTap(_:)), for: .touchUpInside)
            if item.action == .toggleMode {
                button.accessibilityHint = "长按打开键盘设置"
                button.addGestureRecognizer(
                    UILongPressGestureRecognizer(target: self, action: #selector(handleModeLongPress(_:)))
                )
            }
            addSubview(button)
            buttons.append(button)
        }
        setNeedsLayout()
    }

    public func update(model: ToolbarModel) {
        guard model != self.model else { return }
        let needsRebuild = model.items.map(\.action) != self.model.items.map(\.action)
        self.model = model
        if needsRebuild {
            rebuildButtons()
        }
        applyModel()
    }

    /// 更新工具栏中间区的剪贴板快捷条；传 nil 或空串隐藏。
    public func updateClipboardSuggestion(_ text: String?) {
        let preview: String?
        if let text, !text.isEmpty {
            let singleLine = text
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
            preview = String(singleLine.prefix(20))
        } else {
            preview = nil
        }
        guard preview != suggestionText else { return }
        suggestionText = preview
        suggestionButton.setTitle(preview, for: .normal)
        suggestionButton.accessibilityLabel = preview
        suggestionContainer.isHidden = (preview == nil)
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let y = max(0, (bounds.height - Self.buttonHeight) / 2)
        let leadingCount = max(0, buttons.count - model.trailingCount)
        for index in 0..<leadingCount {
            let x = Self.horizontalInset + CGFloat(index) * (Self.buttonWidth + Self.buttonSpacing)
            buttons[index].frame = CGRect(x: x, y: y, width: Self.buttonWidth, height: Self.buttonHeight)
        }
        let leadingEnd = Self.horizontalInset
            + CGFloat(leadingCount) * Self.buttonWidth
            + CGFloat(max(0, leadingCount - 1)) * Self.buttonSpacing

        let trailingCount = buttons.count - leadingCount
        var trailingStart = bounds.width - Self.horizontalInset
        if trailingCount > 0 {
            let trailingWidth = CGFloat(trailingCount) * Self.buttonWidth
                + CGFloat(trailingCount - 1) * Self.buttonSpacing
            let startX = max(Self.horizontalInset, bounds.width - Self.horizontalInset - trailingWidth)
            trailingStart = startX
            for offset in 0..<trailingCount {
                let x = startX + CGFloat(offset) * (Self.buttonWidth + Self.buttonSpacing)
                buttons[leadingCount + offset].frame = CGRect(x: x,
                                                              y: y,
                                                              width: Self.buttonWidth,
                                                              height: Self.buttonHeight)
            }
        }

        let slotX = leadingEnd + Self.buttonSpacing
        let slotWidth = trailingStart - Self.buttonSpacing - slotX
        if suggestionText != nil, slotWidth >= 48 {
            suggestionContainer.isHidden = false
            suggestionContainer.frame = CGRect(x: slotX, y: y, width: slotWidth, height: Self.buttonHeight)
            let closeW: CGFloat = 24
            let textInset: CGFloat = 6
            let textW = max(0, slotWidth - textInset - closeW)
            suggestionButton.frame = CGRect(x: textInset, y: 0, width: textW, height: Self.buttonHeight)
            suggestionCloseButton.frame = CGRect(x: slotWidth - closeW, y: 0, width: closeW, height: Self.buttonHeight)
        } else {
            suggestionContainer.isHidden = true
        }
    }

    private func applyModel() {
        let items = model.items
        for (index, item) in items.enumerated() where buttons.indices.contains(index) {
            let button = buttons[index]
            button.accessibilityIdentifier = item.identifier
            button.accessibilityLabel = item.accessibilityLabel
            button.accessibilityValue = {
                switch item.action {
                case .toggleMode: return model.isAsciiMode ? "En" : "中"
                case .switchSchema: return item.title
                case .paste, .clipboard, .phrases, .symbols, .emoji, .dismiss: return nil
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

        suggestionContainer.backgroundColor = theme.keyBackground
        suggestionButton.setTitleColor(theme.keyText, for: .normal)
        let closeConfig = UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        suggestionCloseButton.setImage(UIImage(systemName: "xmark", withConfiguration: closeConfig), for: .normal)
        suggestionCloseButton.tintColor = theme.offKeyText
    }

    @objc private func handleTap(_ sender: UIButton) {
        let items = model.items
        guard items.indices.contains(sender.tag) else { return }
        onAction?(items[sender.tag].action)
    }

    @objc private func handleModeLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        onOpenSettings?()
    }

    @objc private func handleSuggestionTap() {
        onTapClipboardSuggestion?()
    }

    @objc private func handleSuggestionCloseTap() {
        onDismissClipboardSuggestion?()
    }
}
