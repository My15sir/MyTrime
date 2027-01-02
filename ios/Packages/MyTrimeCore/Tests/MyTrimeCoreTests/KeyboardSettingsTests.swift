// SPDX-FileCopyrightText: 2027 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class KeyboardSettingsTests: XCTestCase {

    private func decode(_ json: String) throws -> KeyboardSettings {
        try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
    }

    private func layoutJSON() throws -> Data {
        let ios = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        return try Data(contentsOf: ios.appendingPathComponent("MyTrimeKeyboard/Resources/keyboard_layouts.json"))
    }

    private func makeURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyboardSettingsTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    func testDefaultsChangeNothing() throws {
        XCTAssertEqual(KeyboardLayoutStore.builtin.applying(KeyboardSettings()), .builtin)
        XCTAssertEqual(KeyboardSettings().longPressDelay, 0.3)
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(KeyboardSettings()), as: UTF8.self), "{}")
        let number = KeyboardLayoutStore.builtin.layout(.number, needsInputModeSwitchKey: false)
        for id in KeyboardSettings.numberKeyIds { XCTAssertNotNil(number.key(id: id), id) }
        let main = KeyboardLayoutStore.builtin.layout(.chinese, needsInputModeSwitchKey: false)
        for id in KeyboardSettings.mainKeyIds { XCTAssertNotNil(main.key(id: id), id) }
        XCTAssertEqual(KeyboardSettings.mainKeyIds.count, 28)
    }

    func testNumberKeyOverrides() throws {
        var settings = KeyboardSettings()
        settings.setTap("：", forNumberKey: "key.symbol.plus")
        settings.setLongPress("（）", forKey: "key.symbol.plus")
        settings.setLongPress("", forKey: "key.symbol.slash")
        settings.setTap(" 元/天 ", forNumberKey: "key.symbol.at")
        let layout = KeyboardLayoutStore.builtin.applying(settings).layout(.number, needsInputModeSwitchKey: false)

        let plus = try XCTUnwrap(layout.key(id: "key.symbol.plus"))
        XCTAssertEqual(plus.label, "：")
        XCTAssertEqual(plus.asciiLabel, ":")
        XCTAssertEqual(plus.action, .text("："))
        XCTAssertEqual(plus.gestures[.longPress], .pair("（）"))
        XCTAssertEqual(plus.symbolLabel, "（）")

        let slash = try XCTUnwrap(layout.key(id: "key.symbol.slash"))
        XCTAssertEqual(slash.action, .character("/"))
        XCTAssertNil(slash.gestures[.longPress])
        XCTAssertNil(slash.symbolLabel)
        XCTAssertEqual(layout.key(id: "key.symbol.at")?.action, .text("元/天"))

        settings.setTap(nil, forNumberKey: "key.symbol.plus")
        settings.setLongPress(nil, forKey: "key.symbol.plus")
        XCTAssertNil(settings.numberKeys["key.symbol.plus"])
        settings.setTap("x", forNumberKey: "key.1")
        XCTAssertNil(settings.numberKeys["key.1"], "数字键不可改")
    }

    /// 逗号、句号改成没有半角对应的内容后，英文状态不能还显示旧标签。
    func testTapOverrideDropsStaleAsciiLabel() {
        var settings = KeyboardSettings()
        settings.setTap("#", forNumberKey: "key.punct.comma")
        let key = KeyboardLayoutStore.builtin.applying(settings)
            .layout(.number, needsInputModeSwitchKey: false).key(id: "key.punct.comma")
        XCTAssertNil(key?.asciiLabel)
        XCTAssertEqual(key?.label, "#")
    }

    /// 上滑默认等于长按的键一起改，另有用途的上滑保持不变。
    func testLetterLongPressKeepsDistinctSwipe() {
        let same = Key(id: "key.q", label: "q", symbolLabel: "1", action: .character("q"),
                       gestures: [.longPress: .character("1"), .swipeUp: .character("1")])
        let changed = same.applying(KeyOverride(longPress: "《》"))
        XCTAssertEqual(changed.gestures, [.longPress: .pair("《》"), .swipeUp: .pair("《》")])
        XCTAssertEqual(same.applying(KeyOverride(longPress: "")).gestures, [:])
        XCTAssertEqual(same.applying(KeyOverride(longPress: "?")).gestures[.longPress], .text("?"),
                       "选了半角就按半角上屏，不经 rime 转全角")

        let distinct = Key(id: "key.v", label: "v", symbolLabel: "剪贴", action: .character("v"),
                           gestures: [.longPress: .showPanel(.clipboard), .swipeUp: .edit(.paste)])
        XCTAssertEqual(distinct.applying(KeyOverride(longPress: "…")).gestures,
                       [.longPress: .text("…"), .swipeUp: .edit(.paste)])
    }

    func testCommaAndPeriodLongPress() throws {
        let base = try KeyboardLayoutStore(jsonData: layoutJSON())
        let original = base.layout(.chinese, needsInputModeSwitchKey: false)
        XCTAssertEqual(original.key(id: "key.period")?.gestures[.longPress], .character("?"))
        XCTAssertNil(original.key(id: "key.v")?.gestures[.longPress])

        var settings = KeyboardSettings()
        settings.setLongPress("…", forKey: "key.comma")
        settings.setLongPress("", forKey: "key.period")
        settings.setLongPress("#", forKey: "key.v")
        let data = try JSONEncoder().encode(settings)
        let stored = try JSONDecoder().decode(KeyboardSettings.self, from: data)
        XCTAssertEqual(stored, settings)

        let layout = base.applying(stored).layout(.chinese, needsInputModeSwitchKey: false)
        let comma = try XCTUnwrap(layout.key(id: "key.comma"))
        XCTAssertEqual(comma.action, .character(","), "点按不变")
        XCTAssertEqual(comma.gestures[.longPress], .text("…"))
        XCTAssertEqual(comma.gestures[.swipeUp], .text("…"))
        let period = try XCTUnwrap(layout.key(id: "key.period"))
        XCTAssertNil(period.gestures[.longPress])
        XCTAssertNil(period.symbolLabel)
        let v = try XCTUnwrap(layout.key(id: "key.v"))
        XCTAssertEqual(v.gestures[.longPress], .text("#"))
        XCTAssertEqual(v.gestures[.swipeUp], .edit(.paste))
    }

    func testModeButtonCannotBeHiddenOrRenamed() {
        var settings = KeyboardSettings()
        settings.setHidden(true, for: .toggleMode)
        settings.setTitle("x", for: .toggleMode)
        settings.setTitle("x", for: .switchSchema)
        XCTAssertEqual(settings, KeyboardSettings())
    }

    func testMoveStopsAtEdges() {
        var settings = KeyboardSettings()
        settings.moveToolbarEntry(.toggleMode, by: -1)
        settings.moveToolbarEntry(.dismiss, by: 1)
        XCTAssertEqual(settings, KeyboardSettings())
        settings.moveToolbarEntry(.dismiss, by: -1)
        XCTAssertEqual(settings.toolbar.suffix(2).map(\.action), [.dismiss, .switchSchema])
    }

    func testSanitize() {
        XCTAssertEqual(KeyboardSettings.sanitize(" 贴 \n", maxLength: 2), "贴")
        for bad in ["", "  ", "a\nb", "三个字"] {
            XCTAssertNil(KeyboardSettings.sanitize(bad, maxLength: 2), bad)
        }
        XCTAssertEqual(KeyboardSettings.action(for: "()"), .pair("()"))
        XCTAssertEqual(KeyboardSettings.action(for: "%"), .character("%"))
        XCTAssertEqual(KeyboardSettings.action(for: "www."), .text("www."))
    }

    func testTolerantDecoding() throws {
        let settings = try decode("""
        {"toolbar":[{"action":"dismiss"},{"action":"future"},{"action":"dismiss"},
                    {"action":"toggleMode","isHidden":true},{"action":"emoji","isHidden":true,"title":"太长的名字"}],
         "numberKeys":{"key.1":{"tap":"x"},"key.symbol.at":{"tap":"#"}},
         "letterLongPress":{"key.q":"~","key.space":"x"},
         "longPressDelay":99,"isHapticsEnabled":"oops","unknown":1}
        """)
        XCTAssertEqual(settings.toolbar.count, 8, "缺失的按钮补齐，重复与未知的去掉")
        XCTAssertEqual(settings.toolbar.prefix(3).map(\.action), [.dismiss, .toggleMode, .emoji])
        XCTAssertFalse(settings.toolbar[1].isHidden)
        XCTAssertTrue(settings.toolbar[2].isHidden)
        XCTAssertNil(settings.toolbar[2].title)
        XCTAssertEqual(settings.numberKeys, ["key.symbol.at": KeyOverride(tap: "#")])
        XCTAssertEqual(settings.mainLongPress, ["key.q": "~"])
        XCTAssertEqual(settings.longPressDelay, 0.3)
        XCTAssertTrue(settings.isHapticsEnabled)
    }

    func testStoreRoundTripAndReset() throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = KeyboardSettingsStore(fileURL: url)
        XCTAssertTrue(store.update {
            $0.setHidden(true, for: .emoji)
            $0.setTitle("贴", for: .clipboard)
            $0.setLongPress("", forKey: "key.q")
            $0.setTap("#", forNumberKey: "key.symbol.at")
            $0.setLongPressDelay(0.5)
            $0.isHapticsEnabled = false
        })
        XCTAssertEqual(KeyboardSettingsStore(fileURL: url).settings, store.settings)
        XCTAssertNotEqual(store.settings, KeyboardSettings())

        XCTAssertTrue(store.update { $0 = KeyboardSettings() })
        XCTAssertEqual(KeyboardSettingsStore(fileURL: url).settings, KeyboardSettings())

        try Data("{broken".utf8).write(to: url)
        XCTAssertEqual(KeyboardSettingsStore(fileURL: url).settings, KeyboardSettings())
    }

    func testTwoInstancesDoNotOverwriteEachOther() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let first = KeyboardSettingsStore(fileURL: url)
        let second = KeyboardSettingsStore(fileURL: url)
        first.update { $0.setTitle("贴", for: .clipboard) }
        second.update { $0.isHapticsEnabled = false }
        let merged = KeyboardSettingsStore(fileURL: url).settings
        XCTAssertEqual(merged.toolbar.first { $0.action == .clipboard }?.title, "贴")
        XCTAssertFalse(merged.isHapticsEnabled)
    }

    func testControllerAppliesAndRestoresLayout() {
        let controller = InputController(engine: nil, output: TextOutputBuffer())
        controller.handle(.switchLayout(.number))
        let original = controller.layout
        var settings = KeyboardSettings()
        settings.setTap("#", forNumberKey: "key.symbol.at")
        controller.applySettings(settings)
        XCTAssertEqual(controller.layout.key(id: "key.symbol.at")?.label, "#")
        controller.applySettings(KeyboardSettings())
        XCTAssertEqual(controller.layout, original)
    }
}
