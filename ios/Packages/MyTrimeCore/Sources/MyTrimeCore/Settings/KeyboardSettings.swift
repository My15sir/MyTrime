// SPDX-FileCopyrightText: 2027 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 工具栏上一个按钮的用户设置。
public struct ToolbarEntry: Equatable, Sendable {
    public let action: ToolbarAction
    /// 自定义按钮文字；nil 用默认文字或图标。
    public var title: String?
    public var isHidden: Bool

    public init(action: ToolbarAction, title: String? = nil, isHidden: Bool = false) {
        self.action = action
        self.title = title
        self.isHidden = isHidden
    }

    /// `中/En` 是设置入口，隐藏后就再也打不开设置。
    public var canHide: Bool { action != .toggleMode }
    /// `中/En` 与方案键的文字随状态变化，不可改名。
    public var canRename: Bool { action != .toggleMode && action != .switchSchema }
}

/// 一个按键的内容覆盖：nil 表示默认；`longPress` 为空串表示不要长按。
public struct KeyOverride: Codable, Equatable, Sendable {
    public var tap: String?
    public var longPress: String?

    public init(tap: String? = nil, longPress: String? = nil) {
        self.tap = tap
        self.longPress = longPress
    }
}

/// 键盘内设置。只保存与默认值的差异，升级后新的默认布局仍能生效。
public struct KeyboardSettings: Equatable, Sendable {

    public static let longPressDelays: [Double] = [0.2, 0.3, 0.4, 0.5]
    public static let maximumTitleLength = 2
    public static let maximumKeyTextLength = 20

    /// 数字页上可自定义的符号键（按布局顺序）。
    public static let numberKeyIds = [
        "key.symbol.plus", "key.symbol.hyphen", "key.symbol.asterisk", "key.symbol.slash",
        "key.punct.comma", "key.punct.period", "key.symbol.at",
    ]
    /// 主键盘上可自定义长按的键：26 个字母与 `，` `。`。
    public static let mainKeyIds = "qwertyuiopasdfghjklzxcvbnm".map { "key.\($0)" } + ["key.comma", "key.period"]

    public static let defaultToolbar: [ToolbarEntry] = [
        .toggleMode, .paste, .clipboard, .phrases, .symbols, .emoji, .switchSchema, .dismiss,
    ].map { ToolbarEntry(action: $0) }

    private static let pairs: Set<String> = [
        "()", "[]", "{}", "<>", "\"\"", "''", "（）", "【】", "《》", "〈〉", "「」", "『』", "“”", "‘’", "［］", "｛｝",
    ]

    public private(set) var toolbar = Self.defaultToolbar
    public private(set) var numberKeys: [String: KeyOverride] = [:]
    public private(set) var mainLongPress: [String: String] = [:]
    public private(set) var longPressDelay = KeyGestureModel.longPressDelay
    public var isHapticsEnabled = true

    public init() {}

    // MARK: - 修改

    public mutating func setHidden(_ hidden: Bool, for action: ToolbarAction) {
        guard let index = toolbar.firstIndex(where: { $0.action == action }), toolbar[index].canHide else { return }
        toolbar[index].isHidden = hidden
    }

    public mutating func setTitle(_ title: String?, for action: ToolbarAction) {
        guard let index = toolbar.firstIndex(where: { $0.action == action }), toolbar[index].canRename else { return }
        toolbar[index].title = title.flatMap { Self.sanitize($0, maxLength: Self.maximumTitleLength) }
    }

    /// 左右移动一个按钮；到边界时不动。
    public mutating func moveToolbarEntry(_ action: ToolbarAction, by offset: Int) {
        guard let index = toolbar.firstIndex(where: { $0.action == action }),
              toolbar.indices.contains(index + offset) else { return }
        let entry = toolbar.remove(at: index)
        toolbar.insert(entry, at: index + offset)
    }

    /// 数字页符号键的点按内容；nil 恢复默认。
    public mutating func setTap(_ text: String?, forNumberKey id: String) {
        guard Self.numberKeyIds.contains(id) else { return }
        var override = numberKeys[id] ?? KeyOverride()
        override.tap = text.flatMap { Self.sanitize($0, maxLength: Self.maximumKeyTextLength) }
        numberKeys[id] = override == KeyOverride() ? nil : override
    }

