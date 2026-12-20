// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 工具栏方案键的纯逻辑：方案循环与短名映射。
///
/// 不碰 rime / UserDefaults，方便在 Linux 单测里覆盖。
public enum SchemaCycle {

    /// 未知方案且没有显示名时显示的短名。
    public static let fallbackShortName = "方"

    /// 已知方案的短名（工具栏按钮宽度有限，只显示一个字）。
    private static let knownShortNames: [String: String] = [
        "double_pinyin_flypy": "鹤",
        "tigress": "虎",
    ]

    /// 方案短名：已知方案查表；未知方案退化为显示名首字，再退化为 ``fallbackShortName``。
    public static func shortName(for schemaId: String?, displayName: String = "") -> String {
        if let schemaId, let known = knownShortNames[schemaId] {
            return known
        }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = trimmed.first {
            return String(first)
        }
        return fallbackShortName
    }

    /// 在 `schemaIds`（按 `schema_list` 顺序）里取 `current` 的下一个方案（循环）。
    ///
    /// - `current` 为空或不在列表里 → 返回列表第一项；
    /// - 列表为空 → 返回 `nil`（引擎不可用时保持原样）。
    public static func next(after current: String?, in schemaIds: [String]) -> String? {
        guard !schemaIds.isEmpty else { return nil }
        guard let current, let index = schemaIds.firstIndex(of: current) else {
            return schemaIds[0]
        }
        return schemaIds[(index + 1) % schemaIds.count]
    }
}
