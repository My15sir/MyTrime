// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

private final class SpyEditHost: EditHost {
    enum Event: Equatable {
        case readPasteboard
        case writePasteboard(String?)
        case insert(String)
        case deleteBackward
    }

    var selectedText: String?
    private var _pasteboardString: String?
    private(set) var events: [Event] = []

    init(selectedText: String? = nil, pasteboardString: String? = nil) {
        self.selectedText = selectedText
        self._pasteboardString = pasteboardString
    }

    var pasteboardString: String? {
        get {
            events.append(.readPasteboard)
            return _pasteboardString
        }
        set {
            events.append(.writePasteboard(newValue))
            _pasteboardString = newValue
        }
    }

    var rawPasteboardString: String? { _pasteboardString }

    func insertText(_ text: String) {
        events.append(.insert(text))
    }

    func deleteBackward() {
        events.append(.deleteBackward)
    }
}

/// 剪切 / 复制 / 粘贴执行器测试。
final class EditCommandExecutorTests: XCTestCase {

    func testNoAccessNeverTouchesPasteboardOrText() {
        for command in [EditCommand.copy, .cut, .paste] {
            let host = SpyEditHost(selectedText: "选中内容", pasteboardString: "已有剪贴板")
            let message = EditCommandExecutor.run(command, host: host, hasFullAccess: false)

            XCTAssertEqual(message, "需开启“允许完全访问”", "无完全访问时 \(command) 必须返回权限提示")
            XCTAssertEqual(host.events, [], "无完全访问时 \(command) 不得读写剪贴板或修改文本")
            XCTAssertEqual(host.rawPasteboardString, "已有剪贴板")
        }
    }

    func testCopyKeepsText() {
        let host = SpyEditHost(selectedText: "你好世界", pasteboardString: nil)
        let message = EditCommandExecutor.run(.copy, host: host, hasFullAccess: true)

        XCTAssertNil(message)
        XCTAssertEqual(host.rawPasteboardString, "你好世界")
        XCTAssertEqual(host.events, [.writePasteboard("你好世界")])
    }

    func testCutCopiesThenDeletesSelection() {
        let host = SpyEditHost(selectedText: "待剪切", pasteboardString: nil)
        let message = EditCommandExecutor.run(.cut, host: host, hasFullAccess: true)

        XCTAssertNil(message)
        XCTAssertEqual(host.rawPasteboardString, "待剪切")
        XCTAssertEqual(host.events, [.writePasteboard("待剪切"), .deleteBackward])
    }

    func testCopyWithoutSelection() {
        for selected in [nil, ""] {
            for command in [EditCommand.copy, .cut] {
                let host = SpyEditHost(selectedText: selected, pasteboardString: "旧内容")
                let message = EditCommandExecutor.run(command, host: host, hasFullAccess: true)

                XCTAssertEqual(message, "请先选中文字")
                XCTAssertEqual(host.events, [], "无选区时不应写剪贴板或删文字")
                XCTAssertEqual(host.rawPasteboardString, "旧内容")
            }
        }
    }

    func testPasteInsertsText() {
        let host = SpyEditHost(selectedText: nil, pasteboardString: "剪贴板文本")
        let message = EditCommandExecutor.run(.paste, host: host, hasFullAccess: true)

        XCTAssertNil(message)
        XCTAssertEqual(host.events, [.readPasteboard, .insert("剪贴板文本")])
    }

    func testPasteEmptyPasteboard() {
        for content in [nil, ""] {
            let host = SpyEditHost(selectedText: nil, pasteboardString: content)
            let message = EditCommandExecutor.run(.paste, host: host, hasFullAccess: true)

            XCTAssertEqual(message, "剪贴板没有文字")
            XCTAssertEqual(host.events, [.readPasteboard])
        }
    }
}
