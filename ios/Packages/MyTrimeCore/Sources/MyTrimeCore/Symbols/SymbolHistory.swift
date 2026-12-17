// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 最近使用的符号：去重置顶，最多保留 30 个。
public struct SymbolHistory: Equatable, Sendable {

    public static let maximumCount = 30
    public static let defaultsKey = "symbolHistory"

    public private(set) var items: [String]

    public init(items: [String] = []) {
        self.items = Self.normalized(items)
    }

    /// 记录一次使用：已存在则移到最前，超出上限淘汰最旧的。
    public mutating func record(_ text: String) {
        guard !text.isEmpty else { return }
        items.removeAll { $0 == text }
        items.insert(text, at: 0)
        if items.count > Self.maximumCount {
            items.removeLast(items.count - Self.maximumCount)
        }
    }

    public mutating func clear() {
        items.removeAll()
    }

    /// 从 `UserDefaults` 读取；不存在或类型不对时返回空历史。
    public static func load(from defaults: UserDefaults?, key: String = defaultsKey) -> SymbolHistory {
        guard let stored = defaults?.stringArray(forKey: key) else {
            return SymbolHistory()
        }
        return SymbolHistory(items: stored)
    }

    public func save(to defaults: UserDefaults?, key: String = defaultsKey) {
        defaults?.set(items, forKey: key)
    }

    private static func normalized(_ values: [String]) -> [String] {
        var result: [String] = []
        for value in values where !value.isEmpty && !result.contains(value) {
            result.append(value)
            if result.count == maximumCount { break }
        }
        return result
    }
}
