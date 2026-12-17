// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 键盘内“选项”面板：当前方案开关 + 方案列表 + 打开主 App。
///
/// 为什么设置键打开的是键盘内面板而不是跳主 App：键盘扩展不能启动宿主设置页，
/// 而方案/开关是输入时最常调整的选项，放在键盘内可以立刻看到候选变化并返回输入。
@MainActor
public final class OptionsPanelView: UIView {

    public var onBack: (@MainActor () -> Void)?
    public var onControllerChanged: (@MainActor () -> Void)?

    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }

    private let controller: InputController

    private let topBar = UIView()
    private let titleLabel = UILabel()
    private let backButton = UIButton(type: .system)
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let bottomBar = UIView()
    private let openHostButton = UIButton(type: .system)
    private let hostMessageLabel = UILabel()

    // 面板高 260pt：4 个开关 + 3 个方案必须不滚动也能全部点得到（UI 测试直接 tap），
    // 因此这里用紧凑行高；仍保留 scrollView 供以后开关变多时滚动。
    private static let topHeight: CGFloat = 30
    private static let bottomHeight: CGFloat = 30
    private static let rowHeight: CGFloat = 20
    private static let headerHeight: CGFloat = 14

    public init(controller: InputController, theme: KeyboardTheme) {
        self.controller = controller
        self.theme = theme
        super.init(frame: .zero)

        addSubview(topBar)
        titleLabel.text = "选项"
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        topBar.addSubview(titleLabel)

        backButton.setTitle("返回键盘", for: .normal)
        backButton.accessibilityIdentifier = "options.back"
        backButton.accessibilityLabel = "返回键盘"
        backButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        backButton.layer.cornerRadius = 4
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        topBar.addSubview(backButton)

        scrollView.showsVerticalScrollIndicator = true
        scrollView.alwaysBounceVertical = true
        addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = 1
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 8),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -8),
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 4),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -4),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -16),
        ])

        addSubview(bottomBar)
        openHostButton.setTitle("打开 MyTrime", for: .normal)
        openHostButton.accessibilityIdentifier = "options.openHost"
        openHostButton.accessibilityLabel = "打开 MyTrime"
        openHostButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        openHostButton.layer.cornerRadius = 4
        openHostButton.addTarget(self, action: #selector(openHostTapped), for: .touchUpInside)
        bottomBar.addSubview(openHostButton)

        hostMessageLabel.font = .systemFont(ofSize: 11)
        hostMessageLabel.numberOfLines = 2
        hostMessageLabel.accessibilityIdentifier = "options.openHostMessage"
        bottomBar.addSubview(hostMessageLabel)

        rebuildContent()
        applyTheme()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("OptionsPanelView 只支持代码构建")
    }

    // MARK: - 内容

    private func rebuildContent() {
        contentStack.arrangedSubviews.forEach { subview in
            contentStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        addSectionHeader("开关")
        let switches = controller.switches()
        if switches.isEmpty {
            addInfoLabel("当前方案没有可切换的二态开关")
        } else {
            for item in switches {
                let row = OptionsRowView(title: OptionSwitchName.displayName(for: item.name),
                                         detail: item.stateLabel,
                                         identifier: "options.switch.\(item.name)",
                                         highlighted: item.isOn,
                                         theme: theme)
                row.heightAnchor.constraint(equalToConstant: Self.rowHeight).isActive = true
                row.onTap = { [weak self] in
                    self?.toggleSwitch(named: item.name)
                }
                contentStack.addArrangedSubview(row)
            }
        }

        addSectionHeader("输入方案")
        let schemas = controller.schemas()
        let current = controller.currentSchemaId()
        if schemas.isEmpty {
            addInfoLabel("暂无可选方案")
        } else {
            for schema in schemas {
                let row = OptionsRowView(title: schema.displayName,
                                         detail: schema.schemaId,
                                         identifier: "options.schema.\(schema.schemaId)",
                                         highlighted: schema.schemaId == current,
                                         theme: theme)
                row.heightAnchor.constraint(equalToConstant: Self.rowHeight).isActive = true
                row.onTap = { [weak self] in
                    self?.selectSchema(schema.schemaId)
                }
                contentStack.addArrangedSubview(row)
            }
        }
    }

    private func addSectionHeader(_ title: String) {
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = theme.commentText
        label.heightAnchor.constraint(equalToConstant: Self.headerHeight).isActive = true
        contentStack.addArrangedSubview(label)
    }

    private func addInfoLabel(_ text: String) {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 12)
        label.textColor = theme.commentText
        label.heightAnchor.constraint(equalToConstant: Self.rowHeight).isActive = true
        contentStack.addArrangedSubview(label)
    }

    private func toggleSwitch(named name: String) {
        _ = controller.toggleSwitch(named: name)
        rebuildContent()
        onControllerChanged?()
    }

    private func selectSchema(_ schemaId: String) {
        guard controller.selectSchema(schemaId) else { return }
        rebuildContent()
        onControllerChanged?()
    }

    // MARK: - 外观与布局

    private func applyTheme() {
        backgroundColor = theme.keyboardBackground
        topBar.backgroundColor = theme.candidateBarBackground
        bottomBar.backgroundColor = theme.candidateBarBackground
        scrollView.backgroundColor = theme.keyboardBackground
        titleLabel.textColor = theme.candidateText
        hostMessageLabel.textColor = theme.commentText
        backButton.backgroundColor = theme.offKeyBackground
        backButton.setTitleColor(theme.offKeyText, for: .normal)
        openHostButton.backgroundColor = theme.offKeyBackground
        openHostButton.setTitleColor(theme.offKeyText, for: .normal)
        for subview in contentStack.arrangedSubviews {
            if let row = subview as? OptionsRowView {
                row.applyTheme(theme)
            } else if let label = subview as? UILabel {
                label.textColor = theme.commentText
            }
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let height = bounds.height
        topBar.frame = CGRect(x: 0, y: 0, width: width, height: Self.topHeight)
        titleLabel.frame = CGRect(x: 10, y: 0, width: 100, height: Self.topHeight)
        backButton.frame = CGRect(x: width - 78, y: 4, width: 72, height: Self.topHeight - 8)

        bottomBar.frame = CGRect(x: 0, y: max(0, height - Self.bottomHeight),
                                 width: width, height: Self.bottomHeight)
        openHostButton.frame = CGRect(x: 8, y: 4, width: 112, height: Self.bottomHeight - 8)
        hostMessageLabel.frame = CGRect(x: 126, y: 2,
                                        width: max(0, width - 132), height: Self.bottomHeight - 4)

        scrollView.frame = CGRect(x: 0, y: Self.topHeight, width: width,
                                  height: max(0, height - Self.topHeight - Self.bottomHeight))
    }

    // MARK: - 动作

    @objc private func backTapped() {
        onBack?()
    }

    @objc private func openHostTapped() {
        if HostAppLauncher.openHostApp(from: self) {
            hostMessageLabel.text = nil
        } else {
            hostMessageLabel.text = "请从主屏幕打开 MyTrime"
        }
    }
}

