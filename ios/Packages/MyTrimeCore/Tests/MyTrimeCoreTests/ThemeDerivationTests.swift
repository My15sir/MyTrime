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
}
