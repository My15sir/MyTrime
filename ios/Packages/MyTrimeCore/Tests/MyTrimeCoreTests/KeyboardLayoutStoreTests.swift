// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// `KeyboardLayoutStore` 测试：加载仓库内 `keyboard_layouts.json`、地球键插槽、
/// 手势解码、属性解码以及损坏 JSON 回退到内置布局。
final class KeyboardLayoutStoreTests: XCTestCase {

    private static var jsonURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // MyTrimeCoreTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // MyTrimeCore
            .deletingLastPathComponent()   // Packages
            .deletingLastPathComponent()   // ios
            .appendingPathComponent("MyTrimeKeyboard/Resources/keyboard_layouts.json")
    }

    private func loadStore() throws -> KeyboardLayoutStore {
        let data = try Data(contentsOf: Self.jsonURL)
        return try KeyboardLayoutStore(jsonData: data)
    }

    func testGlobeTakesWidthFromSpace() throws {
        let store = try loadStore()
        let l = store.layout(.chinese, needsInputModeSwitchKey: true)
        XCTAssertEqual(l.key(id: "key.globe")?.widthRatio, 10)
        XCTAssertEqual(l.key(id: "key.globe")?.action, .nextKeyboard)
        XCTAssertEqual(l.key(id: "key.space")?.widthRatio, 28)
        XCTAssertEqual(l.rows[3].totalWidthRatio, 100, accuracy: 0.001)

        let row3Ids = l.rows[3].keys.map(\.id)
        let globeIndex = try XCTUnwrap(row3Ids.firstIndex(of: "key.globe"))
        let spaceIndex = try XCTUnwrap(row3Ids.firstIndex(of: "key.space"))
        XCTAssertEqual(globeIndex + 1, spaceIndex, "地球键应紧贴空格左侧")
    }

    func testNoGlobeKeepsAndroidSpaceWidth() throws {
        let store = try loadStore()
        let l = store.layout(.chinese, needsInputModeSwitchKey: false)
        XCTAssertNil(l.key(id: "key.globe"))
        XCTAssertFalse(l.hasGlobeKey)
        XCTAssertEqual(l.key(id: "key.space")?.widthRatio, 38)
        XCTAssertEqual(l.rows[3].totalWidthRatio, 100, accuracy: 0.001)
    }

    func testNumberLayoutHasNoGlobe() throws {
        let store = try loadStore()
        let l = store.layout(.number, needsInputModeSwitchKey: true)
        XCTAssertNil(l.key(id: "key.globe"))
        XCTAssertFalse(l.hasGlobeKey)
        XCTAssertEqual(l.key(id: "key.layout.chinese")?.action, .switchLayout(.chinese))
        XCTAssertEqual(l.rows.map(\.keys.count), [5, 5, 5, 6])
        // 内置兜底布局与生成的 JSON 必须是同一套键位与长按。
        let builtin = KeyboardLayoutStore.builtin.layout(.number, needsInputModeSwitchKey: true)
        func summary(_ layout: KeyboardLayout) -> [String] {
            layout.keys.map { "\($0.id) \($0.label) \($0.widthRatio) \($0.action) \($0.gestures) \($0.symbolLabel ?? "") \($0.asciiLabel ?? "") \($0.isRepeatable)" }
        }
        XCTAssertEqual(summary(l), summary(builtin))
    }

    func testAllGesturesDecode() throws {
        let store = try loadStore()
        let chinese = store.layout(.chinese, needsInputModeSwitchKey: false)

        let g = try XCTUnwrap(chinese.key(id: "key.g"))
        XCTAssertEqual(g.gestures[.longPress], .showPanel(.symbols))
        XCTAssertEqual(g.gestures[.swipeUp], .showPanel(.symbols))
        XCTAssertEqual(g.gestures[.swipeDown], .dismiss)
        XCTAssertEqual(g.symbolLabel, "符号")
        XCTAssertEqual(g.symbolSize, 11)

        let k = try XCTUnwrap(chinese.key(id: "key.k"))
        XCTAssertEqual(k.gestures[.swipeUp], .pair("\"\""))
        XCTAssertEqual(k.gestures[.swipeLeft], .character("\""))
        XCTAssertEqual(k.gestures[.swipeRight], .character("\""))

        let d = try XCTUnwrap(chinese.key(id: "key.d"))
        XCTAssertEqual(d.gestures[.longPress], .insertDate(format: " yyyy-MM-dd "))
        XCTAssertEqual(d.gestures[.swipeUp], .insertDate(format: "HH:mm:ss"))

        let shift = try XCTUnwrap(chinese.key(id: "key.shift"))
        XCTAssertEqual(shift.gestures[.longPress], .shiftLock)
        XCTAssertEqual(shift.composingAction, .escape)
        XCTAssertEqual(shift.composingLabel, "取消")

        let numSwitch = try XCTUnwrap(chinese.key(id: "key.layout.number"))
        XCTAssertEqual(numSwitch.gestures[.swipeDown], .nextSchema)
        XCTAssertEqual(numSwitch.asciiLabel, "123")

        let v = try XCTUnwrap(chinese.key(id: "key.v"))
        XCTAssertNil(v.gestures[.longPress], "剪贴板只留工具栏入口")
        XCTAssertNil(v.symbolLabel)
        XCTAssertEqual(v.gestures[.swipeUp], .edit(.paste))

        let number = store.layout(.number, needsInputModeSwitchKey: false)
        XCTAssertEqual(number.key(id: "key.symbol.asterisk")?.gestures[.longPress], .pair("()"))
        XCTAssertEqual(number.key(id: "key.symbol.slash")?.gestures[.longPress], .text("！"))
        XCTAssertEqual(number.key(id: "key.punct.comma")?.gestures[.longPress], .text("？"))
        for digit in 0...9 {
            XCTAssertEqual(number.key(id: "key.\(digit)")?.gestures, [:], "数字键不应带附加手势")
        }
    }

    func testSpaceSlidesCursorAndBackspaceRepeats() throws {
        let store = try loadStore()
        let chinese = store.layout(.chinese, needsInputModeSwitchKey: false)

        let space = try XCTUnwrap(chinese.key(id: "key.space"))
        XCTAssertTrue(space.slidesCursor)
        XCTAssertFalse(space.isRepeatable)
        XCTAssertEqual(space.gestures[.longPress], .toggleAscii)
        XCTAssertEqual(space.gestures[.swipeLeft], .moveCursor(-1))
        XCTAssertEqual(space.gestures[.swipeRight], .moveCursor(1))

        let backspace = try XCTUnwrap(chinese.key(id: "key.backspace"))
        XCTAssertTrue(backspace.isRepeatable)
        XCTAssertFalse(backspace.slidesCursor)
        XCTAssertEqual(backspace.gestures[.swipeLeft], .clear)
    }

    func testCorruptJSONFallsBackToBuiltin() {
        XCTAssertThrowsError(try KeyboardLayoutStore(jsonData: Data("{not valid json".utf8)))
        XCTAssertThrowsError(try KeyboardLayoutStore(jsonData: Data("{\"schema_version\":1,\"keyboards\":{}}".utf8)))

        let loaded = KeyboardLayoutStore.load(bundle: Bundle(for: KeyboardLayoutStoreTests.self))
        XCTAssertEqual(loaded, KeyboardLayoutStore.builtin)

        let builtin = KeyboardLayoutStore.builtin
        let chineseWithGlobe = builtin.layout(.chinese, needsInputModeSwitchKey: true)
        XCTAssertEqual(chineseWithGlobe.letterKeyCount, 26)
        XCTAssertTrue(chineseWithGlobe.hasGlobeKey)
        XCTAssertEqual(chineseWithGlobe.key(id: "key.globe")?.widthRatio, 10)
        XCTAssertEqual(chineseWithGlobe.key(id: "key.space")?.widthRatio, 28)

        let chineseNoGlobe = builtin.layout(.chinese, needsInputModeSwitchKey: false)
        XCTAssertFalse(chineseNoGlobe.hasGlobeKey)
        XCTAssertEqual(chineseNoGlobe.key(id: "key.space")?.widthRatio, 38)

        let number = builtin.layout(.number, needsInputModeSwitchKey: true)
        XCTAssertFalse(number.hasGlobeKey)
        XCTAssertEqual(number.rows.map(\.keys.count), [5, 5, 5, 6])
    }
}
