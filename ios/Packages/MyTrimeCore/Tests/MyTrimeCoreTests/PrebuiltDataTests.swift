// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import MyTrimeCore

final class PrebuiltDataTests: XCTestCase {

    private let fileManager = FileManager.default
    private var root: URL!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("mytrime-prebuilt-tests-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root {
            try? fileManager.removeItem(at: root)
        }
    }

    func testInspectMissingDirectoryReturnsNil() {
        let missing = root.appendingPathComponent("build", isDirectory: true)
        XCTAssertNil(PrebuiltDataInfo.inspect(buildDir: missing))
    }

    func testInspectCountsFilesAndBytesAndDetectsDefaultYaml() throws {
        let build = root.appendingPathComponent("build", isDirectory: true)
        try fileManager.createDirectory(at: build.appendingPathComponent("nested", isDirectory: true),
                                        withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: build.appendingPathComponent("default.yaml"))
        try Data("12345".utf8).write(to: build.appendingPathComponent("nested/double_pinyin_flypy.prism.bin"))

        let info = try XCTUnwrap(PrebuiltDataInfo.inspect(buildDir: build))
        XCTAssertEqual(info.fileCount, 2)
        XCTAssertEqual(info.totalBytes, 8)
        XCTAssertTrue(info.hasDefaultYaml)
    }

    func testInspectWithoutDefaultYaml() throws {
        let build = root.appendingPathComponent("build", isDirectory: true)
        try fileManager.createDirectory(at: build, withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: build.appendingPathComponent("other.yaml"))

        let info = try XCTUnwrap(PrebuiltDataInfo.inspect(buildDir: build))
        XCTAssertEqual(info.fileCount, 1)
        XCTAssertFalse(info.hasDefaultYaml)
    }
}
