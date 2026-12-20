// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 主 App 与键盘扩展共享的常量。
///
/// 与 `ios/MyTrime/MyTrime.entitlements`、`ios/MyTrimeKeyboard/MyTrimeKeyboard.entitlements`
/// 中的 `com.apple.security.application-groups` 必须保持一致。
public enum AppGroup {
    /// 默认 App Group 标识符（未签名/官方签名构建设置的候选之一）。
    public static let appGroupIdentifier = "group.com.my15sir.mytrime"

    /// 侧载工具（AltStore / SideStore）重签名后写入 Info.plist 的实际分组列表。
    public static let altAppGroupsInfoKey = "ALTAppGroups"

    /// 构建期由 xcconfig 写入 Info.plist 的自定义分组键（如 `$(MYTRIME_APP_GROUP_ID)`）。
    public static let identifierInfoKey = "MyTrimeAppGroupIdentifier"

    /// 未签名原始分组的特征片段：侧载重签名后带 Team ID 的标识仍包含它。
    public static let preferredIdentifierFragment = "com.my15sir.mytrime"

    /// 按优先级解析 App Group 候选标识符（去重保序）。
    ///
    /// 顺序：`entitlementGroups`（签名里读到的真实分组）中包含 `com.my15sir.mytrime` 的项
    /// → `entitlementGroups` 的其余项 → `ALTAppGroups` 中包含 `com.my15sir.mytrime` 的项
    /// → `ALTAppGroups` 的其余项 → 由 `appBundleIdentifier` 推导的 `group.<bundleId>`
    /// → Info.plist 的 `MyTrimeAppGroupIdentifier` → `defaultIdentifier`。
    /// 空字符串与重复项会被跳过；候选的实际可用性由宿主用
    /// `containerURL(forSecurityApplicationGroupIdentifier:)` 逐个探测。
    public static func resolveIdentifier(infoDictionary: [String: Any]?,
                                         defaultIdentifier: String,
                                         entitlementGroups: [String] = [],
                                         appBundleIdentifier: String? = nil) -> [String] {
        var candidates: [String] = []
        var seen = Set<String>()

        func append(_ candidate: String) {
            guard !candidate.isEmpty, seen.insert(candidate).inserted else { return }
            candidates.append(candidate)
        }

        // 1. 进程签名里的真实分组（Sideloadly 改写后的权威来源）。
        for identifier in entitlementGroups where identifier.contains(preferredIdentifierFragment) {
            append(identifier)
        }
        for identifier in entitlementGroups where !identifier.contains(preferredIdentifierFragment) {
            append(identifier)
        }

        // 2. 侧载工具（AltStore / SideStore）写入 Info.plist 的 ALTAppGroups。
        let altGroups = (infoDictionary?[altAppGroupsInfoKey] as? [Any] ?? [])
            .compactMap { $0 as? String }
        for identifier in altGroups where identifier.contains(preferredIdentifierFragment) {
            append(identifier)
        }
        for identifier in altGroups where !identifier.contains(preferredIdentifierFragment) {
            append(identifier)
        }

        // 3. 由 Bundle ID 推导（Sideloadly 加 Team 后缀且不写 ALTAppGroups）。
        if let appBundleIdentifier {
            for identifier in AppGroupEntitlements.derivedGroupCandidates(
                appBundleIdentifier: appBundleIdentifier
            ) {
                append(identifier)
            }
        }

        // 4. 构建期写入 Info.plist 的自定义键。
        if let custom = infoDictionary?[identifierInfoKey] as? String {
            append(custom)
        }
        append(defaultIdentifier)
        return candidates
    }

    /// App Group 容器内 librime 的 `user_data_dir` 目录名。
    public static let rimeUserDirectoryName = "Rime"

    /// 主 App 与键盘扩展共享的 `UserDefaults` 键：当前选中的输入方案。
    ///
    /// 写入的是 `schema_id`（如 `double_pinyin_flypy`），不是显示名。
    public static let selectedSchemaIdKey = "selectedSchemaId"

    /// 未做选择时的默认方案：小鹤双拼。
    ///
    /// iOS 精简数据集（`ios/RimeData/default.yaml`）的 `schema_list` 只有
    /// `double_pinyin_flypy`、`tigress` 两项，第一项即默认。
    public static let defaultSchemaId = "double_pinyin_flypy"

    /// App Group 不可用时（未签名构建 / 缺 entitlement）的降级目录名，
    /// 位于 App 沙盒 `Library/Application Support/` 下。
    public static let fallbackDirectoryName = "AppGroupFallback"
}
