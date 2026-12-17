// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import UIKit

/// 从键盘面板打开主 App 的唯一入口。
///
/// 键盘扩展不能直接引用 `UIApplication.shared`（扩展 API 限制，编译期即报错）。
/// 这里沿响应链找一个能响应 `openURL:options:completionHandler:` 的对象，用
/// Objective-C IMP 调用打开 `mytrime://`。**这是非官方路径，仅用于侧载版本**；
/// 上架版本应改为在宿主里通过标准扩展 API 或直接提示用户回主屏幕。
/// 找不到可响应对象时返回 `false`，由面板显示“请从主屏幕打开 MyTrime”。
@MainActor
public enum HostAppLauncher {

    public static let hostURL = URL(string: "mytrime://")!

    /// 返回是否找到并调用了打开 URL 的响应者。
    @discardableResult
    public static func openHostApp(from responder: UIResponder?) -> Bool {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        typealias OpenURLFunction = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void

        var current: UIResponder? = responder
        while let candidate = current {
            if candidate.responds(to: selector) {
                let implementation = candidate.method(for: selector)
                let openURL = unsafeBitCast(implementation, to: OpenURLFunction.self)
                openURL(candidate, selector, hostURL as NSURL, NSDictionary(), nil)
                return true
            }
            current = candidate.next
        }
        return false
    }
}
