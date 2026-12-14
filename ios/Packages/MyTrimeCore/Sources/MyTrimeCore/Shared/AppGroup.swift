// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 主 App 与键盘扩展共享的常量。
///
/// 与 `ios/MyTrime/MyTrime.entitlements`、`ios/MyTrimeKeyboard/MyTrimeKeyboard.entitlements`
/// 中的 `com.apple.security.application-groups` 必须保持一致。
public enum AppGroup {
    /// App Group 标识符。
    public static let appGroupIdentifier = "group.com.my15sir.mytrime"

    /// App Group 容器内 librime 的 `user_data_dir` 目录名。
    public static let rimeUserDirectoryName = "Rime"

    /// 主 App 与键盘扩展共享的 `UserDefaults` 键：当前选中的输入方案。
    ///
    /// 写入的是 `schema_id`（如 `PY_c`），不是显示名。
    public static let selectedSchemaIdKey = "selectedSchemaId"

    /// 未做选择时的默认方案（`default.yaml` 的 `schema_list` 里排第二，
    /// 但 MyTrime 面向全拼用户，默认给 PY_c）。
    public static let defaultSchemaId = "PY_c"

    /// App Group 不可用时（未签名构建 / 缺 entitlement）的降级目录名，
    /// 位于 App 沙盒 `Library/Application Support/` 下。
    public static let fallbackDirectoryName = "AppGroupFallback"
}
