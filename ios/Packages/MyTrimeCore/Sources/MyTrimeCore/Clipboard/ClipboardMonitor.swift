// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 系统剪贴板只读接口（依赖注入，供 `ClipboardMonitor` 在 Linux 上单测）。
public protocol PasteboardReading: AnyObject {
    var changeCount: Int { get }
    var hasStrings: Bool { get }
    var types: [String] { get }
    var string: String? { get }
}

/// 剪贴板采集器：按 `changeCount` 去重、先查 `hasStrings`/`types` 再读 `string`，
/// 并维护短期有效的新复制条目（供工具栏快捷条展示）。
public final class ClipboardMonitor {

    /// 快捷条展示窗口（秒）。
    public static let freshInterval: TimeInterval = 20

    public let history: ClipboardHistory

    private static let changeCountKey = "clipboardLastChangeCount"

    private let now: () -> Date
    /// 跨键盘实例保存上次见到的 `changeCount`；为 nil 时只在本实例内判断。
    private let defaults: UserDefaults?
    private var lastChangeCount: Int?
    /// 上次变化没读到文字（系统还没准备好、或未授权粘贴），允许用户主动打开面板时再试。
    private var lastReadFailed = false
    private var currentFreshEntry: ClipboardEntry?
    private var freshRecordedAt: Date?

    public init(history: ClipboardHistory,
                defaults: UserDefaults? = nil,
                now: @escaping () -> Date = Date.init) {
        self.history = history
        self.defaults = defaults
        self.now = now
    }

    /// 刚复制的新条目；超过 `freshInterval` 自动失效返回 nil。
    public var freshEntry: ClipboardEntry? {
        guard let entry = currentFreshEntry, let recordedAt = freshRecordedAt else {
            return nil
        }
        guard now().timeIntervalSince(recordedAt) <= Self.freshInterval else {
            return nil
        }
        return entry
    }

    /// 轮询剪贴板；记录了新条目返回 true。
    ///
    /// - `hasFullAccess == false` 或 `pasteboard == nil` 时绝不访问任何 pasteboard 属性。
    /// - 先查 `hasStrings` / `types`（不触发 iOS 粘贴提示），确认需要记录时才读 `string`。
    /// - 从未见过任何 `changeCount` 时只记录进历史、不设 `freshEntry`，避免把旧剪贴板当作刚复制；
    ///   给了 `defaults` 时，键盘在别的 App 里重新创建后仍能认出新复制的内容。
    /// - `retryFailed`：上次没读到文字时再读一次。只在用户主动打开面板时传 true，
    ///   定时检查不重试，避免反复弹系统粘贴授权。
    @discardableResult
    public func poll(_ pasteboard: PasteboardReading?, hasFullAccess: Bool, retryFailed: Bool = false) -> Bool {
        guard hasFullAccess, let pasteboard else { return false }
        let currentCount = pasteboard.changeCount
        if let lastChangeCount, lastChangeCount == currentCount, !(retryFailed && lastReadFailed) {
            return false
        }
        let previousCount = defaults?.object(forKey: Self.changeCountKey) as? Int ?? lastChangeCount
        let isNewCopy = lastReadFailed || (previousCount != nil && previousCount != currentCount)
        lastChangeCount = currentCount
        defaults?.set(currentCount, forKey: Self.changeCountKey)
        lastReadFailed = false

        guard pasteboard.hasStrings else {
            lastReadFailed = true
            return false
        }
        guard ClipboardHistory.shouldRecord(types: pasteboard.types) else { return false }
        guard let text = pasteboard.string, !text.isEmpty else {
            lastReadFailed = true
            return false
        }

        let timestamp = now()
        history.reload()
        history.record(text, at: timestamp)
        if isNewCopy {
            currentFreshEntry = history.entries.first
            freshRecordedAt = timestamp
        }
        return true
    }

    /// 直接记录并设为 fresh，供 UI 测试注入。
    public func ingest(_ text: String) {
        guard !text.isEmpty else { return }
        let timestamp = now()
        history.record(text, at: timestamp)
        currentFreshEntry = history.entries.first
        freshRecordedAt = timestamp
    }

    /// 关闭当前快捷条建议（不影响历史记录）。
    public func dismissFresh() {
        currentFreshEntry = nil
        freshRecordedAt = nil
    }
}
