// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 系统剪贴板适配器：包装 `UIPasteboard.general` 供 `ClipboardMonitor` 读取。
///
/// 扩展与主 App 预览页共用此实现；调用方必须先确认 `hasFullAccess == true` 再传入。
public final class SystemPasteboard: PasteboardReading {

    public static let shared = SystemPasteboard()

    private init() {}

    public var changeCount: Int {
        UIPasteboard.general.changeCount
    }

    public var hasStrings: Bool {
        UIPasteboard.general.hasStrings
    }

    public var types: [String] {
        UIPasteboard.general.types
    }

    public var string: String? {
        UIPasteboard.general.string
    }
}
