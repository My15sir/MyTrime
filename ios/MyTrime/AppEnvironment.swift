// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MyTrimeCore
import RimeBridge

/// 主 App 的运行时环境：App Group 探测结果、用户词库目录、共享数据目录。
///
/// P8 预编译模式：词库在构建期由 CI 用 librime 编译好，随 IPA 放进
/// `RimeShared/build/`。主 App 与键盘都不再部署；App Group 只是“将来共享
/// 用户词库”的可选能力，缺失时各自退回沙盒里的 `Application Support/Rime`。
struct AppEnvironment {

    /// 用户词库目录约定（App Group 可用与否决定键盘的 user_data_dir）。
    let paths: RimePaths
    /// App bundle 里的 `RimeShared`（源数据 + 预编译 `build/`）；取不到时为 nil。
    let sharedDataDir: URL?
    /// App Group 是否可用（entitlement 生效）。
    let isAppGroupAvailable: Bool
    /// 实际探测可用的 App Group 标识符（侧载重签名后可能带 Team ID）；不可用时为 nil。
    let appGroupIdentifier: String?
    /// 从进程自身签名（entitlements / embedded.mobileprovision）读到的 App Group（P7）。
    let entitlementGroups: [String]
    /// App Group 解析器按序尝试过的全部候选标识符（诊断展示用）。
    let triedCandidates: [String]

    static func resolve(fileManager: FileManager = .default) -> AppEnvironment {
        let bundle = Bundle.main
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

        return AppEnvironment(
            paths: RimePaths(appGroupContainer: container, appSupportDirectory: appSupport),
            sharedDataDir: bundle.url(forResource: "RimeShared", withExtension: nil),
            isAppGroupAvailable: container != nil,
            appGroupIdentifier: resolvedGroup.identifier,
            entitlementGroups: resolvedGroup.entitlementGroups,
            triedCandidates: resolvedGroup.triedCandidates
        )
    }

    /// SwiftUI 预览用：没有共享数据，引擎状态会显示失败原因。
    static var preview: AppEnvironment {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("mytrime-preview", isDirectory: true)
        return AppEnvironment(
            paths: RimePaths(appGroupContainer: nil,
                             appSupportDirectory: root.appendingPathComponent("appSupport", isDirectory: true)),
            sharedDataDir: nil,
            isAppGroupAvailable: false,
            appGroupIdentifier: nil,
            entitlementGroups: [],
            triedCandidates: []
        )
    }
}
