// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import MyTrimeCore

final class AppGroupTests: XCTestCase {

    func testConstants() {
        XCTAssertEqual(AppGroup.appGroupIdentifier, "group.com.my15sir.mytrime")
        XCTAssertEqual(AppGroup.rimeUserDirectoryName, "Rime")
        // P6：iOS 精简数据集的 schema_list 首项是小鹤双拼。
        XCTAssertEqual(AppGroup.defaultSchemaId, "double_pinyin_flypy")
        XCTAssertEqual(AppGroup.selectedSchemaIdKey, "selectedSchemaId")
    }

    func testResolveIdentifierNilInfoFallsBackToDefault() {
        XCTAssertEqual(
            AppGroup.resolveIdentifier(infoDictionary: nil,
                                       defaultIdentifier: "group.default"),
            ["group.default"]
        )
    }

    func testResolveIdentifierOrdersPreferredAltGroupsFirst() {
        let info: [String: Any] = [
            AppGroup.altAppGroupsInfoKey: [
                "group.TEAM.other",
                "group.TEAM.com.my15sir.mytrime",
                "group.com.my15sir.mytrime",
                "group.TEAM.second",
            ],
        ]
        XCTAssertEqual(
            AppGroup.resolveIdentifier(infoDictionary: info,
                                       defaultIdentifier: "group.com.my15sir.mytrime"),
            [
                "group.TEAM.com.my15sir.mytrime",
                "group.com.my15sir.mytrime",
                "group.TEAM.other",
                "group.TEAM.second",
            ]
        )
    }

    func testResolveIdentifierOrdersAltGroupsThenCustomThenDefault() {
        let info: [String: Any] = [
            AppGroup.altAppGroupsInfoKey: ["group.team.one", "group.team.two"],
            AppGroup.identifierInfoKey: "group.info.custom",
        ]
        XCTAssertEqual(
            AppGroup.resolveIdentifier(infoDictionary: info,
                                       defaultIdentifier: "group.default"),
            ["group.team.one", "group.team.two", "group.info.custom", "group.default"]
        )
    }

    func testResolveIdentifierDeduplicatesAndSkipsEmpty() {
        let info: [String: Any] = [
            AppGroup.altAppGroupsInfoKey: [
                "",
                "group.com.my15sir.mytrime",
                "group.com.my15sir.mytrime",
                "group.info.custom",
            ],
            AppGroup.identifierInfoKey: "group.info.custom",
        ]
        XCTAssertEqual(
            AppGroup.resolveIdentifier(infoDictionary: info,
                                       defaultIdentifier: "group.default"),
            ["group.com.my15sir.mytrime", "group.info.custom", "group.default"]
        )
    }

    func testResolveIdentifierCustomIgnoredWhenNotString() {
        let info: [String: Any] = [
            AppGroup.identifierInfoKey: 42,
            AppGroup.altAppGroupsInfoKey: [1, "group.valid"],
        ]
        XCTAssertEqual(
            AppGroup.resolveIdentifier(infoDictionary: info,
                                       defaultIdentifier: "group.default"),
            ["group.valid", "group.default"]
        )
    }

    func testResolveIdentifierDefaultDeduplicatedWithAltGroup() {
        let info: [String: Any] = [
            AppGroup.altAppGroupsInfoKey: ["group.default"],
        ]
        XCTAssertEqual(
            AppGroup.resolveIdentifier(infoDictionary: info,
                                       defaultIdentifier: "group.default"),
            ["group.default"]
        )
    }
}
