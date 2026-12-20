// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 随 App 打包的一个 `.appex` 描述（只保留诊断需要的字段）。
public struct KeyboardExtensionDescriptor: Equatable, Sendable {
    public let bundleIdentifier: String
    public let extensionPointIdentifier: String

    public init(bundleIdentifier: String, extensionPointIdentifier: String) {
        self.bundleIdentifier = bundleIdentifier
        self.extensionPointIdentifier = extensionPointIdentifier
    }
}

/// 扩展注册诊断（P6）。
///
/// 侧载（Sideloadly / AltStore 等）常出现“App 能装、设置里没有键盘项”，原因集中在：
/// 扩展被重签名工具移除、扩展 Bundle ID 与主 App 不再有前缀关系、
/// App Group 不可用或不可写。这里把可 Linux 单测的判定与文本格式化收进
/// MyTrimeCore，宿主（主 App）只负责采集 Bundle / 文件系统事实。
public struct DiagnosticsReport: Equatable, Sendable {

    /// 键盘扩展的 `NSExtensionPointIdentifier`。
    public static let keyboardExtensionPointIdentifier = "com.apple.keyboard-service"

    /// 没找到任何 `.appex` 时的提示。
    public static let missingExtensionMessage = "未找到键盘扩展（侧载工具可能移除了扩展）"

    /// 扩展 Bundle ID 与主 App 不匹配时的提示。
    public static let bundleIdentifierMismatchMessage = "扩展 ID 与主 App 不匹配，系统不会注册键盘"

    public var appBundleIdentifier: String
    public var keyboardExtensions: [KeyboardExtensionDescriptor]
    /// 实际可用的 App Group 标识符；`nil` 表示一个都不可用（未签名 / 缺 entitlement）。
    public var appGroupIdentifier: String?
    /// App Group 容器是否可写（写入并删除一个临时文件）；`nil` 表示没有容器可测。
    public var appGroupWritable: Bool?
    /// 侧载工具写入 Info.plist 的 `ALTAppGroups`（没有则为空）。
    public var altAppGroups: [String]
    /// 从进程自身签名（可执行文件 entitlements / `embedded.mobileprovision`）读到的
    /// App Group（没有则为空）。
    public var entitlementGroups: [String]
    /// App Group 解析器按序尝试过的全部候选标识符。
    public var triedCandidates: [String]
    /// 预编译词库 `RimeShared/build` 的文件数；`nil` 表示目录缺失。
    public var prebuiltDataFileCount: Int?

    public init(appBundleIdentifier: String,
                keyboardExtensions: [KeyboardExtensionDescriptor],
                appGroupIdentifier: String? = nil,
                appGroupWritable: Bool? = nil,
                altAppGroups: [String] = [],
                entitlementGroups: [String] = [],
                triedCandidates: [String] = [],
                prebuiltDataFileCount: Int? = nil) {
        self.appBundleIdentifier = appBundleIdentifier
        self.keyboardExtensions = keyboardExtensions
        self.appGroupIdentifier = appGroupIdentifier
        self.appGroupWritable = appGroupWritable
        self.altAppGroups = altAppGroups
        self.entitlementGroups = entitlementGroups
        self.triedCandidates = triedCandidates
        self.prebuiltDataFileCount = prebuiltDataFileCount
    }

    /// 扩展 Bundle ID 是否挂在主 App 之下（`<app>.<suffix>`）。
    ///
    /// iOS 要求 App Extension 的 Bundle ID 以宿主 App 的 Bundle ID 加 `.` 为前缀；
    /// 侧载工具改签名时若把两者改得互不相关，系统会静默忽略该扩展。
    public static func extensionMatchesApp(appBundleIdentifier: String,
                                           extensionBundleIdentifier: String) -> Bool {
        guard !appBundleIdentifier.isEmpty, !extensionBundleIdentifier.isEmpty else { return false }
        return extensionBundleIdentifier.hasPrefix(appBundleIdentifier + ".")
    }

    /// 前缀校验不通过的扩展 Bundle ID。
    public var mismatchedExtensionIdentifiers: [String] {
        keyboardExtensions
            .map(\.bundleIdentifier)
            .filter { !Self.extensionMatchesApp(appBundleIdentifier: appBundleIdentifier,
                                                extensionBundleIdentifier: $0) }
    }

    /// 是否至少打包了一个键盘扩展（`com.apple.keyboard-service`）。
    public var hasKeyboardExtension: Bool {
        keyboardExtensions.contains {
            $0.extensionPointIdentifier == Self.keyboardExtensionPointIdentifier
        }
    }

    /// 诊断文本（“复制诊断信息”按钮复制的就是它）。
    public func formattedText() -> String {
        var lines: [String] = ["MyTrime 诊断信息"]

        lines.append("主 App Bundle ID：\(appBundleIdentifier)")

        if keyboardExtensions.isEmpty {
            lines.append("键盘扩展：\(Self.missingExtensionMessage)")
        } else {
            for ext in keyboardExtensions {
                lines.append("键盘扩展：\(ext.bundleIdentifier)（\(ext.extensionPointIdentifier)）")
            }
        }

        let mismatched = mismatchedExtensionIdentifiers
        if keyboardExtensions.isEmpty {
            lines.append("扩展 ID 校验：无扩展可校验")
        } else if mismatched.isEmpty {
            lines.append("扩展 ID 校验：通过（以主 App Bundle ID 为前缀）")
        } else {
            lines.append("扩展 ID 校验：失败 —— \(Self.bundleIdentifierMismatchMessage)（\(mismatched.joined(separator: ", "))）")
        }

        if let appGroupIdentifier {
            let writableText: String
            switch appGroupWritable {
            case .some(true): writableText = "容器可写"
            case .some(false): writableText = "容器不可写"
            case .none: writableText = "容器未探测"
            }
            lines.append("App Group：\(appGroupIdentifier)（\(writableText)）")
        } else {
            lines.append("App Group：未解析到可用容器（未签名或缺 entitlement）")
        }

        if altAppGroups.isEmpty {
            lines.append("ALTAppGroups：无")
        } else {
            lines.append("ALTAppGroups：\(altAppGroups.joined(separator: ", "))")
        }

        if entitlementGroups.isEmpty {
            lines.append("签名中的 App Group：无")
        } else {
            lines.append("签名中的 App Group：\(entitlementGroups.joined(separator: ", "))")
        }

        if triedCandidates.isEmpty {
            lines.append("尝试过的候选：无")
        } else {
            lines.append("尝试过的候选：\(triedCandidates.joined(separator: ", "))")
        }

        if let prebuiltDataFileCount {
            lines.append("预编译词库：\(prebuiltDataFileCount) 个文件")
        } else {
            lines.append("预编译词库：缺失")
        }

        return lines.joined(separator: "\n")
    }
}
