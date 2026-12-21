// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class KeyboardSizingTests: XCTestCase {

    func testPhonePortrait260() {
        XCTAssertEqual(KeyboardSizing.candidateBarHeight, 44)
        let height = KeyboardSizing.totalHeight(containerWidth: 390,
                                                screenWidth: 390,
                                                screenHeight: 844,
                                                isPad: false)
        XCTAssertEqual(height, 260)
    }

    func testPhoneLandscape200() {
        let height = KeyboardSizing.totalHeight(containerWidth: 844,
                                                screenWidth: 844,
                                                screenHeight: 390,
                                                isPad: false)
        XCTAssertEqual(height, 200)
    }

    func testPadPortrait320() {
        let height = KeyboardSizing.totalHeight(containerWidth: 820,
                                                screenWidth: 820,
                                                screenHeight: 1180,
                                                isPad: true)
        XCTAssertEqual(height, 320)
    }

    func testPadLandscape360() {
        let height = KeyboardSizing.totalHeight(containerWidth: 1180,
                                                screenWidth: 1180,
                                                screenHeight: 820,
                                                isPad: true)
        XCTAssertEqual(height, 360)
    }
}
