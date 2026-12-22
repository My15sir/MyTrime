// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class PhraseStoreTests: XCTestCase {

    func testAddTrimsAndRejectsDuplicatesAndEmpty() {
        let store = PhraseStore(fileURL: nil)
        XCTAssertTrue(store.add("  第一条常用语 \n"))
        XCTAssertEqual(store.phrases.map(\.text), ["第一条常用语"])

        XCTAssertFalse(store.add(""))
        XCTAssertFalse(store.add("   \n\t  "))
        XCTAssertFalse(store.add("第一条常用语"))
        XCTAssertFalse(store.add("  第一条常用语  "))
        XCTAssertEqual(store.phrases.count, 1)

        XCTAssertTrue(store.add("第二条"))
        // 新条目插在置顶区之后的首位
        XCTAssertEqual(store.phrases.map(\.text), ["第二条", "第一条常用语"])
    }

    func testAddLinesSplitsAndSkipsBlank() {
        let store = PhraseStore(fileURL: nil)
        let added = store.addLines("a\n\n b \na")
        XCTAssertEqual(added, 2)
        XCTAssertEqual(Set(store.phrases.map(\.text)), Set(["a", "b"]))
        XCTAssertEqual(store.phrases.count, 2)
    }

    func testPinnedStayOnTop() {
        let store = PhraseStore(fileURL: nil)
        XCTAssertTrue(store.add("一"))
        XCTAssertTrue(store.add("二"))
        XCTAssertTrue(store.add("三"))
        // 当前顺序：["三", "二", "一"]
        let idOne = store.phrases.first { $0.text == "一" }!.id
        store.setPinned(true, id: idOne)
        XCTAssertEqual(store.phrases.first?.text, "一")
        XCTAssertEqual(store.phrases.first?.isPinned, true)

        // 新增条目应插入在置顶区之后的首位
        XCTAssertTrue(store.add("四"))
        XCTAssertEqual(store.phrases.map(\.text), ["一", "四", "三", "二"])

        // 取消置顶后回到非置顶区首位
        store.setPinned(false, id: idOne)
        XCTAssertEqual(store.phrases.map(\.isPinned), [false, false, false, false])
        XCTAssertEqual(store.phrases.first?.text, "一")
    }

    func testMoveWithinUnpinned() {
        let store = PhraseStore(fileURL: nil)
        XCTAssertTrue(store.add("a"))
        XCTAssertTrue(store.add("b"))
        XCTAssertTrue(store.add("c"))
        XCTAssertTrue(store.add("p"))
        let pinnedId = store.phrases.first { $0.text == "p" }!.id
        store.setPinned(true, id: pinnedId)
        // 当前顺序：["p"(pinned), "c", "b", "a"]
        let idA = store.phrases.first { $0.text == "a" }!.id
        store.move(id: idA, to: 1)
        XCTAssertEqual(store.phrases.map(\.text), ["p", "a", "c", "b"])

        // 尝试把非置顶项拖到置顶区（index 0），应被限制在置顶区之后
        let idB = store.phrases.first { $0.text == "b" }!.id
        store.move(id: idB, to: 0)
        XCTAssertEqual(store.phrases.map(\.text), ["p", "b", "a", "c"])
    }

    func testUpdateAndDelete() {
        let store = PhraseStore(fileURL: nil)
        XCTAssertTrue(store.add("旧文本"))
        XCTAssertTrue(store.add("其他"))
        let id = store.phrases.first { $0.text == "旧文本" }!.id

        XCTAssertFalse(store.update(id: id, text: "   "))
        XCTAssertFalse(store.update(id: id, text: "其他"))
        XCTAssertTrue(store.update(id: id, text: " 新文本 "))
        XCTAssertEqual(store.phrases.first { $0.id == id }?.text, "新文本")

        store.delete(id: id)
        XCTAssertEqual(store.phrases.map(\.text), ["其他"])
    }

    func testPersistenceRoundTrip() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("mytrime-phrases-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fileURL = ClipboardStorage.phrasesURL(appSupport: directory)

        let store = PhraseStore(fileURL: fileURL)
        XCTAssertTrue(store.add("普通"))
        XCTAssertTrue(store.add("置顶项"))
        let pinnedId = store.phrases.first { $0.text == "置顶项" }!.id
        store.setPinned(true, id: pinnedId)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        let reloaded = PhraseStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.phrases.map(\.text), ["置顶项", "普通"])
        XCTAssertEqual(reloaded.phrases.map(\.isPinned), [true, false])
    }

    func testCorruptFileRecoversAsEmpty() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("mytrime-phrases-corrupt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("phrases.json")
        try Data("{ broken json".utf8).write(to: fileURL)

        let store = PhraseStore(fileURL: fileURL)
        XCTAssertTrue(store.phrases.isEmpty)
        XCTAssertTrue(store.add("恢复后"))
        XCTAssertEqual(PhraseStore(fileURL: fileURL).phrases.map(\.text), ["恢复后"])
    }

    func testMaximumCountRejectsOverflow() {
        let store = PhraseStore(fileURL: nil)
        for index in 0..<PhraseStore.maximumCount {
            XCTAssertTrue(store.add("常用语-\(index)"))
        }
        XCTAssertEqual(store.phrases.count, PhraseStore.maximumCount)
        XCTAssertFalse(store.add("超出上限"))
        XCTAssertEqual(store.phrases.count, PhraseStore.maximumCount)
    }

    func testMissingDirectoryIsCreatedOnSave() {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("mytrime-phrases-missing-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        let fileURL = ClipboardStorage.phrasesURL(appSupport: base)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ClipboardStorage.directory(appSupport: base).path))

        let store = PhraseStore(fileURL: fileURL)
        XCTAssertTrue(store.add("自动建目录"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testStorageURLs() {
        let base = URL(fileURLWithPath: "/tmp/AppSupport", isDirectory: true)
        XCTAssertEqual(ClipboardStorage.directory(appSupport: base).lastPathComponent, "MyTrime")
        XCTAssertEqual(ClipboardStorage.clipboardURL(appSupport: base).lastPathComponent, "clipboard.json")
        XCTAssertEqual(ClipboardStorage.phrasesURL(appSupport: base).lastPathComponent, "phrases.json")
    }
}
