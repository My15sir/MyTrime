// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// P0 阶段的最小键盘：一行功能键（地球 / 空格 / 删除 / 回车）。
/// 候选栏、布局与 librime 输入引擎在后续阶段接入。
final class KeyboardViewController: UIInputViewController {
    /// 键盘高度，与系统中文键盘（含候选栏）接近。
    private static let keyboardHeight: CGFloat = 216

    private lazy var globeButton = makeButton(systemImage: "globe", accessibilityLabel: "切换输入法")
    private lazy var spaceButton = makeButton(title: "空格", accessibilityLabel: "空格")
    private lazy var deleteButton = makeButton(systemImage: "delete.left", accessibilityLabel: "删除")
    private lazy var returnButton = makeButton(systemImage: "return", accessibilityLabel: "回车")

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .secondarySystemBackground
        configureButtons()
        configureLayout()
        #if DEBUG
        NSLog("[MyTrime] app group = \(AppGroup.appGroupIdentifier)")
        #endif
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // 系统只提供部分输入模式时无需地球键
        globeButton.isHidden = !needsInputModeSwitchKey
    }

    // MARK: - 布局

    private func configureLayout() {
        let stack = UIStackView(arrangedSubviews: [globeButton, spaceButton, deleteButton, returnButton])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.distribution = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        // 空格键占据剩余宽度
        spaceButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for button in [globeButton, deleteButton, returnButton] {
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.widthAnchor.constraint(equalToConstant: 64).isActive = true
        }

        // 高度用高优先级约束，避免与系统的输入视图高度约束冲突
        let heightConstraint = view.heightAnchor.constraint(equalToConstant: Self.keyboardHeight)
        heightConstraint.priority = .defaultHigh
        heightConstraint.isActive = true

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            stack.heightAnchor.constraint(equalToConstant: 56),
        ])
    }

    private func makeButton(title: String? = nil, systemImage: String? = nil, accessibilityLabel: String) -> UIButton {
        var configuration = UIButton.Configuration.gray()
        configuration.title = title
        if let systemImage {
            configuration.image = UIImage(systemName: systemImage)
        }
        configuration.cornerStyle = .medium
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = accessibilityLabel
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    // MARK: - 按键动作

    private func configureButtons() {
        // 地球键直接复用 UIInputViewController 的 handleInputModeList(from:with:)，
        // 系统会把手势事件一并传给该方法。
        globeButton.addTarget(
            self,
            action: #selector(handleInputModeList(from:with:)),
            for: .allTouchEvents
        )
        spaceButton.addTarget(self, action: #selector(insertSpace), for: .touchUpInside)
        deleteButton.addTarget(self, action: #selector(deleteBackwardKey), for: .touchUpInside)
        returnButton.addTarget(self, action: #selector(insertReturn), for: .touchUpInside)
    }

    @objc private func insertSpace() {
        textDocumentProxy.insertText(" ")
    }

    @objc private func deleteBackwardKey() {
        textDocumentProxy.deleteBackward()
    }

    @objc private func insertReturn() {
        textDocumentProxy.insertText("\n")
    }
}
