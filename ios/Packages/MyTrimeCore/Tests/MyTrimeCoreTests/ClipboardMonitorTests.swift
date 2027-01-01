// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class ClipboardMonitorTests: XCTestCase {

    private final class FakePasteboard: PasteboardReading {
        var changeCountValue = 1
        var hasStringsValue = true
        var typesValue: [String] = ["public.utf8-plain-text"]
        var stringValue: String? = "hello"

        var changeCountReads = 0
        var hasStringsReads = 0
        var typesReads = 0
        var stringReads = 0

        var changeCount: Int {
            changeCountReads += 1
            return changeCountValue
        }

        var hasStrings: Bool {
            hasStringsReads += 1
            return hasStringsValue
        }

        var types: [String] {
            typesReads += 1
            return typesValue
        }

        var string: String? {
            stringReads += 1
            return stringValue
        }
    }

    func testNoAccessNeverReadsPasteboard() {
        let history = ClipboardHistory()
        let monitor = ClipboardMonitor(history: history)
        let pb = FakePasteboard()

        XCTAssertFalse(monitor.poll(pb, hasFullAccess: false))
        XCTAssertEqual(pb.changeCountReads, 0)
        XCTAssertEqual(pb.hasStringsReads, 0)
        XCTAssertEqual(pb.typesReads, 0)
        XCTAssertEqual(pb.stringReads, 0)
        XCTAssertTrue(history.entries.isEmpty)
        XCTAssertNil(monitor.freshEntry)
    }

    func testFirstPollRecordsWithoutFresh() {
        let history = ClipboardHistory()
        let t0 = Date(timeIntervalSince1970: 1_000)
        let monitor = ClipboardMonitor(history: history, now: { t0 })
        let pb = FakePasteboard()
        pb.changeCountValue = 5
        pb.stringValue = "已有剪贴板内容"

        XCTAssertTrue(monitor.poll(pb, hasFullAccess: true))
        XCTAssertEqual(history.entries.map(\.text), ["已有剪贴板内容"])
        XCTAssertNil(monitor.freshEntry)
    }

    func testChangedCountRecordsAndSetsFresh() {
        let history = ClipboardHistory()
        var currentTime = Date(timeIntervalSince1970: 1_000)
        let monitor = ClipboardMonitor(history: history, now: { currentTime })
        let pb = FakePasteboard()
        pb.changeCountValue = 1
        pb.stringValue = "旧内容"
        XCTAssertTrue(monitor.poll(pb, hasFullAccess: true))
        XCTAssertNil(monitor.freshEntry)

        currentTime = Date(timeIntervalSince1970: 1_010)
        pb.changeCountValue = 2
        pb.stringValue = "新复制内容"
        XCTAssertTrue(monitor.poll(pb, hasFullAccess: true))
        XCTAssertEqual(history.entries.map(\.text), ["新复制内容", "旧内容"])
        XCTAssertEqual(monitor.freshEntry?.text, "新复制内容")
    }

    func testSameCountIsIgnored() {
        let history = ClipboardHistory()
        let monitor = ClipboardMonitor(history: history)
        let pb = FakePasteboard()
        pb.changeCountValue = 3
        pb.stringValue = "第一条"
        XCTAssertTrue(monitor.poll(pb, hasFullAccess: true))

        pb.stringValue = "变了但 changeCount 没变"
        let prevStringReads = pb.stringReads
        XCTAssertFalse(monitor.poll(pb, hasFullAccess: true))
        XCTAssertEqual(pb.stringReads, prevStringReads)
        XCTAssertEqual(history.entries.map(\.text), ["第一条"])
    }

    func testConcealedIsSkippedButCountAdvances() {
        let history = ClipboardHistory()
        let monitor = ClipboardMonitor(history: history)
        let pb = FakePasteboard()
        pb.changeCountValue = 1
        pb.typesValue = ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]
        pb.stringValue = "SuperSecretPassword"

        XCTAssertFalse(monitor.poll(pb, hasFullAccess: true))
        XCTAssertEqual(pb.stringReads, 0)
        XCTAssertTrue(history.entries.isEmpty)

        // 同样 changeCount 再次 poll 不会重新检查 types/string
        let prevTypesReads = pb.typesReads
        XCTAssertFalse(monitor.poll(pb, hasFullAccess: true))
        XCTAssertEqual(pb.typesReads, prevTypesReads)

        // 之后复制普通内容（changeCount 变化），因为上次已经初始化过 changeCount，所以这次算新复制并设 fresh
        pb.changeCountValue = 2
        pb.typesValue = ["public.utf8-plain-text"]
        pb.stringValue = "普通文本"
        XCTAssertTrue(monitor.poll(pb, hasFullAccess: true))
        XCTAssertEqual(history.entries.map(\.text), ["普通文本"])
        XCTAssertEqual(monitor.freshEntry?.text, "普通文本")
    }

    func testNoStringsDoesNotReadString() {
        let history = ClipboardHistory()
        let monitor = ClipboardMonitor(history: history)
        let pb = FakePasteboard()
        pb.hasStringsValue = false
        pb.stringValue = "不应被读取"

        XCTAssertFalse(monitor.poll(pb, hasFullAccess: true))
        XCTAssertEqual(pb.stringReads, 0)
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testFreshExpiresAfter20Seconds() {
        let history = ClipboardHistory()
        var currentTime = Date(timeIntervalSince1970: 2_000)
        let monitor = ClipboardMonitor(history: history, now: { currentTime })
        let pb = FakePasteboard()
        pb.changeCountValue = 1
        pb.stringValue = "初始"
        monitor.poll(pb, hasFullAccess: true)

        pb.changeCountValue = 2
        pb.stringValue = "刚复制"
        monitor.poll(pb, hasFullAccess: true)
        XCTAssertEqual(monitor.freshEntry?.text, "刚复制")

        currentTime = Date(timeIntervalSince1970: 2_000 + ClipboardMonitor.freshInterval)
        XCTAssertEqual(monitor.freshEntry?.text, "刚复制")

        currentTime = Date(timeIntervalSince1970: 2_000 + ClipboardMonitor.freshInterval + 0.1)
        XCTAssertNil(monitor.freshEntry)
    }

    func testDismissFresh() {
        let history = ClipboardHistory()
        let monitor = ClipboardMonitor(history: history)
        monitor.ingest("快捷条测试")
        XCTAssertEqual(monitor.freshEntry?.text, "快捷条测试")

        monitor.dismissFresh()
        XCTAssertNil(monitor.freshEntry)
        // 历史记录不受影响
        XCTAssertEqual(history.entries.map(\.text), ["快捷条测试"])
    }

    func testIngestSetsFresh() {
        let history = ClipboardHistory()
        let monitor = ClipboardMonitor(history: history)
        monitor.ingest("注入测试文本")
        XCTAssertEqual(history.entries.map(\.text), ["注入测试文本"])
        XCTAssertEqual(monitor.freshEntry?.text, "注入测试文本")
    }

    /// 换到别的 App 后键盘是新实例：期间复制的内容仍应作为“刚复制”提示，没变化则不提示。
    func testNewInstanceRecognisesCopyMadeWhileClosed() throws {
        let suite = "ClipboardMonitorTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let pb = FakePasteboard()
        let first = ClipboardMonitor(history: ClipboardHistory(), defaults: defaults)
        XCTAssertTrue(first.poll(pb, hasFullAccess: true))
        XCTAssertNil(first.freshEntry, "从未见过剪贴板时不提示旧内容")

        let unchanged = ClipboardMonitor(history: ClipboardHistory(), defaults: defaults)
        unchanged.poll(pb, hasFullAccess: true)
        XCTAssertNil(unchanged.freshEntry)

        pb.changeCountValue = 2
        pb.stringValue = "在别处复制"
        let second = ClipboardMonitor(history: ClipboardHistory(), defaults: defaults)
        XCTAssertTrue(second.poll(pb, hasFullAccess: true))
        XCTAssertEqual(second.freshEntry?.text, "在别处复制")
    }

    /// 读不到文字时，定时检查不重试（避免反复弹授权），主动打开面板时重试。
    func testFailedReadIsRetriedOnlyOnRequest() {
        let history = ClipboardHistory()
        let monitor = ClipboardMonitor(history: history)
        let pb = FakePasteboard()
        monitor.poll(pb, hasFullAccess: true)
        pb.changeCountValue = 2
        pb.stringValue = nil
        XCTAssertFalse(monitor.poll(pb, hasFullAccess: true))

        pb.stringValue = "稍后才读到"
        XCTAssertFalse(monitor.poll(pb, hasFullAccess: true))
        XCTAssertTrue(monitor.poll(pb, hasFullAccess: true, retryFailed: true))
        XCTAssertEqual(history.entries.first?.text, "稍后才读到")
        XCTAssertEqual(monitor.freshEntry?.text, "稍后才读到")
        XCTAssertFalse(monitor.poll(pb, hasFullAccess: true, retryFailed: true), "成功后不再重复记录")
    }

    /// 两个键盘实例共用一个文件：旧实例记录新内容时不能抹掉另一实例的记录。
    func testStaleInstanceDoesNotOverwriteHistory() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardMonitorTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("clipboard.json")
        let old = ClipboardMonitor(history: ClipboardHistory(fileURL: url))
        ClipboardHistory(fileURL: url).record("另一实例记录")

        let pb = FakePasteboard()
        pb.stringValue = "旧实例记录"
        XCTAssertTrue(old.poll(pb, hasFullAccess: true))
        XCTAssertEqual(ClipboardHistory(fileURL: url).entries.map(\.text), ["旧实例记录", "另一实例记录"])
    }
}
