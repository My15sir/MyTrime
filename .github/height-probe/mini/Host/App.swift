// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = HostController()
        window?.makeKeyAndVisible()
        return true
    }
}

final class HostController: UIViewController {
    private let label = UILabel()
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemYellow
        let field = UITextField(frame: CGRect(x: 20, y: 100, width: 300, height: 44))
        field.borderStyle = .roundedRect
        field.accessibilityIdentifier = "mini.field"
        label.frame = CGRect(x: 20, y: 160, width: 360, height: 40)
        label.accessibilityIdentifier = "mini.kb"
        label.text = "none"
        view.addSubview(field)
        view.addSubview(label)
        NotificationCenter.default.addObserver(forName: UIResponder.keyboardDidShowNotification,
                                               object: nil, queue: .main) { [weak self] note in
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
            self?.label.text = "kb=\(frame.height) y=\(frame.minY)"
        }
    }
}
