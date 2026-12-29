// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// `color_schemes.json` 的解析器与查询入口。
///
/// JSON 由 `ios/Scripts/gen-color-schemes.py` 从共享数据生成（原样搬运
/// `preset_color_schemes` 与 `fallback_colors`，不做补全）。补齐规则在这里：
///
/// 1. 方案自身有该字段 → 用它；
/// 2. 否则按 `fallback_colors` 的映射（如 `candidate_text_color → text_color`）
///    在同一方案内继续找（带深度上限，防环）；
/// 3. 否则用 `default` 方案的同名字段；
/// 4. 否则用 ``ColorSchemeField/hardDefault``。
///
/// 之所以把补齐放在解析期而不是生成期：生成的 JSON 要能和 yaml 逐字段对账
/// （CI 会重新生成并 `git diff --exit-code`），补全后的值会掩盖数据缺失。
public struct ColorSchemeStore {

    /// 兜底方案 id（数据里必然存在，见 `preset_color_schemes.default`）。
    public static let defaultSchemeId = "default"
    /// 资源文件名（主 App 与键盘扩展的 bundle 里各有一份，内容相同）。
    public static let resourceName = "color_schemes"
    /// `fallback_colors` 的递归上限，防御性写法（数据里只有一层）。
    private static let maxFallbackDepth = 8

    /// 全部方案（顺序与 JSON 一致，即按 id 排序）。
    public let schemes: [KeyboardColorScheme]

    /// 生成来源（yaml 相对路径），便于在“关于”页展示。
    public let generatedFrom: String

    private let rawSchemes: [String: RawScheme]
    private let fallbackColors: [String: String]

    // MARK: - 初始化

    public init(jsonData: Data) throws {
        let file: RawFile
        do {
            file = try JSONDecoder().decode(RawFile.self, from: jsonData)
        } catch {
            throw ColorSchemeStoreError.invalidJSON(underlying: error)
        }
        guard !file.schemes.isEmpty else {
            throw ColorSchemeStoreError.emptySchemeList
        }
        var raw: [String: RawScheme] = [:]
        raw.reserveCapacity(file.schemes.count)
        for scheme in file.schemes {
            raw[scheme.id] = scheme
        }
        guard raw[ColorSchemeStore.defaultSchemeId] != nil else {
            throw ColorSchemeStoreError.missingDefaultScheme
        }

        self.rawSchemes = raw
        self.fallbackColors = file.fallbackColors ?? [:]
        self.generatedFrom = file.generatedFrom ?? ""
        self.schemes = file.schemes.map { scheme in
            ColorSchemeStore.resolved(scheme,
                                      raw: raw,
                                      fallbackColors: file.fallbackColors ?? [:])
        }
    }

