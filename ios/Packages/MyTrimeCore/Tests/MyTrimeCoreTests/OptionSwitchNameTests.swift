// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import MyTrimeCore

final class OptionSwitchNameTests: XCTestCase {

    func testKnownSwitchNamesAreMappedToChineseLabels() {
        XCTAssertEqual(OptionSwitchName.displayName(for: "ascii_mode"), "中/英")
        XCTAssertEqual(OptionSwitchName.displayName(for: "emoji"), "Emoji")
        XCTAssertEqual(OptionSwitchName.displayName(for: "full_shape"), "全/半角")
        XCTAssertEqual(OptionSwitchName.displayName(for: "ascii_punct"), "中/英标点")
        XCTAssertEqual(OptionSwitchName.displayName(for: "simplification"), "简/繁")
        XCTAssertEqual(OptionSwitchName.displayName(for: "traditionalization"), "繁/简")
    }

    func testUnknownSwitchNameFallsBackToOriginal() {
        XCTAssertEqual(OptionSwitchName.displayName(for: "custom_switch"), "custom_switch")
        XCTAssertEqual(OptionSwitchName.displayName(for: ""), "")
    }
}
