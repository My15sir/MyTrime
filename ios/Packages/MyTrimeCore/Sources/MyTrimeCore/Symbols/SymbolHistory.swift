// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 最近使用的符号：去重置顶，最多保留 30 个。
public struct SymbolHistory: Equatable, Sendable {

    public static let maximumCount = 30
    public static let defaultsKey = "symbolHistory"
    public static let emojiDefaultsKey = "emojiHistory"

    /// 「常用」面板的默认常用符号（共 30 个），历史为空或不足 30 个时按顺序补齐。
    public static let defaultSymbols: [String] = [
        "，", "。", "？", "！", "、", "：", "；", "“", "”", "‘",
        "’", "（", "）", "《", "》", "【", "】", "……", "——", "～",
        "@", "#", "￥", "%", "&", "*", "+", "-", "=", "/",
    ]

    public private(set) var items: [String]

    public init(items: [String] = []) {
        self.items = Self.normalized(items)
    }

    /// 符号「常用」展示条目：历史在前，再补默认常用符号中未出现的，合计上限 30。
    public var displayItems: [String] {
        var result = items
        for symbol in Self.defaultSymbols where !result.contains(symbol) {
            if result.count >= Self.maximumCount { break }
            result.append(symbol)
        }
        return result
    }

    /// 纯函数迁移：将旧符号历史中属于表情面板的条目移至表情历史（保序、去重、幂等）。
    ///
    /// 已有表情历史保留在前（较新），迁移出的旧表情按原顺序追加在后并去重截断。
    public static func migrate(
        symbols: SymbolHistory,
        emoji: SymbolHistory,
        emojiTexts: Set<String>
    ) -> (symbols: SymbolHistory, emoji: SymbolHistory) {
        var remainingSymbols: [String] = []
        var movedEmoji: [String] = []
        for item in symbols.items {
            if emojiTexts.contains(item) {
                movedEmoji.append(item)
            } else {
                remainingSymbols.append(item)
            }
        }
        return (
            symbols: SymbolHistory(items: remainingSymbols),
            emoji: SymbolHistory(items: emoji.items + movedEmoji)
        )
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
