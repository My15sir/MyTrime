// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// 配色 JSON 的解析、字段补齐（fallback_colors → default 方案）与深色配对。
///
/// 读取的是**提交进仓库的真实生成结果**
/// `ios/MyTrimeKeyboard/Resources/color_schemes.json`（由
/// `ios/Scripts/gen-color-schemes.py` 从 `app/src/main/assets/shared/mytrime.trime.yaml`
/// 生成，CI 会重新生成并 `git diff --exit-code` 校验），因此这些断言同时
/// 守住了“生成器与解析器字段名一致”。
final class ColorSchemeTests: XCTestCase {

    /// 仓库里的配色 JSON（相对本测试文件定位，Linux/macOS 通用）。
    private static var jsonURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // MyTrimeCoreTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // MyTrimeCore
            .deletingLastPathComponent()   // Packages
            .deletingLastPathComponent()   // ios
            .appendingPathComponent("MyTrimeKeyboard/Resources/color_schemes.json")
    }

    private func loadStore() throws -> ColorSchemeStore {
        let url = Self.jsonURL
        let data = try Data(contentsOf: url)
        return try ColorSchemeStore(jsonData: data)
    }

    // MARK: - 数据完整性

    func testGeneratedFileExistsAndParses() throws {
        XCTAssertTrue(FileManager.default.fileExists(atPath: Self.jsonURL.path),
                      "缺少生成文件：\(Self.jsonURL.path)")
        let store = try loadStore()
        XCTAssertEqual(store.schemes.count, 46, "mytrime.trime.yaml 里有 46 套 preset_color_schemes")
        XCTAssertEqual(store.generatedFrom, "app/src/main/assets/shared/mytrime.trime.yaml")
        XCTAssertEqual(Set(store.schemes.map(\.id)).count, store.schemes.count, "方案 id 不能重复")
        for scheme in store.schemes {
            XCTAssertFalse(scheme.name.isEmpty, "\(scheme.id) 没有名字")
        }
    }

    /// 抽查 3 个字段与 yaml 原始值一致（yaml 里是 ARGB 十进制整数）。
    func testDefaultSchemeMatchesYaml() throws {
        let store = try loadStore()
        let scheme = try XCTUnwrap(store.scheme(id: "default"))

        XCTAssertEqual(scheme.name, "默认.同文风优化版")
        XCTAssertEqual(scheme.backColor, 4_294_967_295)            // back_color
        XCTAssertEqual(scheme.candidateTextColor, 4_278_190_080)   // candidate_text_color
        XCTAssertEqual(scheme.keyboardBackColor, 4_293_256_939)    // keyboard_back_color
        XCTAssertEqual(scheme.keyTextColor, 4_278_190_080)         // key_text_color
        XCTAssertNil(scheme.darkSchemeId)
        XCTAssertNil(scheme.lightSchemeId)
    }

    // MARK: - 深色配对

    func testDarkSchemeForDefaultIsSteam() throws {
        let store = try loadStore()
        XCTAssertEqual(store.darkScheme(for: "default")?.id, "steam",
                       "数据里 steam.light_scheme = default")
        XCTAssertEqual(store.scheme(for: "default", isDark: true)?.id, "steam")
        XCTAssertEqual(store.scheme(for: "default", isDark: false)?.id, "default")
    }

    func testDarkSchemeFallsBackToItself() throws {
        let store = try loadStore()
        // steam 自己没有 dark_scheme，也没有以 steam 为 light_scheme 的方案。
        XCTAssertEqual(store.darkScheme(for: "steam")?.id, "steam")
        XCTAssertEqual(store.darkScheme(for: "aqua")?.id, "aqua")
        XCTAssertEqual(store.lightScheme(for: "steam")?.id, "default")
        XCTAssertNil(store.darkScheme(for: "不存在的方案"))
    }

    func testDarkSchemeKeepsItsOwnColors() throws {
        let store = try loadStore()
        let steam = try XCTUnwrap(store.darkScheme(for: "default"))
        // steam 自己的 text_color / back_color 必须保留，不能被 default 覆盖。
        XCTAssertEqual(steam.textColor, 4_283_600_077)
        XCTAssertEqual(steam.backColor, 4_279_703_060)
    }

    // MARK: - 字段补齐

    func testFallbackColorsMappingAppliesWithinScheme() throws {
        let store = try loadStore()
        // aqua 没有 candidate_text_color，fallback_colors 把它映射到 text_color。
        let aqua = try XCTUnwrap(store.scheme(id: "aqua"))
        XCTAssertEqual(aqua.candidateTextColor, aqua.textColor)
        XCTAssertEqual(aqua.candidateTextColor, 4_278_190_080)
    }

    func testMissingFieldsFallBackToDefaultScheme() throws {
        let store = try loadStore()
        let steam = try XCTUnwrap(store.scheme(id: "steam"))
        let defaultScheme = try XCTUnwrap(store.scheme(id: "default"))
        // steam 只定义候选窗颜色，键盘颜色全部回退到 default 方案同名值。
        XCTAssertEqual(steam.keyboardBackColor, defaultScheme.keyboardBackColor)
        XCTAssertEqual(steam.keyBackColor, defaultScheme.keyBackColor)
        XCTAssertEqual(steam.hilitedKeyBackColor, defaultScheme.hilitedKeyBackColor)
        XCTAssertEqual(steam.offKeyBackColor, defaultScheme.offKeyBackColor)
        XCTAssertEqual(steam.onKeyBackColor, defaultScheme.onKeyBackColor)
        XCTAssertEqual(steam.keySymbolColor, defaultScheme.keySymbolColor)
    }

    /// 数据里只有 8 套方案自己定义了 `key_back_color`（其中 feng03 恰好等于
    /// default 的值），其余 38 套必须整包回退到 default 方案。
    func testKeyBackColorFallbackCoversMostSchemes() throws {
        let store = try loadStore()
        let defaultScheme = try XCTUnwrap(store.scheme(id: "default"))

        let matching = store.schemes.filter { $0.keyBackColor == defaultScheme.keyBackColor }
        XCTAssertEqual(matching.count, 40,
                       "38 套回退 + default/feng03 自身等于默认值，实际 \(matching.count) 套")

        // 自己定义了 key_back_color 的方案不能被 default 覆盖。
        let yushe = try XCTUnwrap(store.scheme(id: "yushe"))
        XCTAssertEqual(yushe.keyBackColor, 4_293_718_001)
        let feng04 = try XCTUnwrap(store.scheme(id: "feng04"))
        XCTAssertEqual(feng04.keyBackColor, 4_283_599_271)
        XCTAssertNotEqual(feng04.keyBackColor, defaultScheme.keyBackColor)
    }

    /// 每个方案补齐后都应该是完整的值类型（不存在“未解析”的占位）。
    func testAllSchemesResolveToConcreteColors() throws {
        let store = try loadStore()
        for scheme in store.schemes {
            XCTAssertFalse(scheme.id.isEmpty, "方案 id 不能为空")
            for field in ColorSchemeField.allCases {
                // 唯一合法的 0 值：高亮候选背景（数据里大量使用透明）。
                let value = Self.value(of: field, in: scheme)
                if field == .hilitedCandidateBackColor { continue }
                XCTAssertNotEqual(value, 0, "\(scheme.id) 的 \(field.rawValue) 解析成了 0")
            }
        }
    }

    // MARK: - 错误处理

    func testInvalidJSONThrows() {
        XCTAssertThrowsError(try ColorSchemeStore(jsonData: Data("not json".utf8)))
    }

    func testEmptySchemeListThrows() {
        let json = #"{"schemes": []}"#
        XCTAssertThrowsError(try ColorSchemeStore(jsonData: Data(json.utf8))) { error in
            guard case ColorSchemeStoreError.emptySchemeList = error else {
                return XCTFail("错误类型不对：\(error)")
            }
        }
    }

    func testMissingDefaultSchemeThrows() {
        let json = #"{"schemes": [{"id": "a", "colors": {"back_color": 1}}]}"#
        XCTAssertThrowsError(try ColorSchemeStore(jsonData: Data(json.utf8))) { error in
            guard case ColorSchemeStoreError.missingDefaultScheme = error else {
                return XCTFail("错误类型不对：\(error)")
            }
        }
    }

    func testMissingResourceThrows() {
        XCTAssertThrowsError(try ColorSchemeStore.load(bundle: Bundle(for: ColorSchemeTests.self),
                                                       resourceName: "color_schemes_不存在"))
    }

    // MARK: - 工具

    private static func value(of field: ColorSchemeField,
                              in scheme: KeyboardColorScheme) -> UInt32 {
        switch field {
        case .backColor: return scheme.backColor
        case .candidateTextColor: return scheme.candidateTextColor
        case .commentTextColor: return scheme.commentTextColor
        case .hilitedCandidateTextColor: return scheme.hilitedCandidateTextColor
        case .hilitedCandidateBackColor: return scheme.hilitedCandidateBackColor
        case .textColor: return scheme.textColor
        case .keyboardBackColor: return scheme.keyboardBackColor
        case .keyBackColor: return scheme.keyBackColor
        case .keyTextColor: return scheme.keyTextColor
        case .hilitedKeyBackColor: return scheme.hilitedKeyBackColor
        case .offKeyBackColor: return scheme.offKeyBackColor
        case .offKeyTextColor: return scheme.offKeyTextColor
        case .onKeyBackColor: return scheme.onKeyBackColor
        case .onKeyTextColor: return scheme.onKeyTextColor
        case .keySymbolColor: return scheme.keySymbolColor
        }
    }
}
