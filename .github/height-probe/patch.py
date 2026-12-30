# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
"""临时诊断：给键盘控制器加运行时开关 MTVariant（逗号分隔），逐项关掉与极简键盘的差异。"""
from pathlib import Path

f = Path("ios/MyTrimeKeyboard/KeyboardViewController.swift")
s = f.read_text()


def sub(a, b):
    global s
    assert s.count(a) == 1, (a, s.count(a))
    s = s.replace(a, b)


sub("final class KeyboardViewController: UIInputViewController {", '''let probe = Set((UserDefaults.standard.string(forKey: "MTVariant") ?? "head")
    .split(separator: ",").map(String.init))

final class KeyboardViewController: UIInputViewController {''')
sub('''        installPanel()
        addHeightConstraint()
''', '''        if !probe.contains("nopanel") { installPanel() }
        if probe.contains("label") {
            let label = UILabel()
            label.text = "PROBE"
            label.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(label)
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                label.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20)
            ])
        }
        addHeightConstraint()
''')
sub('''        super.viewWillAppear(animated)
''', '''        super.viewWillAppear(animated)
        if probe.contains("noappear") { return }
''')
sub('''        super.viewWillLayoutSubviews()
''', '''        super.viewWillLayoutSubviews()
        if probe.contains("nolayout") { return }
''')
sub('''        super.viewDidLayoutSubviews()
''', '''        super.viewDidLayoutSubviews()
        if probe.contains("nolayout") { return }
''')
sub('''        super.viewWillTransition(to: size, with: coordinator)
''', '''        super.viewWillTransition(to: size, with: coordinator)
        if probe.contains("notrans") { return }
''')
sub("        view.translatesAutoresizingMaskIntoConstraints = false\n",
    '        view.translatesAutoresizingMaskIntoConstraints = probe.contains("follow")\n')
sub("        inputView?.allowsSelfSizing = true\n",
    '        if !probe.contains("noself") { inputView?.allowsSelfSizing = true }\n')
sub("    private func reassertHeight() {\n", '''    private func reassertHeight() {
        if probe.contains("noreassert") { return }
''')
sub("        clipboardMonitor?.poll(", '''        if probe.contains("noclip") { return }
        clipboardMonitor?.poll(''')
sub("        guard !didStartBootstrap else { return }\n",
    '        guard !didStartBootstrap, !probe.contains("noboot") else { return }\n')
f.write_text(s)
