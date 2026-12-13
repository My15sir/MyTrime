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
}
