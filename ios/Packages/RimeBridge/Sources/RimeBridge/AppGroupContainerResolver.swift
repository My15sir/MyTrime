// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MyTrimeCore

/// 实际可用的 App Group（容器 URL 与解析出的标识符）。
public struct ResolvedAppGroup: Sendable {
    /// `containerURL` 非 nil 的候选分组标识符；不可用时为 nil。
    public let identifier: String?
    /// App Group 容器目录；不可用时为 nil。
    public let containerURL: URL?
    /// 按顺序尝试过的全部候选标识符（诊断展示用）。
    public let triedCandidates: [String]
    /// 从进程自身签名（entitlements / `embedded.mobileprovision`）读到的 App Group。
    public let entitlementGroups: [String]

    public init(identifier: String?,
                containerURL: URL?,
                triedCandidates: [String] = [],
                entitlementGroups: [String] = []) {
        self.identifier = identifier
        self.containerURL = containerURL
        self.triedCandidates = triedCandidates
        self.entitlementGroups = entitlementGroups
    }

    public var isAvailable: Bool { containerURL != nil }

    /// 用解析出的实际分组标识符创建 `UserDefaults`；不可用时为 nil。
    public func makeUserDefaults() -> UserDefaults? {
        guard let identifier else { return nil }
        return UserDefaults(suiteName: identifier)
    }
}

/// 主 App 与键盘扩展共用的 App Group 解析入口。
///
/// 侧载工具重签名会改写 entitlements（Sideloadly 还会改写 Bundle ID 并**不写**
/// `ALTAppGroups`），因此不能假设固定标识符可访问容器。这里先从进程自身签名里
/// 读出真实 App Group（`embedded.mobileprovision` + 自身可执行文件尾部 1MB 的
/// codesign entitlements），再按
/// ``AppGroup/resolveIdentifier(infoDictionary:defaultIdentifier:entitlementGroups:appBundleIdentifier:)``
/// 的候选顺序逐个探测 `containerURL(forSecurityApplicationGroupIdentifier:)`，
/// 取第一个可用项；App 与扩展统一调用，避免两边解析结果不一致。
public enum AppGroupContainerResolver {

    /// 可执行文件尾部扫描范围：codesign 签名（含 entitlements XML）在文件尾部。
    static let signedTailLimit = 1 << 20

    /// 按候选顺序探测第一个可用容器（同时返回实际分组标识符）。
    ///
    /// - Parameters:
    ///   - infoDictionary: 默认为 `nil`，表示读取 `bundle.infoDictionary`。
    ///   - defaultIdentifier: 兜底分组常量。
    ///   - fileManager: 用于 `containerURL` 探测。
    ///   - bundle: 当前进程的 Bundle（扩展进程传 `Bundle.main` 即扩展 bundle）。
    public static func resolve(infoDictionary: [String: Any]? = nil,
                               defaultIdentifier: String = AppGroup.appGroupIdentifier,
                               fileManager: FileManager = .default,
                               bundle: Bundle = .main) -> ResolvedAppGroup {
        let info = infoDictionary ?? bundle.infoDictionary
        let entitlementGroups = entitlementGroups(bundle: bundle)
        let candidates = AppGroup.resolveIdentifier(
            infoDictionary: info,
            defaultIdentifier: defaultIdentifier,
            entitlementGroups: entitlementGroups,
            appBundleIdentifier: bundle.bundleIdentifier
        )

        // 探测全部候选（每个 `containerURL` 调用都很轻）以完整记录“尝试过的候选”，
        // 取第一个可用项作为结果。
        var tried: [String] = []
        var availableIdentifier: String?
        var availableURL: URL?
        for identifier in candidates {
            tried.append(identifier)
            guard availableIdentifier == nil else { continue }
            if let containerURL = fileManager.containerURL(
                forSecurityApplicationGroupIdentifier: identifier
            ) {
                availableIdentifier = identifier
                availableURL = containerURL
            }
        }
        return ResolvedAppGroup(identifier: availableIdentifier,
                                containerURL: availableURL,
                                triedCandidates: tried,
                                entitlementGroups: entitlementGroups)
    }

    // MARK: - 签名读取

    /// 读取进程自身签名中的 App Group（去重保序）。
    ///
    /// 1. `embedded.mobileprovision`：先读自身 bundle 内的；扩展 bundle 读不到时
    ///    再试主 App 的（扩展 bundle 位于 `<主 App>.app/PlugIns/<扩展>.appex`，上两级即主 App）；
    /// 2. 自身可执行文件：`Data(contentsOf:options: .alwaysMapped)` 映射后只扫末尾 1MB，
    ///    避免扩展进程的内存峰值。
    static func entitlementGroups(bundle: Bundle) -> [String] {
        var groups: [String] = []
        var seen = Set<String>()

        func append(_ found: [String]) {
            for identifier in found where !identifier.isEmpty && seen.insert(identifier).inserted {
                groups.append(identifier)
            }
        }

        for url in mobileProvisionURLs(bundle: bundle) {
            guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { continue }
            append(AppGroupEntitlements.applicationGroups(fromSignedData: data))
        }

        if let executableURL = bundle.executableURL,
           let data = try? Data(contentsOf: executableURL, options: .alwaysMapped) {
            let tail = data.count > signedTailLimit ? data.suffix(signedTailLimit) : data
            append(AppGroupEntitlements.applicationGroups(fromSignedData: tail))
        }

        return groups
    }

    /// 可能的 `embedded.mobileprovision` 位置：自身 bundle → 主 App bundle（仅扩展）。
    static func mobileProvisionURLs(bundle: Bundle) -> [URL] {
        var urls: [URL] = []
        var seen = Set<String>()

        func append(_ url: URL?) {
            guard let url, seen.insert(url.standardizedFileURL.path).inserted else { return }
            urls.append(url)
        }

        append(bundle.url(forResource: "embedded", withExtension: "mobileprovision"))
        if bundle.bundleURL.pathExtension == "appex" {
            // `<主 App>.app/PlugIns/<扩展>.appex` 上两级即主 App bundle。
            let mainAppURL = bundle.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            append(mainAppURL.appendingPathComponent("embedded.mobileprovision"))
        }
        return urls
    }
}
