// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Rime 运行期目录约定（P8 预编译模式）。
///
/// 词库不再由 App 在设备上部署：构建期由 CI 用 librime 编译好 `build/`，随
/// IPA 放进 `RimeShared/build/`。这里只负责确定 `user_data_dir`：
///
/// ```
/// <group>/Rime/              App Group 可用时键盘扩展的 user_data_dir
/// <appSupport>/Rime/         主 App / 扩展自身沙盒里的 user_data_dir
/// ```
public struct RimePaths: Hashable, Sendable {

    /// App Group 容器根目录；未解析到可用容器时为 nil。
    public let appGroupContainer: URL?

    /// 当前进程沙盒的 `Library/Application Support`。
    public let appSupportDirectory: URL

    public init(appGroupContainer: URL? = nil, appSupportDirectory: URL) {
        self.appGroupContainer = appGroupContainer
        self.appSupportDirectory = appSupportDirectory
    }

    /// `<group>/Rime`；App Group 不可用时为 nil。
    public var appGroupRimeDir: URL? {
        appGroupContainer?.appendingPathComponent(AppGroup.rimeUserDirectoryName, isDirectory: true)
    }

    /// `<appSupport>/Rime`，进程自身沙盒里的 `user_data_dir`。
    public var localRimeDir: URL {
        appSupportDirectory.appendingPathComponent(AppGroup.rimeUserDirectoryName, isDirectory: true)
    }

    /// 键盘扩展的 `user_data_dir`：App Group 可用时用 `<group>/Rime`
    ///（便于将来在 App 与键盘间共享用户词库），否则退回扩展自己的沙盒目录。
    public var keyboardUserDataDir: URL {
        appGroupRimeDir ?? localRimeDir
    }
}
