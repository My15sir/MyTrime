// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 常用语条目。
public struct Phrase: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let text: String
    public let isPinned: Bool
    public let createdAt: Date

    public init(id: UUID = UUID(),
                text: String,
                isPinned: Bool = false,
                createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.isPinned = isPinned
        self.createdAt = createdAt
    }
}

/// 常用语存储：支持增删改、置顶、排序与多行导入，上限 500 条；
/// 排序不变量：置顶条目在前，各区内保持用户顺序。
public final class PhraseStore {

    public static let maximumCount = 500

    public private(set) var phrases: [Phrase] = []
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

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL
        if let fileURL {
            let loaded = Self.load(from: fileURL)
            let pinned = loaded.filter(\.isPinned)
            let unpinned = loaded.filter { !$0.isPinned }
            self.phrases = Array((pinned + unpinned).prefix(Self.maximumCount))
        }
    }

    /// 去空白后为空、已存在或达到上限返回 false；新条目插在置顶区之后的首位。
    @discardableResult
    public func add(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard phrases.count < Self.maximumCount else { return false }
        guard !phrases.contains(where: { $0.text == trimmed }) else { return false }

        let insertIndex = firstUnpinnedIndex
        phrases.insert(Phrase(text: trimmed, isPinned: false), at: insertIndex)
        save()
        return true
    }

    /// 按换行拆分逐条 add，返回新增数。
    @discardableResult
    public func addLines(_ text: String) -> Int {
        var added = 0
        for line in text.components(separatedBy: .newlines) {
            if add(line) {
                added += 1
            }
        }
        return added
    }

    /// 更新指定条目的文本（去空白后为空、不存在或与其他条目重复返回 false）。
    @discardableResult
    public func update(id: UUID, text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard let index = phrases.firstIndex(where: { $0.id == id }) else { return false }
        guard !phrases.contains(where: { $0.id != id && $0.text == trimmed }) else { return false }

        let old = phrases[index]
        phrases[index] = Phrase(id: old.id,
                                text: trimmed,
                                isPinned: old.isPinned,
                                createdAt: old.createdAt)
        save()
        return true
    }

    public func delete(id: UUID) {
        guard let index = phrases.firstIndex(where: { $0.id == id }) else { return }
        phrases.remove(at: index)
        save()
    }

    public func setPinned(_ pinned: Bool, id: UUID) {
        guard let index = phrases.firstIndex(where: { $0.id == id }) else { return }
        let old = phrases[index]
        guard old.isPinned != pinned else { return }

        phrases.remove(at: index)
        let updated = Phrase(id: old.id,
                             text: old.text,
                             isPinned: pinned,
                             createdAt: old.createdAt)
        let insertIndex = firstUnpinnedIndex
        phrases.insert(updated, at: insertIndex)
        save()
    }

    /// 在各自区域内移动条目（置顶项只在置顶区内移动，非置顶项只在非置顶区内移动）。
    public func move(id: UUID, to index: Int) {
        guard let fromIndex = phrases.firstIndex(where: { $0.id == id }) else { return }
        let item = phrases[fromIndex]
        let pinnedCount = firstUnpinnedIndex
        let lowerBound: Int
        let upperBound: Int
        if item.isPinned {
            lowerBound = 0
            upperBound = max(0, pinnedCount - 1)
        } else {
            lowerBound = pinnedCount
            upperBound = max(pinnedCount, phrases.count - 1)
        }
        let targetIndex = min(max(index, lowerBound), upperBound)
        guard targetIndex != fromIndex else { return }

        phrases.remove(at: fromIndex)
        phrases.insert(item, at: targetIndex)
        save()
    }

    @discardableResult
    public func save() -> Bool {
        guard let fileURL else { return true }
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try Self.encoder.encode(phrases)
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    // MARK: - 内部

    private var firstUnpinnedIndex: Int {
        phrases.firstIndex(where: { !$0.isPinned }) ?? phrases.endIndex
    }

    private static func load(from url: URL) -> [Phrase] {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return [] }
        return (try? decoder.decode([Phrase].self, from: data)) ?? []
    }
}
