// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 剪贴板历史、常用语与键盘设置的本进程沙盒存储路径约定（无 App Group）。
public enum ClipboardStorage {

    /// `<appSupport>/MyTrime`
    public static func directory(appSupport: URL) -> URL {
        appSupport.appendingPathComponent("MyTrime", isDirectory: true)
    }

    /// `<appSupport>/MyTrime/clipboard.json`
    public static func clipboardURL(appSupport: URL) -> URL {
        directory(appSupport: appSupport).appendingPathComponent("clipboard.json")
    }

    /// `<appSupport>/MyTrime/phrases.json`
    public static func phrasesURL(appSupport: URL) -> URL {
        directory(appSupport: appSupport).appendingPathComponent("phrases.json")
    }

    /// `<appSupport>/MyTrime/settings.json`（键盘内设置）
    public static func settingsURL(appSupport: URL) -> URL {
        directory(appSupport: appSupport).appendingPathComponent("settings.json")
    }
}
