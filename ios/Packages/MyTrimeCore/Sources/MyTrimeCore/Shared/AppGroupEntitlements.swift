// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 从进程自身的签名数据里读出真实的 App Group 标识符（P7）。
///
/// 背景：Sideloadly 用免费账号侧载时会改写 Bundle ID（加 Team 后缀）并把 App Group
/// 改写成别的标识，但**不写** Info.plist 的 `ALTAppGroups`。此时唯一可靠的事实来源
/// 是进程自身签名里携带的 entitlements：
/// - ad-hoc / codesign 签名：entitlements XML 嵌在可执行文件尾部（`LC_CODE_SIGNATURE`）；
/// - 真机描述文件：`embedded.mobileprovision`（CMS 二进制）中间夹着一段 XML plist，
///   根字典的 `Entitlements` 子字典里才是 `com.apple.security.application-groups`。
///
/// 这里只做纯数据解析（Linux 可单测），不碰 Bundle / 文件系统；运行时读取在
/// `RimeBridge.AppGroupContainerResolver`。
public enum AppGroupEntitlements {

    /// entitlements 里 App Group 的键名。
    public static let applicationGroupsKey = "com.apple.security.application-groups"

    /// mobileprovision 描述文件里承载 entitlements 的子字典键名。
    public static let entitlementsKey = "Entitlements"

    /// plist 片段的起始标记（XML 声明头与 `<plist` 根标签）。
    private static let openMarkers: [Data] = [
        Data("<?xml".utf8),
        Data("<plist".utf8),
    ]

    /// plist 片段的结束标记。
    private static let closeMarker = Data("</plist>".utf8)

    /// 在签名数据（可执行文件尾部片段 / mobileprovision）中查找所有 plist 片段，
    /// 逐个解析并收集 App Group 标识符（去重保序）。
    ///
    /// 片段可以是完整的 `<?xml … </plist>`，也可以是省略 XML 声明、以 `<plist`
    /// 开头的片段；解析失败的片段被跳过，对任意二进制垃圾都不会崩溃或抛错。
    public static func applicationGroups(fromSignedData data: Data) -> [String] {
        guard !data.isEmpty else { return [] }

        var groups: [String] = []
        var seen = Set<String>()
        var searchStart = data.startIndex

        while searchStart < data.endIndex {
            // 取当前位置之后最早的起始标记（`<?xml` 与 `<plist` 取更靠前者）。
            var start: Data.Index?
            for marker in openMarkers {
                guard let range = data.range(of: marker,
                                             options: [],
                                             in: searchStart..<data.endIndex) else { continue }
                if let current = start {
                    if range.lowerBound < current { start = range.lowerBound }
                } else {
                    start = range.lowerBound
                }
            }
            guard let fragmentStart = start else { break }
            guard let closeRange = data.range(of: closeMarker,
                                              options: [],
                                              in: fragmentStart..<data.endIndex) else {
                // 后面再没有 `</plist>`，剩余字节不可能构成完整片段。
                break
            }

            let fragment = data.subdata(in: fragmentStart..<closeRange.upperBound)
            if let plist = try? PropertyListSerialization.propertyList(from: fragment,
                                                                      options: [],
                                                                      format: nil) {
                collectApplicationGroups(from: plist, into: &groups, seen: &seen)
                searchStart = closeRange.upperBound
            } else {
                // 这个起始标记（例如二进制垃圾里的随机 `<?xml`）解析失败：
                // 前进一个字节，让后面的 `<plist` 仍有机会被单独尝试。
                searchStart = fragmentStart + 1
            }
        }
        return groups
    }

    /// 由 App（或扩展）Bundle ID 推导侧载重签名后的 App Group 候选（`group.<bundleId>`）。
    ///
    /// 扩展进程传自身 ID（`<主 App ID>.keyboard`）时先去掉 `.keyboard` 后缀，
    /// 保证 App 与扩展推导出同一个主 App 分组。
    public static func derivedGroupCandidates(appBundleIdentifier: String) -> [String] {
        var bundleIdentifier = appBundleIdentifier
        let extensionSuffix = ".keyboard"
        if bundleIdentifier.hasSuffix(extensionSuffix) {
            bundleIdentifier = String(bundleIdentifier.dropLast(extensionSuffix.count))
        }
        guard !bundleIdentifier.isEmpty else { return [] }
        return ["group." + bundleIdentifier]
    }

    // MARK: - 私有

    /// 从解析出的 plist 根对象里收集 App Group。
    ///
    /// 两种真实形态：
    /// - codesign entitlements：根字典直接含 `com.apple.security.application-groups`；
    /// - mobileprovision：根字典含 `Entitlements` 子字典，子字典里才是同名键。
    private static func collectApplicationGroups(from plist: Any,
                                                 into groups: inout [String],
                                                 seen: inout Set<String>) {
        guard let dictionary = plist as? [String: Any] else { return }
        appendStrings(dictionary[applicationGroupsKey], into: &groups, seen: &seen)
        if let entitlements = dictionary[entitlementsKey] as? [String: Any] {
            appendStrings(entitlements[applicationGroupsKey], into: &groups, seen: &seen)
        }
    }

    private static func appendStrings(_ value: Any?,
                                      into groups: inout [String],
                                      seen: inout Set<String>) {
        guard let array = value as? [Any] else { return }
        for case let identifier as String in array {
            guard !identifier.isEmpty, seen.insert(identifier).inserted else { continue }
            groups.append(identifier)
        }
    }
}
