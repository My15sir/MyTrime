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

    private let now: () -> Date
    private var lastChangeCount: Int?
    private var currentFreshEntry: ClipboardEntry?
    private var freshRecordedAt: Date?

    public init(history: ClipboardHistory, now: @escaping () -> Date = Date.init) {
        self.history = history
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
    /// - 首次 poll 记录进历史但不设 `freshEntry`，避免把键盘打开前已有的旧剪贴板当作刚复制。
    @discardableResult
    public func poll(_ pasteboard: PasteboardReading?, hasFullAccess: Bool) -> Bool {
        guard hasFullAccess, let pasteboard else { return false }
        let currentCount = pasteboard.changeCount
        if let lastChangeCount, lastChangeCount == currentCount {
            return false
        }
        let isFirstPoll = (lastChangeCount == nil)
        lastChangeCount = currentCount

        guard pasteboard.hasStrings else { return false }
        guard ClipboardHistory.shouldRecord(types: pasteboard.types) else { return false }
        guard let text = pasteboard.string, !text.isEmpty else { return false }

        let timestamp = now()
        history.record(text, at: timestamp)
        if !isFirstPoll {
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
