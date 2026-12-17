// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

/// rime 方案开关内部名到界面中文名的映射。
///
/// rime 的 `switches` 条目只带机器名（如 `ascii_mode`），选项面板直接显示会让
/// 用户难以理解；这里仅做显示名转换，`accessibilityIdentifier` 仍使用内部名。
public enum OptionSwitchName {

    /// 把开关内部名转成界面显示名；未知名称原样返回。
    public static func displayName(for internalName: String) -> String {
        switch internalName {
        case "ascii_mode":
            return "中/英"
        case "emoji":
            return "Emoji"
        case "full_shape":
            return "全/半角"
        case "ascii_punct":
            return "中/英标点"
        case "simplification":
            return "简/繁"
        case "traditionalization":
            return "繁/简"
        default:
            return internalName
        }
    }
}
