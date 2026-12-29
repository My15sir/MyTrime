// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// 覆盖 `TextOutputBuffer`：顺序、清空、空插入被忽略。
///
/// 这个类型是“状态机不直接碰 UIKit”的关键：UI 侧的 `@MainActor` 适配器只负责
/// 把 `drain()` 出来的操作按序落盘，所以顺序与清空语义必须锁死。
final class TextOutputBufferTests: XCTestCase {

    func testRecordsEffectsInOrder() {
        let buffer = TextOutputBuffer()
        buffer.insertText("你")
        buffer.deleteBackward()
        buffer.insertText("()")
        buffer.moveCursor(by: -1)
        buffer.moveCursor(by: 0)

        XCTAssertEqual(buffer.drain(), [.insert("你"), .deleteBackward, .insert("()"), .moveCursor(-1)])
    }

    func testDrainClearsPending() {
        let buffer = TextOutputBuffer()
        buffer.insertText("a")
        XCTAssertEqual(buffer.drain(), [.insert("a")])
        XCTAssertTrue(buffer.pending.isEmpty)
        XCTAssertEqual(buffer.drain(), [])
    }

    func testEmptyInsertIsIgnored() {
        let buffer = TextOutputBuffer()
        buffer.insertText("")
        XCTAssertTrue(buffer.pending.isEmpty, "空字符串不应该产生一次插入")
    }

    func testHasTextIsSettableByHost() {
        let buffer = TextOutputBuffer()
        XCTAssertFalse(buffer.hasText)
        buffer.hasText = true
        XCTAssertTrue(buffer.hasText, "宿主 flush 之后要把真实文档状态写回来")
    }
}
