// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MyTrimeCore
import RimeBridge

/// 主 App 的运行时环境：App Group 容器、部署路径、共享数据目录、版本号。
///
/// 之所以集中解析一次：`containerURL(forSecurityApplicationGroupIdentifier:)`
/// 在未签名构建（模拟器、无 entitlement）下返回 nil，必须有一个明确的降级
/// 路径，而且这个降级事实要能在 UI 上提示用户（否则键盘读不到词库，用户
/// 只会看到“键盘没反应”）。
struct DeploymentEnvironment {

    /// 部署路径（App Group + 沙盒 Application Support）。
    let paths: RimePaths
    /// App bundle 里的 `RimeShared`（共享数据）；取不到时为 nil。
    let sharedDataDir: URL?
    /// App Group 是否可用（entitlement 生效）。
    let isAppGroupAvailable: Bool
    /// 实际探测可用的 App Group 标识符（侧载重签名后可能带 Team ID）；不可用时为 nil。
    let appGroupIdentifier: String?
    /// 从进程自身签名（entitlements / embedded.mobileprovision）读到的 App Group（P7）。
    let entitlementGroups: [String]
    /// App Group 解析器按序尝试过的全部候选标识符（诊断展示用）。
    let triedCandidates: [String]
    let appVersion: String
    let appBuild: String

    static func resolve(fileManager: FileManager = .default) -> DeploymentEnvironment {
        let bundle = Bundle.main
        let appVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let appBuild = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"

        let appSupport = (try? fileManager.url(for: .applicationSupportDirectory,
                                              in: .userDomainMask,
                                              appropriateFor: nil,
                                              create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("ApplicationSupport", isDirectory: true)
        try? fileManager.createDirectory(at: appSupport, withIntermediateDirectories: true)

        let resolvedGroup = AppGroupContainerResolver.resolve(
            infoDictionary: bundle.infoDictionary,
            defaultIdentifier: AppGroup.appGroupIdentifier,
            fileManager: fileManager
        )
        let container = resolvedGroup.containerURL
        let isAppGroupAvailable = container != nil
        let containerURL: URL
        if let container {
            containerURL = container
        } else {
            // 未签名构建：退回到 App 沙盒，键盘扩展读不到，但主 App 自身
            // 的部署流程仍然可跑（用于开发与截图）。
            containerURL = appSupport.appendingPathComponent(AppGroup.fallbackDirectoryName,
                                                            isDirectory: true)
            try? fileManager.createDirectory(at: containerURL, withIntermediateDirectories: true)
        }

        return DeploymentEnvironment(
            paths: RimePaths(appGroupContainer: containerURL, appSupportDirectory: appSupport),
            sharedDataDir: bundle.url(forResource: "RimeShared", withExtension: nil),
            isAppGroupAvailable: isAppGroupAvailable,
            appGroupIdentifier: resolvedGroup.identifier,
            entitlementGroups: resolvedGroup.entitlementGroups,
            triedCandidates: resolvedGroup.triedCandidates,
            appVersion: appVersion,
            appBuild: appBuild
        )
    }

    /// SwiftUI 预览用：没有共享数据，`start()` 不会触发任何部署。
    static var preview: DeploymentEnvironment {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("mytrime-preview", isDirectory: true)
        return DeploymentEnvironment(
            paths: RimePaths(appGroupContainer: root.appendingPathComponent("group", isDirectory: true),
                             appSupportDirectory: root.appendingPathComponent("appSupport", isDirectory: true)),
            sharedDataDir: nil,
            isAppGroupAvailable: false,
            appGroupIdentifier: nil,
            entitlementGroups: [],
            triedCandidates: [],
            appVersion: "0.1.0",
            appBuild: "1"
        )
    }
}