    /// 从 bundle 里的 `color_schemes.json` 加载。
    public static func load(bundle: Bundle = .main,
                            resourceName: String = ColorSchemeStore.resourceName) throws -> ColorSchemeStore {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json") else {
            throw ColorSchemeStoreError.resourceNotFound(resourceName: resourceName,
                                                         bundlePath: bundle.bundlePath)
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ColorSchemeStoreError.unreadableResource(url, underlying: error)
        }
        return try ColorSchemeStore(jsonData: data)
    }

    // MARK: - 查询

    public func scheme(id: String) -> KeyboardColorScheme? {
        schemes.first { $0.id == id }
    }

    /// 与给定方案配对的深色方案。
    ///
    /// 规则：方案自带 `dark_scheme` 就用它；否则找 `light_scheme == 本方案` 的
    /// 方案（数据里 `steam.light_scheme = default`）；都没有则返回方案自身。
    public func darkScheme(for schemeId: String) -> KeyboardColorScheme? {
        guard let base = scheme(id: schemeId) else { return nil }
        if let darkId = base.darkSchemeId, let dark = scheme(id: darkId) {
            return dark
        }
        if let partner = schemes.first(where: { $0.lightSchemeId == schemeId }) {
            return partner
        }
        return base
    }

    /// 与给定方案配对的浅色方案（`dark_scheme` 的反向查询）。
    public func lightScheme(for schemeId: String) -> KeyboardColorScheme? {
        guard let base = scheme(id: schemeId) else { return nil }
        if let lightId = base.lightSchemeId, let light = scheme(id: lightId) {
            return light
        }
        if let partner = schemes.first(where: { $0.darkSchemeId == schemeId }) {
            return partner
        }
        return base
    }

    /// 按系统外观挑方案：深色用 ``darkScheme(for:)``，浅色用方案本身。
    public func scheme(for schemeId: String, isDark: Bool) -> KeyboardColorScheme? {
        isDark ? darkScheme(for: schemeId) : scheme(id: schemeId)
    }

    // MARK: - 补齐

    private static func resolved(_ scheme: RawScheme,
                                 raw: [String: RawScheme],
                                 fallbackColors: [String: String]) -> KeyboardColorScheme {
        func value(_ field: ColorSchemeField) -> UInt32 {
            if let found = resolveInScheme(field: field.rawValue,
                                           scheme: scheme,
                                           fallbackColors: fallbackColors,
                                           depth: 0) {
                return found
            }
            if let defaultScheme = raw[ColorSchemeStore.defaultSchemeId],
               let found = resolveInScheme(field: field.rawValue,
                                           scheme: defaultScheme,
                                           fallbackColors: fallbackColors,
                                           depth: 0) {
                return found
            }
            return field.hardDefault
        }

        return KeyboardColorScheme(
            id: scheme.id,
            name: scheme.name ?? scheme.id,
            darkSchemeId: scheme.darkScheme,
            lightSchemeId: scheme.lightScheme,
            backColor: value(.backColor),
            candidateTextColor: value(.candidateTextColor),
            commentTextColor: value(.commentTextColor),
            hilitedCandidateTextColor: value(.hilitedCandidateTextColor),
            hilitedCandidateBackColor: value(.hilitedCandidateBackColor),
            textColor: value(.textColor),
            keyboardBackColor: value(.keyboardBackColor),
            keyBackColor: value(.keyBackColor),
            keyTextColor: value(.keyTextColor),
            hilitedKeyBackColor: value(.hilitedKeyBackColor),
            offKeyBackColor: value(.offKeyBackColor),
            offKeyTextColor: value(.offKeyTextColor),
            onKeyBackColor: value(.onKeyBackColor),
            onKeyTextColor: value(.onKeyTextColor),
            keySymbolColor: value(.keySymbolColor),
            customColors: scheme.customColors ?? [:]
        )
    }

    /// 在同一方案内按 `fallback_colors` 链查值。
    private static func resolveInScheme(field: String,
                                        scheme: RawScheme,
                                        fallbackColors: [String: String],
                                        depth: Int) -> UInt32? {
        if let value = scheme.colors[field] {
            return value
        }
        guard depth < maxFallbackDepth, let mapped = fallbackColors[field] else {
            return nil
        }
        return resolveInScheme(field: mapped,
                               scheme: scheme,
                               fallbackColors: fallbackColors,
                               depth: depth + 1)
    }

    // MARK: - JSON 结构

    private struct RawFile: Decodable {
        let schemaVersion: Int?
        let generatedFrom: String?
        let fallbackColors: [String: String]?
        let schemes: [RawScheme]
    }

    private struct RawScheme: Decodable {
        let id: String
        let name: String?
        let darkScheme: String?
        let lightScheme: String?
        /// 只含 yaml 里真实存在的字段（键名与 yaml 一致，snake_case）。
        let colors: [String: UInt32]
        /// 布局引用的自定义按键色（只含本方案自身定义的键）。
        let customColors: [String: UInt32]?

        private enum CodingKeys: String, CodingKey {
            case id
            case name
            case darkScheme
            case lightScheme
            case colors
            case customColors = "custom_colors"
        }
    }
}

/// 配色数据加载错误。
public enum ColorSchemeStoreError: Error, CustomStringConvertible {
    case invalidJSON(underlying: Error)
    case emptySchemeList
    case missingDefaultScheme
    case resourceNotFound(resourceName: String, bundlePath: String)
    case unreadableResource(URL, underlying: Error)

    public var description: String {
        switch self {
        case let .invalidJSON(underlying):
            return "配色 JSON 解析失败：\(underlying)"
        case .emptySchemeList:
            return "配色 JSON 里没有方案"
        case .missingDefaultScheme:
            return "配色 JSON 缺少 default 方案"
        case let .resourceNotFound(resourceName, bundlePath):
            return "bundle（\(bundlePath)）里找不到 \(resourceName).json"
        case let .unreadableResource(url, underlying):
            return "读取配色文件失败：\(url.path)（\(underlying)）"
        }
    }
}
