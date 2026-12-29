// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class SymbolPanelStoreTests: XCTestCase {

    private func generatedJSONURL() -> URL? {
        var directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let relative = "MyTrimeKeyboard/Resources/symbol_panels.json"
        while directory.path != "/" {
            let candidate = directory.appendingPathComponent(relative)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            directory.deleteLastPathComponent()
        }
        return nil
    }

    private func loadStore() throws -> SymbolPanelStore {
        let url = try XCTUnwrap(generatedJSONURL(), "找不到生成的 symbol_panels.json")
        return try SymbolPanelStore(contentsOf: url)
    }

    func testPanelsMatchYamlOrderAndExcludeTabsContainer() throws {
        let store = try loadStore()
        // mytrime.trime.yaml 的 liquid_keyboard.keyboards 共 22 项，其中 id 为
        // tabs 的面板是 TABS 容器，脚本跳过，因此生成 21 个面板。
        XCTAssertEqual(store.count, 21)
        XCTAssertEqual(store.panels.prefix(8).map(\.id),
                       ["emoji", "math", "ascii", "cn", "history", "symbollist", "list", "ids"])
        XCTAssertNil(store.panel(withId: "tabs"))
        XCTAssertEqual(store.panel(withId: "history")?.type, .history)
        XCTAssertEqual(store.panel(withId: "symbollist")?.type, .symbol)
        XCTAssertEqual(store.panel(withId: "cn")?.name, "中文")
    }

    func testEmojiPanelStartsWithSmileAndNameFallback() throws {
        let store = try loadStore()
        let emoji = try XCTUnwrap(store.panel(withId: "emoji"))
        XCTAssertEqual(emoji.type, .single)
        XCTAssertEqual(emoji.name, "emoji")
        XCTAssertEqual(emoji.items.first, SymbolItem(label: "🙂", text: "🙂"))
        XCTAssertEqual(emoji.items.count, 99)
        XCTAssertEqual(store.panel(withId: "emoji_full")?.items.count, 1361)
    }

    func testChinesePanelContainsCommaAndLabeledEntry() throws {
        let store = try loadStore()
        let chinese = try XCTUnwrap(store.panel(withId: "cn"))
        XCTAssertTrue(chinese.items.contains(SymbolItem(label: "，", text: "，")))
        XCTAssertTrue(chinese.items.contains(SymbolItem(label: "。", text: "。")))
        XCTAssertTrue(chinese.items.contains(SymbolItem(label: "破折", text: "——")))
        // 没有 label 的 {click: "-"} 用 click 作为显示文字；空 click 占位不生成条目。
        XCTAssertTrue(chinese.items.contains(SymbolItem(label: "-", text: "-")))
        XCTAssertFalse(chinese.items.contains { $0.text.isEmpty || $0.label.isEmpty })
        XCTAssertEqual(chinese.items.count, 28)
    }

    func testSymbolListMapping() throws {
        let store = try loadStore()
        let symbols = try XCTUnwrap(store.panel(withId: "symbollist"))
        XCTAssertEqual(symbols.name, "符号表")
        XCTAssertEqual(symbols.items.first, SymbolItem(label: "符号", text: "/fh"))
        XCTAssertTrue(symbols.items.contains(SymbolItem(label: "电脑", text: "/dn")))
        XCTAssertEqual(symbols.items.count, 48)
    }

    func testHistoryPanelHasNoStaticItems() throws {
        let store = try loadStore()
        let history = try XCTUnwrap(store.panel(withId: "history"))
        XCTAssertEqual(history.name, "常用")
        XCTAssertTrue(history.items.isEmpty)
    }

    func testHistoryDeduplicatesAndCapsAtThirty() {
        var history = SymbolHistory()
        history.record("A")
        history.record("B")
        history.record("A")
        XCTAssertEqual(history.items, ["A", "B"])
        for index in 0..<40 {
            history.record("条目\(index)")
        }
        XCTAssertEqual(history.items.count, SymbolHistory.maximumCount)
        XCTAssertEqual(history.items.first, "条目39")
        XCTAssertFalse(history.items.contains("A"))
        history.record("")
        XCTAssertEqual(history.items.first, "条目39")
    }

    func testHistoryUserDefaultsRoundTrip() throws {
        let suiteName = "mytrime.symbol-history.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { defaults.removePersistentDomain(forName: suiteName) }

        var history = SymbolHistory.load(from: defaults)
        XCTAssertTrue(history.items.isEmpty)
        history.record("🙂")
        history.record("，")
        history.save(to: defaults)

        let loaded = SymbolHistory.load(from: defaults)
        XCTAssertEqual(loaded.items, ["，", "🙂"])
        XCTAssertTrue(SymbolHistory.load(from: nil).items.isEmpty)
    }

    func testSymbolsCategoryOrderAndExcludesEmoji() throws {
        let store = try loadStore()
        let symbols = store.panels(in: .symbols)
        XCTAssertEqual(symbols.prefix(8).map(\.id),
                       ["history", "cn", "ascii", "math", "symbol", "list", "unit", "symbollist"])
        XCTAssertEqual(symbols.dropFirst(8).map(\.id),
                       ["ids", "pinyin", "script_symbols", "jp", "grease", "rusa", "korea", "lation", "yinbiao", "combing"])
        XCTAssertEqual(symbols.count, 18)
        XCTAssertEqual(symbols.first?.name, "常用")
        XCTAssertEqual(symbols[1].name, "中文")
        XCTAssertFalse(symbols.contains { ["emoji", "emoji_full", "yanwenzi", "emoji_history"].contains($0.id) })
    }

    func testEmojiCategoryOrderDisplayNamesAndRuntimeHistory() throws {
        let store = try loadStore()
        let emoji = store.panels(in: .emoji)
        XCTAssertEqual(emoji.map(\.id), ["emoji", "emoji_full", "yanwenzi", "emoji_history"])
        XCTAssertEqual(emoji.map(\.name), ["表情", "全部", "颜文字", "最近"])
        XCTAssertEqual(emoji.map(\.type), [.single, .single, .single, .history])
        XCTAssertEqual(emoji.first?.items.first, SymbolItem(label: "🙂", text: "🙂"))
        XCTAssertTrue(try XCTUnwrap(emoji.last).items.isEmpty)
    }

    func testEveryJSONPanelAppearsInExactlyOneCategory() throws {
        let store = try loadStore()
        let symbolIds = store.panels(in: .symbols).map(\.id)
        let emojiJSONIds = store.panels(in: .emoji)
            .filter { $0.id != SymbolPanelStore.emojiHistoryPanelId }
            .map(\.id)
        XCTAssertTrue(Set(symbolIds).isDisjoint(with: Set(emojiJSONIds)))
        XCTAssertEqual(symbolIds.count + emojiJSONIds.count, store.panels.count)
        XCTAssertEqual(Set(symbolIds + emojiJSONIds), Set(store.panels.map(\.id)))
    }

    func testSymbolAndEmojiHistoryUseSeparateDefaultsKeys() throws {
        XCTAssertEqual(SymbolHistory.defaultsKey, "symbolHistory")
        XCTAssertEqual(SymbolHistory.emojiDefaultsKey, "emojiHistory")

        let suiteName = "mytrime.symbol-emoji-history.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { defaults.removePersistentDomain(forName: suiteName) }

        var symbols = SymbolHistory()
        symbols.record("，")
        symbols.save(to: defaults, key: SymbolHistory.defaultsKey)

        var emoji = SymbolHistory()
        emoji.record("🙂")
        emoji.save(to: defaults, key: SymbolHistory.emojiDefaultsKey)

        XCTAssertEqual(SymbolHistory.load(from: defaults, key: SymbolHistory.defaultsKey).items, ["，"])
        XCTAssertEqual(SymbolHistory.load(from: defaults, key: SymbolHistory.emojiDefaultsKey).items, ["🙂"])
    }

    func testHistoryMigrationMovesEmojiItemsAndIsIdempotent() throws {
        let store = try loadStore()
        let emojiTexts = store.emojiItemTexts()
        XCTAssertTrue(emojiTexts.contains("🙂"))
        XCTAssertTrue(emojiTexts.contains("👍"))
        let yanwenziSample = try XCTUnwrap(store.panel(withId: "yanwenzi")?.items.first?.text)
        XCTAssertTrue(emojiTexts.contains(yanwenziSample))

        // 空表情历史时保持旧历史中表情的相对顺序
        let legacyOnly = SymbolHistory(items: ["🙂", "，", "😂", "。", "👍"])
        let firstEmpty = SymbolHistory.migrate(symbols: legacyOnly,
                                               emoji: SymbolHistory(),
                                               emojiTexts: emojiTexts)
        XCTAssertEqual(firstEmpty.symbols.items, ["，", "。"])
        XCTAssertEqual(firstEmpty.emoji.items, ["🙂", "😂", "👍"])

        // 已有表情历史时：保留新表情在前、迁移旧表情在后并去重
        let legacyMixed = SymbolHistory(items: ["，", "🙂", "。", "👍", yanwenziSample, "？"])
        let existingEmoji = SymbolHistory(items: ["😂", "👍"])
        let migrated = SymbolHistory.migrate(symbols: legacyMixed,
                                             emoji: existingEmoji,
                                             emojiTexts: emojiTexts)
        XCTAssertEqual(migrated.symbols.items, ["，", "。", "？"])
        XCTAssertEqual(migrated.emoji.items, ["😂", "👍", "🙂", yanwenziSample])

        // 幂等
        let migratedAgain = SymbolHistory.migrate(symbols: migrated.symbols,
                                                  emoji: migrated.emoji,
                                                  emojiTexts: emojiTexts)
        XCTAssertEqual(migratedAgain.symbols, migrated.symbols)
        XCTAssertEqual(migratedAgain.emoji, migrated.emoji)
    }

    func testDisplayItemsFillsDefaultsAndCapsAtThirty() {
        let expectedDefaults = [
            "，", "。", "？", "！", "、", "：", "；", "“", "”", "‘",
            "’", "（", "）", "《", "》", "【", "】", "……", "——", "～",
            "@", "#", "￥", "%", "&", "*", "+", "-", "=", "/",
        ]
        XCTAssertEqual(expectedDefaults.count, 30)
        XCTAssertEqual(SymbolHistory().displayItems, expectedDefaults)

        var history = SymbolHistory()
        history.record("。")
        history.record("★")
        let displayed = history.displayItems
        XCTAssertEqual(displayed.count, SymbolHistory.maximumCount)
        XCTAssertEqual(Array(displayed.prefix(5)), ["★", "。", "，", "？", "！"])
        XCTAssertEqual(displayed.filter { $0 == "。" }.count, 1)
        XCTAssertFalse(displayed.contains("/"))

        var full = SymbolHistory()
        for index in 0..<30 {
            full.record("符\(index)")
        }
        XCTAssertEqual(full.displayItems, full.items)
    }
}