/// 选项行：左侧名称、右侧状态/方案 id，整行可点。
@MainActor
final class OptionsRowView: UIView {

    var onTap: (@MainActor () -> Void)?

    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let rowIdentifier: String
    private var theme: KeyboardTheme
    private let isHighlightedRow: Bool

    init(title: String,
         detail: String,
         identifier: String,
         highlighted: Bool,
         theme: KeyboardTheme) {
        self.rowIdentifier = identifier
        self.theme = theme
        self.isHighlightedRow = highlighted
        super.init(frame: .zero)

        layer.cornerRadius = 4
        layer.masksToBounds = true
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 12, weight: .regular)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isAccessibilityElement = true
        titleLabel.accessibilityIdentifier = identifier
        addSubview(titleLabel)

        detailLabel.text = detail
        detailLabel.font = .systemFont(ofSize: 11, weight: .regular)
        detailLabel.textAlignment = .right
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.isAccessibilityElement = true
        detailLabel.accessibilityIdentifier = "\(identifier).detail"
        if highlighted {
            accessibilityValue = "当前"
        }
        addSubview(detailLabel)

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(rowTapped)))
        applyTheme(theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("OptionsRowView 只支持代码构建")
    }

    func applyTheme(_ theme: KeyboardTheme) {
        self.theme = theme
        backgroundColor = isHighlightedRow ? theme.hilitedCandidateBackground : theme.keyBackground
        titleLabel.textColor = isHighlightedRow ? theme.hilitedCandidateText : theme.keyText
        detailLabel.textColor = isHighlightedRow ? theme.hilitedCandidateText : theme.commentText
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let detailWidth = min(150, width * 0.45)
        titleLabel.frame = CGRect(x: 8, y: 0, width: max(0, width - detailWidth - 16), height: bounds.height)
        detailLabel.frame = CGRect(x: width - detailWidth - 6, y: 0,
                                   width: detailWidth, height: bounds.height)
        accessibilityIdentifier = rowIdentifier
    }

    @objc private func rowTapped() {
        onTap?()
    }
}
