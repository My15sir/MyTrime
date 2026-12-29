// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class ThemeDerivationTests: XCTestCase {

    func testDarkPaletteHasVisibleKeyContrast() {
        let palette = ThemeDerivation.darkPalette(backColor: 0xFF101010)
        XCTAssertEqual(palette.keyboardBack, 0xFF1C1C1E)
        XCTAssertEqual(palette.keyBack, 0xFF4A4A4C)
        XCTAssertEqual(palette.offKeyBack, 0xFF333336)
        XCTAssertEqual(palette.hilitedKeyBack, 0xFF6A6A6E)
        let delta = ThemeDerivation.luminance(palette.keyBack)
            - ThemeDerivation.luminance(palette.keyboardBack)
        XCTAssertGreaterThanOrEqual(delta, 0.15)
    }

    func testEnsureContrastDarkensOnLightBackground() {
        let adjusted = ThemeDerivation.ensureContrast(text: 0xFFC9CACE,
                                                      on: 0xFFFFFFFF,
                                                      minDelta: 0.35)
        XCTAssertLessThanOrEqual(ThemeDerivation.luminance(adjusted), 0.65)
        XCTAssertEqual((adjusted >> 24) & 0xFF, 0xFF)
    }

    func testEnsureContrastKeepsAlreadyContrastingColor() {
        let adjusted = ThemeDerivation.ensureContrast(text: 0xFF000000,
                                                      on: 0xFFFFFFFF,
                                                      minDelta: 0.35)
        XCTAssertEqual(adjusted, 0xFF000000)
    }

    func testEnsureContrastLightensOnDarkBackground() {
        let background: UInt32 = 0xFF1C1C1E
        let adjusted = ThemeDerivation.ensureContrast(text: 0xFF333336,
                                                      on: background,
                                                      minDelta: 0.35)
        let bgL = ThemeDerivation.luminance(background)
        XCTAssertGreaterThanOrEqual(ThemeDerivation.luminance(adjusted), bgL + 0.35)

        // 纯黑文字在深色背景上也应被提亮到足够对比度。
        let fromBlack = ThemeDerivation.ensureContrast(text: 0xFF000000,
                                                       on: background,
                                                       minDelta: 0.35)
        XCTAssertGreaterThanOrEqual(ThemeDerivation.luminance(fromBlack), bgL + 0.35)
    }

    // MARK: - Task 6 自定义按键色

    private static var resourcesDir: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // MyTrimeCoreTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // MyTrimeCore
            .deletingLastPathComponent()   // Packages
            .deletingLastPathComponent()   // ios
            .appendingPathComponent("MyTrimeKeyboard/Resources")
    }

    private func loadColorStore() throws -> ColorSchemeStore {
        let data = try Data(contentsOf: Self.resourcesDir.appendingPathComponent("color_schemes.json"))
        return try ColorSchemeStore(jsonData: data)
    }

    private func loadLayoutStore() throws -> KeyboardLayoutStore {
        let data = try Data(contentsOf: Self.resourcesDir.appendingPathComponent("keyboard_layouts.json"))
        return try KeyboardLayoutStore(jsonData: data)
    }

    func testDefaultBackspaceIsRed() throws {
        let store = try loadColorStore()
        let defaultScheme = try XCTUnwrap(store.scheme(id: "default"))
        let color = ThemeDerivation.keyColor(ref: "bksb",
                                             scheme: defaultScheme,
                                             defaultScheme: defaultScheme,
                                             standard: defaultScheme.offKeyBackColor)
        XCTAssertEqual(color, 0xFFE63549)
    }

    func testDefaultReturnIsBlue() throws {
        let store = try loadColorStore()
        let defaultScheme = try XCTUnwrap(store.scheme(id: "default"))
        let color = ThemeDerivation.keyColor(ref: "hcb",
                                             scheme: defaultScheme,
                                             defaultScheme: defaultScheme,
                                             standard: defaultScheme.offKeyBackColor)
        XCTAssertEqual(color, 0xFF007DC7)
    }

    func testDarkSchemeMissingCustomColors() throws {
        let store = try loadColorStore()
        let defaultScheme = try XCTUnwrap(store.scheme(id: "default"))
        let steam = try XCTUnwrap(store.scheme(id: "steam"))
        let darkPalette = ThemeDerivation.darkPalette(backColor: steam.backColor)

        XCTAssertTrue(steam.customColors.isEmpty)
        let normalKey = ThemeDerivation.keyColor(ref: "AAA",
                                                 scheme: steam,
                                                 defaultScheme: defaultScheme,
                                                 standard: darkPalette.keyBack)
        XCTAssertEqual(normalKey, darkPalette.keyBack)

        let backspaceKey = ThemeDerivation.keyColor(ref: "bksb",
                                                    scheme: steam,
                                                    defaultScheme: defaultScheme,
                                                    standard: darkPalette.offKeyBack)
        XCTAssertEqual(backspaceKey, 0xFFE63549)
    }

    func testEveryLayoutColorRefExistsInDefault() throws {
        let colorStore = try loadColorStore()
        let defaultScheme = try XCTUnwrap(colorStore.scheme(id: "default"))
        let layoutStore = try loadLayoutStore()

        var allRefs: Set<String> = []
        for kind in LayoutKind.allCases {
            let layout = layoutStore.layout(kind, needsInputModeSwitchKey: true)
            for key in layout.keys {
                for ref in [key.colors.back,
                            key.colors.text,
                            key.colors.symbol,
                            key.colors.hilitedBack,
                            key.colors.hilitedText].compactMap({ $0 }) {
                    allRefs.insert(ref)
                }
            }
        }

        XCTAssertFalse(allRefs.isEmpty)
        for ref in allRefs.sorted() {
            XCTAssertNotNil(defaultScheme.customColors[ref], "default.customColors 缺少布局引用的色名：\(ref)")
        }
    }
}
