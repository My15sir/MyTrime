// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 剪切 / 复制 / 粘贴的宿主抽象（由键盘扩展或预览页在主线程实现）。
public protocol EditHost: AnyObject {
    var selectedText: String? { get }
    var pasteboardString: String? { get set }
    func insertText(_ text: String)
    func deleteBackward()
}

/// 剪切 / 复制 / 粘贴规则：无完全访问权限时不读写剪贴板也不修改文本。
public enum EditCommandExecutor {

    public static let noFullAccessMessage = "需开启“允许完全访问”"
    public static let noSelectionMessage = "请先选中文字"
    public static let emptyPasteboardMessage = "剪贴板没有文字"

    /// 执行编辑指令。成功返回 `nil`，失败返回要展示给用户的提示文案。
    public static func run(_ command: EditCommand,
                           host: EditHost,
                           hasFullAccess: Bool) -> String? {
        guard hasFullAccess else {
            return noFullAccessMessage
        }
        switch command {
        case .copy:
            guard let selected = host.selectedText, !selected.isEmpty else {
                return noSelectionMessage
            }
            host.pasteboardString = selected
            return nil

        case .cut:
            guard let selected = host.selectedText, !selected.isEmpty else {
                return noSelectionMessage
            }
            host.pasteboardString = selected
            host.deleteBackward()
            return nil

        case .paste:
            guard let text = host.pasteboardString, !text.isEmpty else {
                return emptyPasteboardMessage
            }
            host.insertText(text)
            return nil
        }
    }
}
