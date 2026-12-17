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

    public init(identifier: String?, containerURL: URL?) {
        self.identifier = identifier
        self.containerURL = containerURL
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
/// 侧载工具重签名会改写 entitlements 并写入 `ALTAppGroups`，因此不能假设
/// 固定标识符可访问容器。这里按 ``AppGroup/resolveIdentifier(infoDictionary:defaultIdentifier:)``
/// 的候选顺序逐个探测 `containerURL(forSecurityApplicationGroupIdentifier:)`，
/// 取第一个可用项；App 与扩展统一调用，避免两边解析结果不一致。
public enum AppGroupContainerResolver {

    /// 按候选顺序探测第一个可用容器（同时返回实际分组标识符）。
    public static func resolve(infoDictionary: [String: Any]? = Bundle.main.infoDictionary,
                               defaultIdentifier: String = AppGroup.appGroupIdentifier,
                               fileManager: FileManager = .default) -> ResolvedAppGroup {
        let candidates = AppGroup.resolveIdentifier(infoDictionary: infoDictionary,
                                                    defaultIdentifier: defaultIdentifier)
        for identifier in candidates {
            if let containerURL = fileManager.containerURL(
                forSecurityApplicationGroupIdentifier: identifier
            ) {
                return ResolvedAppGroup(identifier: identifier, containerURL: containerURL)
            }
        }
        return ResolvedAppGroup(identifier: nil, containerURL: nil)
    }
}
