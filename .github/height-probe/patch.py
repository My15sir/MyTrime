# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
"""临时诊断：给键盘控制器加运行时开关 MTVariant，查系统容器高度为什么不收缩。"""
from pathlib import Path

f = Path("ios/MyTrimeKeyboard/KeyboardViewController.swift")
s = f.read_text()


def sub(a, b):
    global s
    assert s.count(a) == 1, (a, s.count(a))
    s = s.replace(a, b)


sub("final class KeyboardViewController: UIInputViewController {", '''let probe = UserDefaults.standard.string(forKey: "MTVariant") ?? "head"

final class KeyboardViewController: UIInputViewController {
    private var nudge: CGFloat = 0
    private var nudged = false
    private var lastHost = CGRect.zero
''')
sub('''        installPanel()
        addHeightConstraint()
''', '''        if !probe.hasPrefix("bare") { installPanel() }
        addHeightConstraint()
        NSLog("%@", "MTHEIGHT ===== load probe=\\(probe)")
''')
sub("        view.translatesAutoresizingMaskIntoConstraints = false\n",
    '        view.translatesAutoresizingMaskIntoConstraints = probe.hasSuffix("follow")\n')
sub("        inputView?.allowsSelfSizing = true\n",
    '        inputView?.allowsSelfSizing = !probe.contains("noself")\n')
sub("    private func reassertHeight() {\n", '''    private func reassertHeight() {
        if probe.contains("noreassert") { return }
''')
sub("        heightConstraint.constant = targetKeyboardHeight()\n        heightConstraint.isActive = true\n",
    '''        heightConstraint.constant = targetKeyboardHeight()
        heightConstraint.isActive = true
        if probe.contains("retry") || probe == "all" { view.invalidateIntrinsicContentSize() }
        if probe.contains("preferred") || probe == "all" {
            preferredContentSize = CGSize(width: UIScreen.main.bounds.width, height: heightConstraint.constant)
        }
        if probe.contains("retry") || probe == "all" {
            view.setNeedsLayout()
            view.superview?.setNeedsLayout()
        }
''')
sub('''        logHeight("appear")
''', '''        logHeight("appear")
        if probe.contains("retry") || probe == "all" {
            for delay in [0.1, 0.3, 0.8] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.reassertHeight() }
            }
        }
''')
sub("        pinToHost()\n    }\n", '''        pinToHost()
        guard let host = view.superview else { return }
        if host.frame != lastHost {
            lastHost = host.frame
            NSLog("%@", "MTHEIGHT layout host=\\(host.frame.height) view=\\(view.frame) safe=\\(view.safeAreaInsets)")
        }
        if probe.contains("nudge") || probe == "all", !nudged, view.window != nil, host.bounds.height > 260.5 {
            nudged = true
            nudge = 1
            updateHeightConstraint()
            view.setNeedsLayout()
            host.setNeedsLayout()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self else { return }
                self.nudge = 0
                self.updateHeightConstraint()
                self.view.setNeedsLayout()
                self.view.superview?.setNeedsLayout()
            }
        }
    }
''')
sub('''            isPad: traitCollection.userInterfaceIdiom == .pad
        ))
''', '''            isPad: traitCollection.userInterfaceIdiom == .pad
        )) + nudge + (probe.contains("want300") ? 40 : 0)
''')
f.write_text(s)

t = Path("ios/MyTrimeUITests/RealKeyboardHeightUITests.swift")
s = t.read_text()
sub('''        check(app, field: app.searchFields.firstMatch, name: "contacts")
    }
''', '''        check(app, field: app.searchFields.firstMatch, name: "contacts")
    }

    @MainActor
    func testHeightInForm() {
        let app = XCUIApplication(bundleIdentifier: "com.apple.MobileAddressBook")
        app.launch()
        let add = app.buttons.matching(identifier: "Add").firstMatch
        if add.waitForExistence(timeout: 20) { add.tap() }
        check(app, field: app.textFields.firstMatch, name: "form")
    }
''')
t.write_text(s)
