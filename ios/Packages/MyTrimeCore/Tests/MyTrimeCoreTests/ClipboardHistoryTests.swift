// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class ClipboardHistoryTests: XCTestCase {

    func testRecordDeduplicatesAndMovesToTop() {
        let history = ClipboardHistory()
        history.record("一", at: Date(timeIntervalSince1970: 1_000))
        history.record("二", at: Date(timeIntervalSince1970: 2_000))
        history.record("一", at: Date(timeIntervalSince1970: 3_000))
        XCTAssertEqual(history.entries.map(\.text), ["一", "二"])
        XCTAssertEqual(history.entries.first?.timestamp, Date(timeIntervalSince1970: 3_000))
        history.record("")
        XCTAssertEqual(history.entries.count, 2)
    }

    func testLimitFiftyAndPinnedAreNotEvicted() {
        let history = ClipboardHistory()
        history.record("置顶", at: Date(timeIntervalSince1970: 0))
        history.setPinned(true, at: 0)
        for index in 0..<60 {
            history.record("条目\(index)", at: Date(timeIntervalSince1970: TimeInterval(index + 1)))
        }
        let unpinned = history.entries.filter { !$0.isPinned }
        XCTAssertEqual(unpinned.count, ClipboardHistory.maximumCount)
        XCTAssertTrue(history.entries.contains { $0.text == "置顶" && $0.isPinned })
        XCTAssertEqual(unpinned.first?.text, "条目59")
        XCTAssertFalse(unpinned.contains { $0.text == "条目0" })
        // 再次复制置顶文本仍保留置顶属性。
        history.record("置顶", at: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(history.entries.first?.text, "置顶")
        XCTAssertEqual(history.entries.first?.isPinned, true)
    }

    func testPersistenceRoundTripAndPinned() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("mytrime-clipboard-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("clipboard.json")

        let history = ClipboardHistory(fileURL: fileURL)
        history.record("第一条", at: Date(timeIntervalSince1970: 1_000))
        history.record("第二条", at: Date(timeIntervalSince1970: 2_000))
        history.setPinned(true, at: 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        let reloaded = ClipboardHistory(fileURL: fileURL)
        XCTAssertEqual(reloaded.entries.map(\.text), ["第二条", "第一条"])
        XCTAssertEqual(reloaded.entries.map(\.isPinned), [true, false])
        XCTAssertEqual(reloaded.entries.first?.timestamp, Date(timeIntervalSince1970: 2_000))
    }

    func testCorruptFileRecoversAsEmpty() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("mytrime-clipboard-corrupt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("clipboard.json")
        try Data("{ not valid json".utf8).write(to: fileURL)

        let history = ClipboardHistory(fileURL: fileURL)
        XCTAssertTrue(history.entries.isEmpty)
        history.record("恢复后")
        XCTAssertEqual(ClipboardHistory(fileURL: fileURL).entries.map(\.text), ["恢复后"])
    }

    func testDeleteAndClear() {
        let history = ClipboardHistory()
        history.record("a")
        history.record("b")
        history.record("c")
        history.delete(at: 1)
        XCTAssertEqual(history.entries.map(\.text), ["c", "a"])
        let id = history.entries[0].id
        history.delete(id: id)
        XCTAssertEqual(history.entries.map(\.text), ["a"])

        history.record("pinned")
        history.setPinned(true, at: 0)
        history.record("unpinned")
        history.clearUnpinned()
        XCTAssertEqual(history.entries.map(\.text), ["pinned"])

        history.clearAll()
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testReplaceAllPreservesGivenOrderAndDeduplicates() {
        let history = ClipboardHistory()
        history.replaceAll(with: ["剪贴板测试一", "剪贴板测试二", "剪贴板测试一"])
        XCTAssertEqual(history.entries.map(\.text), ["剪贴板测试一", "剪贴板测试二"])
    }

    func testLongTextIsTruncated() {
        let history = ClipboardHistory()
        let longText = String(repeating: "a", count: 6_000)
        history.record(longText)
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(history.entries.first?.text.count, ClipboardHistory.maximumTextLength)
        XCTAssertEqual(history.entries.first?.text.count, 5_000)
    }

    func testConcealedTypesAreSkipped() {
        XCTAssertFalse(ClipboardHistory.shouldRecord(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        XCTAssertFalse(ClipboardHistory.shouldRecord(types: ["org.nspasteboard.TransientType"]))
        XCTAssertFalse(ClipboardHistory.shouldRecord(types: ["org.nspasteboard.AutoGeneratedType", "public.plain-text"]))
    }

    func testPlainTypesAreRecorded() {
        XCTAssertTrue(ClipboardHistory.shouldRecord(types: ["public.utf8-plain-text", "public.plain-text"]))
        XCTAssertTrue(ClipboardHistory.shouldRecord(types: []))
    }
}
