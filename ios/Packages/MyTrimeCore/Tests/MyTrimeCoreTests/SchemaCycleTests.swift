// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class SchemaCycleTests: XCTestCase {

    private let schemas = ["double_pinyin_flypy", "tigress"]

    // MARK: - next(after:in:)

    func testNextCyclesInSchemaListOrder() {
        XCTAssertEqual(SchemaCycle.next(after: "double_pinyin_flypy", in: schemas), "tigress")
        XCTAssertEqual(SchemaCycle.next(after: "tigress", in: schemas), "double_pinyin_flypy",
                       "到末尾应回到第一项")
    }

    func testNextFallsBackToFirstWhenCurrentUnknownOrNil() {
        XCTAssertEqual(SchemaCycle.next(after: nil, in: schemas), "double_pinyin_flypy")
        XCTAssertEqual(SchemaCycle.next(after: "luna_pinyin", in: schemas), "double_pinyin_flypy")
    }

    func testNextReturnsNilForEmptyList() {
        XCTAssertNil(SchemaCycle.next(after: "double_pinyin_flypy", in: []))
    }

    func testNextWithThreeSchemas() {
        let ids = ["double_pinyin_flypy", "tigress", "luna_pinyin"]
        XCTAssertEqual(SchemaCycle.next(after: "double_pinyin_flypy", in: ids), "tigress")
        XCTAssertEqual(SchemaCycle.next(after: "tigress", in: ids), "luna_pinyin")
        XCTAssertEqual(SchemaCycle.next(after: "luna_pinyin", in: ids), "double_pinyin_flypy")
    }

    // MARK: - shortName(for:displayName:)

    func testShortNamesForKnownSchemas() {
        XCTAssertEqual(SchemaCycle.shortName(for: "double_pinyin_flypy"), "鹤")
        XCTAssertEqual(SchemaCycle.shortName(for: "tigress"), "虎")
    }

    func testShortNameFallsBackToDisplayNameFirstCharacter() {
        XCTAssertEqual(SchemaCycle.shortName(for: "luna_pinyin", displayName: "朙月拼音"), "朙")
    }

    func testShortNameFallsBackToPlaceholder() {
        XCTAssertEqual(SchemaCycle.shortName(for: nil), SchemaCycle.fallbackShortName)
        XCTAssertEqual(SchemaCycle.shortName(for: "unknown", displayName: "  "),
                       SchemaCycle.fallbackShortName)
    }
}
