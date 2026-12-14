// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 部署相关的全部目录约定。
///
/// 所有属性都是纯计算（只做路径拼接），**不访问文件系统**，因此可以在 Linux
/// 单测里用任意假路径构造。
///
/// 目录布局（`<group>` = App Group 容器，`<appSupport>` = 主 App 沙盒
/// `Library/Application Support`）：
///
/// ```
/// <group>/Rime/                    键盘扩展的 user_data_dir（只读共享）
/// <group>/Rime/build/              部署产物（*.schema.yaml / *.prism.bin ...）
/// <group>/Rime/.mytrime-deploy.json 部署版本戳
/// <group>/Rime/build.new/          commit 期间的临时目录
/// <group>/Rime/build.old/          commit 期间的旧目录（用于回滚）
/// <appSupport>/Rime.staging/       主 App 部署用的 user_data_dir
/// <appSupport>/Rime.staging/build/ 部署产物（部署成功后才替换进 App Group）
/// ```
///
/// 之所以把主 App 的 `user_data_dir` 直接设为 staging 目录：librime 的
/// `setup()` 在进程内只能生效一次，部署与部署后的会话必须共用同一个
/// `user_data_dir`（见 ``RimeDeployer``）。
public struct RimePaths: Hashable, Sendable {

    /// App Group 容器根目录（`FileManager.containerURL(forSecurityApplicationGroupIdentifier:)`）。
    public let appGroupContainer: URL

    /// 主 App 沙盒的 `Library/Application Support`。
    public let appSupportDirectory: URL

    public init(appGroupContainer: URL, appSupportDirectory: URL) {
        self.appGroupContainer = appGroupContainer
        self.appSupportDirectory = appSupportDirectory
    }

    /// `<group>/Rime`，扩展使用的 `user_data_dir`。
    public var appGroupRimeDir: URL {
        appGroupContainer.appendingPathComponent(AppGroup.rimeUserDirectoryName, isDirectory: true)
    }

    /// `<group>/Rime/build`，扩展读取的部署产物目录。
    public var appGroupBuildDir: URL {
        appGroupRimeDir.appendingPathComponent("build", isDirectory: true)
    }

    /// `<group>/Rime/build.new`，commit 期间的暂存目录（成功后改名为 `build`）。
    public var appGroupBuildNewDir: URL {
        appGroupRimeDir.appendingPathComponent("build.new", isDirectory: true)
    }

    /// `<group>/Rime/build.old`，commit 期间保留的旧目录（失败时回滚）。
    public var appGroupBuildOldDir: URL {
        appGroupRimeDir.appendingPathComponent("build.old", isDirectory: true)
    }

    /// `<appSupport>/Rime.staging`，主 App 部署用的 `user_data_dir`。
    public var stagingRimeDir: URL {
        appSupportDirectory.appendingPathComponent("Rime.staging", isDirectory: true)
    }

    /// `<appSupport>/Rime.staging/build`，部署产物先在沙盒里编译完成。
    public var stagingBuildDir: URL {
        stagingRimeDir.appendingPathComponent("build", isDirectory: true)
    }

    /// `<group>/Rime/.mytrime-deploy.json`，部署版本戳。
    public var stampFile: URL {
        appGroupRimeDir.appendingPathComponent(RimePaths.stampFileName)
    }

    /// 版本戳文件名（不含目录）。放在 `Rime/` 里而不是 `build/` 里，
    /// 因为 `build/` 会被整目录替换。
    public static let stampFileName = ".mytrime-deploy.json"
}
