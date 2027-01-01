// SPDX-FileCopyrightText: 2027 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 键盘内设置的存储。`fileURL` 为 nil 时只保存在内存中。
public final class KeyboardSettingsStore {

    public private(set) var settings = KeyboardSettings()
    private let fileURL: URL?

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL
        reload()
    }

    /// 重新读取文件（别的 App 里的键盘实例可能刚改过）。文件缺失或损坏时保留当前设置。
    public func reload() {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL),
              let stored = try? JSONDecoder().decode(KeyboardSettings.self, from: data)
        else { return }
        settings = stored
    }

    /// 先读最新文件再修改并写回；写入失败返回 false，修改仍在本次键盘内有效。
    @discardableResult
    public func update(_ change: (inout KeyboardSettings) -> Void) -> Bool {
        reload()
        change(&settings)
        guard let fileURL else { return true }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(settings).write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
