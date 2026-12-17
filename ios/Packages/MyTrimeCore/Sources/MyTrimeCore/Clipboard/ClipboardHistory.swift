// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 剪贴板历史条目。
public struct ClipboardEntry: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let text: String
    public let timestamp: Date
    public let isPinned: Bool

    public init(id: UUID = UUID(),
                text: String,
                timestamp: Date = Date(),
                isPinned: Bool = false) {
        self.id = id
        self.text = text
        self.timestamp = timestamp
        self.isPinned = isPinned
    }
}

/// 剪贴板历史：去重置顶，普通条目上限 50，置顶条目不计入淘汰；
/// 可选持久化到指定 JSON 文件（原子写，损坏文件恢复为空）。
public final class ClipboardHistory {

    public static let maximumCount = 50

    public private(set) var entries: [ClipboardEntry] = []
    public let fileURL: URL?

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// - Parameter fileURL: 为 nil 时只保存在内存中（例如 App Group 不可用的扩展）。
    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL
        if let fileURL {
            self.entries = Self.load(from: fileURL)
            trimOverflow()
        }
    }

    public init(entries: [ClipboardEntry], fileURL: URL? = nil) {
        self.fileURL = fileURL
        self.entries = entries
        trimOverflow()
    }

    /// 记录一条新复制的文本：去重、置顶、淘汰最旧的未置顶条目。
    public func record(_ text: String, at date: Date = Date()) {
        guard !text.isEmpty else { return }
        let wasPinned = entries.first(where: { $0.text == text })?.isPinned ?? false
        entries.removeAll { $0.text == text }
        entries.insert(ClipboardEntry(text: text, timestamp: date, isPinned: wasPinned), at: 0)
        trimOverflow()
        save()
    }

    public func delete(at index: Int) {
        guard entries.indices.contains(index) else { return }
        entries.remove(at: index)
        save()
    }

    public func delete(id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries.remove(at: index)
        save()
    }

    public func setPinned(_ pinned: Bool, at index: Int) {
        guard entries.indices.contains(index) else { return }
        let entry = entries[index]
        entries[index] = ClipboardEntry(id: entry.id,
                                        text: entry.text,
                                        timestamp: entry.timestamp,
                                        isPinned: pinned)
        trimOverflow()
        save()
    }

    /// 删除所有未置顶条目（Android “全部删除”的语义）。
    public func clearUnpinned() {
        entries.removeAll { !$0.isPinned }
        save()
    }

    /// 删除全部条目。
    public func clearAll() {
        entries.removeAll()
        save()
    }

    public func togglePinned(at index: Int) {
        guard entries.indices.contains(index) else { return }
        setPinned(!entries[index].isPinned, at: index)
    }

    /// 方便测试/宿主注入预置数据；会按同样规则去重、置顶并截断。
    public func replaceAll(with texts: [String], at date: Date = Date()) {
        entries.removeAll()
        for text in texts.reversed() where !text.isEmpty {
            let wasPinned = entries.first(where: { $0.text == text })?.isPinned ?? false
            entries.removeAll { $0.text == text }
            entries.insert(ClipboardEntry(text: text, timestamp: date, isPinned: wasPinned), at: 0)
        }
        trimOverflow()
        save()
    }

    /// 写入 JSON 文件（原子替换）。没有 `fileURL` 时无操作。
    @discardableResult
    public func save() -> Bool {
        guard let fileURL else { return true }
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try Self.encoder.encode(entries)
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    // MARK: - 内部

    private func trimOverflow() {
        var unpinned = entries.indices.filter { !entries[$0].isPinned }
        while unpinned.count > Self.maximumCount {
            let index = unpinned.removeLast()
            entries.remove(at: index)
        }
    }

    private static func load(from url: URL) -> [ClipboardEntry] {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return [] }
        return (try? decoder.decode([ClipboardEntry].self, from: data)) ?? []
    }
}
