// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MyTrimeCore

/// 采集主 App 侧的诊断事实（Bundle / 文件系统），交给 MyTrimeCore 的
/// ``DiagnosticsReport`` 做判定与文本格式化（那部分可在 Linux 单测）。
///
/// 只在主 App 里调用：键盘扩展内不允许访问 `Bundle.main.builtInPlugInsURL`
/// 之外的宿主信息，也没有 UIPasteboard 需求。
@MainActor
enum DiagnosticsCollector {

    /// 采集当前 App 的诊断信息。
    static func collect(environment: AppEnvironment,
                        bundle: Bundle = .main) -> DiagnosticsReport {
        let altAppGroups = (bundle.infoDictionary?[AppGroup.altAppGroupsInfoKey] as? [Any] ?? [])
            .compactMap { $0 as? String }

        let writable: Bool?
        if let container = environment.paths.appGroupContainer {
            writable = isWritable(directory: container)
        } else {
            writable = nil
        }

        let prebuiltFileCount: Int?
        if let sharedDataDir = environment.sharedDataDir {
            let buildDir = sharedDataDir.appendingPathComponent("build", isDirectory: true)
            prebuiltFileCount = PrebuiltDataInfo.inspect(buildDir: buildDir)?.fileCount
        } else {
            prebuiltFileCount = nil
        }

        return DiagnosticsReport(
            appBundleIdentifier: bundle.bundleIdentifier ?? "未知",
            keyboardExtensions: keyboardExtensionDescriptors(bundle: bundle),
            appGroupIdentifier: environment.appGroupIdentifier,
            appGroupWritable: writable,
            altAppGroups: altAppGroups,
            entitlementGroups: environment.entitlementGroups,
            triedCandidates: environment.triedCandidates,
            prebuiltDataFileCount: prebuiltFileCount
        )
    }

    /// 枚举 `Bundle.main.builtInPlugInsURL` 下的 `.appex`，读出 Bundle ID 与扩展点。
    ///
    /// 侧载工具（Sideloadly 等）重签名时可能把 PlugIns 里的扩展整个删掉，
    /// 此时这里返回空数组，界面显示 ``DiagnosticsReport/missingExtensionMessage``。
    static func keyboardExtensionDescriptors(bundle: Bundle) -> [KeyboardExtensionDescriptor] {
        guard let pluginsURL = bundle.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(
                  at: pluginsURL,
                  includingPropertiesForKeys: nil,
                  options: [.skipsHiddenFiles]
              ) else {
            return []
        }
        return items
            .filter { $0.pathExtension == "appex" }
            .compactMap { url -> KeyboardExtensionDescriptor? in
                let extBundle = Bundle(url: url)
                let identifier = extBundle?.bundleIdentifier
                    ?? url.deletingPathExtension().lastPathComponent
                let extensionInfo = extBundle?.infoDictionary?["NSExtension"] as? [String: Any]
                let point = extensionInfo?["NSExtensionPointIdentifier"] as? String ?? "未知"
                return KeyboardExtensionDescriptor(bundleIdentifier: identifier,
                                                   extensionPointIdentifier: point)
            }
            .sorted { $0.bundleIdentifier < $1.bundleIdentifier }
    }

    /// 容器是否可写：写入再删除一个临时文件（不能只看目录是否存在）。
    static func isWritable(directory: URL) -> Bool {
        let probe = directory.appendingPathComponent(".mytrime-diagnostics-\(UUID().uuidString)")
        do {
            try Data("ok".utf8).write(to: probe)
            try FileManager.default.removeItem(at: probe)
            return true
        } catch {
            return false
        }
    }
}
