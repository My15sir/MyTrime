// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 把 ``TextOutput`` 的操作先记下来，由宿主在合适的地方（主线程）落盘。
///
/// 为什么需要它：``InputController`` 是纯状态机（不绑定线程），而真正写文本的
/// 对象——扩展里的 `UITextDocumentProxy`、主 App 里的 `UITextField`——都在
/// `@MainActor` 上。让状态机直接持有 UIKit 对象会踩全局 actor 隔离检查；
/// 改成“记录 → 宿主 flush”：
///
/// - 操作顺序严格按产生顺序保存，flush 一次即可；
/// - 这段逻辑不依赖 UIKit，可以在 Linux 上单测；
/// - 键盘扩展与主 App 的预览页共用同一套落盘代码。
///
/// 线程约定：只在驱动 ``InputController`` 的同一个线程上读写（UI 侧即主线程）。
public final class TextOutputBuffer: TextOutput {

    /// 一次文本操作。
    public enum Effect: Equatable, Sendable {
        case insert(String)
        case deleteBackward
        case moveCursor(Int)
    }

    /// 已记录但还没落盘的操作（按产生顺序）。
    public private(set) var pending: [Effect] = []

    /// 宿主 flush 之后把真实文档的 `hasText` 写回来。
    ///
    /// 当前 ``InputController`` 不使用这个值（回车上屏原码用的是 `preedit`），
    /// 保留是为了完整实现 ``TextOutput`` 并在未来“无文本时不删”等逻辑里使用。
    public var hasText = false

    public init() {}

    public func insertText(_ text: String) {
        guard !text.isEmpty else { return }
        pending.append(.insert(text))
    }

    public func deleteBackward() {
        pending.append(.deleteBackward)
    }

    public func moveCursor(by offset: Int) {
        guard offset != 0 else { return }
        pending.append(.moveCursor(offset))
    }

    /// 取出并清空所有待落盘操作。
    public func drain() -> [Effect] {
        guard !pending.isEmpty else { return [] }
        let effects = pending
        pending.removeAll(keepingCapacity: true)
        return effects
    }
}
