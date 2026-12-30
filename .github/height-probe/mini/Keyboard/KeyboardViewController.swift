// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import UIKit

/// 只有一条高度约束的极简键盘，用作对照。MTVariant 逗号分隔：p999 / nolabel / self / reassert。
final class KeyboardViewController: UIInputViewController {
    private var height: NSLayoutConstraint?
    private let mode = UserDefaults.standard.string(forKey: "MTVariant") ?? "required"

    override func viewDidLoad() {
        super.viewDidLoad()
        let label = UILabel()
        label.text = "MINI \(mode)"
        label.translatesAutoresizingMaskIntoConstraints = false
        if !mode.contains("nolabel") { view.addSubview(label) }
        if !mode.contains("nolabel") { NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20)
        ]) }
        if mode.contains("self") { inputView?.allowsSelfSizing = true }
        view.backgroundColor = .systemGreen
        addHeight()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if mode.contains("reassert") { height?.isActive = false; height?.isActive = true }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            NSLog("%@", "MTHEIGHT settled mini \(self.mode) view=\(self.view.frame) window=\(self.view.window?.frame ?? .zero)")
        }
    }

    private func addHeight() {
        let height = view.heightAnchor.constraint(equalToConstant: 260)
        height.priority = mode.contains("p999") ? UILayoutPriority(999) : .required
        height.isActive = true
        self.height = height
    }
}