    /// 长按内容；空串表示不要长按，nil 恢复默认。
    public mutating func setLongPress(_ text: String?, forKey id: String) {
        let value = text.flatMap { $0.isEmpty ? "" : Self.sanitize($0, maxLength: Self.maximumKeyTextLength) }
        if Self.mainKeyIds.contains(id) {
            mainLongPress[id] = value
        } else if Self.numberKeyIds.contains(id) {
            var override = numberKeys[id] ?? KeyOverride()
            override.longPress = value
            numberKeys[id] = override == KeyOverride() ? nil : override
        }
    }

    public mutating func setLongPressDelay(_ delay: Double) {
        guard Self.longPressDelays.contains(delay) else { return }
        longPressDelay = delay
    }

    public func override(forKey id: String) -> KeyOverride? {
        mainLongPress[id].map { KeyOverride(longPress: $0) } ?? numberKeys[id]
    }

    // MARK: - 文字规则

    /// 去掉首尾空白；为空、多行或超长返回 nil。
    public static func sanitize(_ text: String, maxLength: Int) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxLength,
              !trimmed.contains(where: \.isNewline) else { return nil }
        return trimmed
    }

    /// 自定义文字对应的按键动作。
    public static func action(for text: String) -> KeyAction {
        if pairs.contains(text) { return .pair(text) }
        if RimeKeycode.ascii(text) != nil { return .character(text) }
        return .text(text)
    }

    /// 长按内容对应的动作。
    ///
    /// 主键盘在中文下发 `.character` 会经 rime 转成全角；用户明确选了 `?` 或 `？`，必须原样上屏。
    static func longPressAction(for text: String, keyId: String) -> KeyAction {
        let action = action(for: text)
        if case .character = action, mainKeyIds.contains(keyId) { return .text(text) }
        return action
    }
}

// MARK: - 编解码

extension KeyboardSettings: Codable {

    private enum CodingKeys: String, CodingKey {
        case toolbar, numberKeys, longPressDelay, isHapticsEnabled
        // 0.5.0 只支持字母键时定的名字，沿用以兼容已保存的设置。
        case mainLongPress = "letterLongPress"
    }

    private struct RawEntry: Codable {
        let action: String
        let title: String?
        let isHidden: Bool?
    }

    /// 逐项容错：认不出的字段、按钮或按键忽略，其余照常生效。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init()

        if let raw = try? container.decode([RawEntry].self, forKey: .toolbar) {
            var entries: [ToolbarEntry] = []
            for item in raw {
                guard let action = ToolbarAction(rawValue: item.action),
                      !entries.contains(where: { $0.action == action }) else { continue }
                entries.append(ToolbarEntry(action: action))
            }
            // 新版本增加的按钮补在末尾，避免升级后找不到。
            entries += Self.defaultToolbar.filter { item in !entries.contains { $0.action == item.action } }
            toolbar = entries
            for item in raw {
                guard let action = ToolbarAction(rawValue: item.action) else { continue }
                setTitle(item.title, for: action)
                setHidden(item.isHidden ?? false, for: action)
            }
        }
        if let raw = try? container.decode([String: KeyOverride].self, forKey: .numberKeys) {
            for (id, value) in raw {
                setTap(value.tap, forNumberKey: id)
                if Self.numberKeyIds.contains(id) { setLongPress(value.longPress, forKey: id) }
            }
        }
        if let raw = try? container.decode([String: String].self, forKey: .mainLongPress) {
            for (id, value) in raw where Self.mainKeyIds.contains(id) { setLongPress(value, forKey: id) }
        }
        if let delay = try? container.decode(Double.self, forKey: .longPressDelay) { setLongPressDelay(delay) }
        if let haptics = try? container.decode(Bool.self, forKey: .isHapticsEnabled) { isHapticsEnabled = haptics }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let defaults = KeyboardSettings()
        if toolbar != defaults.toolbar {
            try container.encode(toolbar.map {
                RawEntry(action: $0.action.rawValue, title: $0.title, isHidden: $0.isHidden)
            }, forKey: .toolbar)
        }
        if !numberKeys.isEmpty { try container.encode(numberKeys, forKey: .numberKeys) }
        if !mainLongPress.isEmpty { try container.encode(mainLongPress, forKey: .mainLongPress) }
        if longPressDelay != defaults.longPressDelay { try container.encode(longPressDelay, forKey: .longPressDelay) }
        if isHapticsEnabled != defaults.isHapticsEnabled {
            try container.encode(isHapticsEnabled, forKey: .isHapticsEnabled)
        }
    }
}
