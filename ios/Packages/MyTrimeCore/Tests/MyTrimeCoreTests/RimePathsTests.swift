// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import MyTrimeCore

final class RimePathsTests: XCTestCase {

    func testKeyboardUserDataDirPrefersAppGroupWhenAvailable() {
        let group = URL(fileURLWithPath: "/tmp/group", isDirectory: true)
        let appSupport = URL(fileURLWithPath: "/tmp/appSupport", isDirectory: true)
        let paths = RimePaths(appGroupContainer: group, appSupportDirectory: appSupport)

        XCTAssertEqual(paths.appGroupRimeDir?.path, "/tmp/group/Rime")
        XCTAssertEqual(paths.localRimeDir.path, "/tmp/appSupport/Rime")
        XCTAssertEqual(paths.keyboardUserDataDir.path, "/tmp/group/Rime")
    }

    func testKeyboardUserDataDirFallsBackToLocalSandbox() {
        let appSupport = URL(fileURLWithPath: "/tmp/appSupport", isDirectory: true)
        let paths = RimePaths(appGroupContainer: nil, appSupportDirectory: appSupport)

        XCTAssertNil(paths.appGroupRimeDir)
        XCTAssertEqual(paths.localRimeDir.path, "/tmp/appSupport/Rime")
        XCTAssertEqual(paths.keyboardUserDataDir.path, "/tmp/appSupport/Rime")
    }
}
