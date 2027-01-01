// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 布局 JSON 解析错误。
public enum KeyboardLayoutStoreError: Error, CustomStringConvertible {
    case unsupportedSchemaVersion(Int)
    case missingKeyboard(String)
    case emptyRows(String)
    case invalidRowItem
    case unknownGesture(String)
    case invalidAction(String)

    public var description: String {
        switch self {
        case let .unsupportedSchemaVersion(version):
            return "不支持的布局 JSON 版本：\(version)"
        case let .missingKeyboard(name):
            return "布局 JSON 缺少键盘：\(name)"
        case let .emptyRows(name):
            return "键盘 \(name) 没有行数据"
        case .invalidRowItem:
            return "行内元素既不是留白也不是合法按键"
        case let .unknownGesture(name):
            return "未知手势键名：\(name)"
        case let .invalidAction(detail):
            return "非法按键动作：\(detail)"
        }
    }
}

/// 键盘布局仓库：负责解析 `keyboard_layouts.json`，按需插入地球键，并在资源缺失/损坏时回退到内置布局。
public struct KeyboardLayoutStore: Hashable, Sendable {

    public static let resourceName = "keyboard_layouts"
    private static let globeKeyWidth: Double = 10

    private let defaultLayout: KeyboardLayout
    private let numberLayout: KeyboardLayout

    private init(defaultLayout: KeyboardLayout, numberLayout: KeyboardLayout) {
        self.defaultLayout = defaultLayout
        self.numberLayout = numberLayout
    }

    public init(jsonData: Data) throws {
        let file = try JSONDecoder().decode(RawFile.self, from: jsonData)
        guard file.schemaVersion == 1 else {
            throw KeyboardLayoutStoreError.unsupportedSchemaVersion(file.schemaVersion)
        }
        guard let rawDefault = file.keyboards["default"] else {
            throw KeyboardLayoutStoreError.missingKeyboard("default")
        }
        guard let rawNumber = file.keyboards["number"] else {
            throw KeyboardLayoutStoreError.missingKeyboard("number")
        }
        self.defaultLayout = try Self.decodeKeyboard(rawDefault, kind: .chinese, name: "default")
        self.numberLayout = try Self.decodeKeyboard(rawNumber, kind: .number, name: "number")
    }

    /// 从指定 Bundle 加载 `keyboard_layouts.json`；缺失或损坏时安全回退到 ``builtin``。
    public static func load(bundle: Bundle = .main) -> KeyboardLayoutStore {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let store = try? KeyboardLayoutStore(jsonData: data)
        else {
            return .builtin
        }
        return store
    }

    /// 返回指定种类的布局。
    ///
    /// 系统要求切换输入法键时，仅在主键盘（`.chinese`）空格左侧插入宽 10 的地球键，
    /// 同时将空格键宽度从 38 缩为 28；数字页不放地球键。
    public func layout(_ kind: LayoutKind, needsInputModeSwitchKey: Bool) -> KeyboardLayout {
        switch kind {
        case .chinese:
            guard needsInputModeSwitchKey else { return defaultLayout }
            return Self.insertingGlobeKey(into: defaultLayout)
        case .number:
            return numberLayout
        }
    }

    /// 叠加键盘内设置（数字页符号键、字母键长按）；无自定义时原样返回。
    public func applying(_ settings: KeyboardSettings) -> KeyboardLayoutStore {
        func apply(_ layout: KeyboardLayout) -> KeyboardLayout {
            KeyboardLayout(kind: layout.kind, rows: layout.rows.map { row in
                KeyboardRow(items: row.items.map { item in
                    guard case let .key(key) = item, let override = settings.override(forKey: key.id) else {
                        return item
                    }
                    return .key(key.applying(override))
                })
            })
        }
        return KeyboardLayoutStore(defaultLayout: apply(defaultLayout), numberLayout: apply(numberLayout))
    }

    // MARK: - 内置兜底

    /// 当 `keyboard_layouts.json` 缺失或损坏时使用的内置布局（无附加手势，保持完整可打字与可切键盘）。
    public static let builtin: KeyboardLayoutStore = {
        func letters(_ chars: String) -> [KeyboardRowItem] {
            chars.map { ch in
                let text = String(ch)
                return .key(Key(id: "key.\(text)", label: text, action: .character(text), widthRatio: 10))
            }
        }

        let defaultRows: [KeyboardRow] = [
            KeyboardRow(items: letters("qwertyuiop")),
            KeyboardRow(items: [.spacer(5)] + letters("asdfghjkl")),
            KeyboardRow(items: [
                .key(Key(id: "key.shift", label: "Shift", action: .shift, composingAction: .escape, composingLabel: "取消", widthRatio: 13, gestures: [.longPress: .shiftLock])),
                .spacer(2),
            ] + letters("zxcvbnm") + [
                .spacer(2),
                .key(Key(id: "key.backspace", label: "退格", action: .backspace, widthRatio: 13, isRepeatable: true)),
            ]),
            KeyboardRow(items: [
                .key(Key(id: "key.layout.number", label: "?123", asciiLabel: "123", action: .switchLayout(.number), widthRatio: 17)),
                .key(Key(id: "key.comma", label: "，", asciiLabel: ",", action: .character(","), widthRatio: 14)),
                .key(Key(id: "key.space", label: "空格", action: .space, widthRatio: 38, slidesCursor: true)),
                .key(Key(id: "key.period", label: "。", asciiLabel: ".", action: .character("."), widthRatio: 14)),
                .key(Key(id: "key.return", label: "换行", action: .return, widthRatio: 17)),
            ]),
        ]

        func numKey(_ id: String, _ label: String, _ action: KeyAction, width: Double = 17,
                    ascii: String? = nil, longPress: KeyAction? = nil, symbol: String? = nil,
                    repeatable: Bool = false) -> KeyboardRowItem {
            .key(Key(id: id, label: label, asciiLabel: ascii, symbolLabel: symbol, action: action,
                     widthRatio: width, gestures: longPress.map { [.longPress: $0] } ?? [:],
                     isRepeatable: repeatable))
        }
        func digits(_ text: String) -> [KeyboardRowItem] {
            text.map { numKey("key.\($0)", String($0), .character(String($0)), width: 22) }
        }

        // 与 gen-keyboard-layouts.py 的 IOS_NUMBER_KEYBOARD 一致。
        let numberRows: [KeyboardRow] = [
            KeyboardRow(items: [
                numKey("key.symbol.plus", "+", .character("+"), longPress: .character("="), symbol: "="),
            ] + digits("123") + [
                numKey("key.backspace", "退格", .backspace, repeatable: true),
            ]),
            KeyboardRow(items: [
                numKey("key.symbol.hyphen", "-", .character("-"), longPress: .character("%"), symbol: "%"),
            ] + digits("456") + [
                numKey("key.punct.comma", "，", .text("，"), ascii: ",", longPress: .text("？"), symbol: "？"),
            ]),
            KeyboardRow(items: [
                numKey("key.symbol.asterisk", "*", .character("*"), longPress: .pair("()"), symbol: "()"),
            ] + digits("789") + [
                numKey("key.punct.period", "。", .text("。"), ascii: ".", longPress: .character("."), symbol: "."),
            ]),
            KeyboardRow(items: [
                numKey("key.symbol.slash", "/", .character("/"), longPress: .text("！"), symbol: "！"),
                numKey("key.layout.chinese", "返回", .switchLayout(.chinese), width: 11),
                numKey("key.symbol.at", "@", .character("@"), width: 11, longPress: .character(":"), symbol: ":"),
            ] + digits("0") + [
                numKey("key.space", "空格", .space, width: 22),
                numKey("key.return", "换行", .return),
            ]),
        ]

        return KeyboardLayoutStore(
            defaultLayout: KeyboardLayout(kind: .chinese, rows: defaultRows),
            numberLayout: KeyboardLayout(kind: .number, rows: numberRows)
        )
    }()

    // MARK: - 地球键插槽

    private static func insertingGlobeKey(into layout: KeyboardLayout) -> KeyboardLayout {
        guard !layout.hasGlobeKey else { return layout }
        let globe = Key(id: "key.globe",
                        label: "🌐",
                        action: .nextKeyboard,
                        widthRatio: globeKeyWidth)
        var inserted = false
        let updatedRows = layout.rows.map { row -> KeyboardRow in
            guard !inserted else { return row }
            var newItems: [KeyboardRowItem] = []
            newItems.reserveCapacity(row.items.count + 1)
            for item in row.items {
                if !inserted, case let .key(key) = item, key.id == "key.space" {
                    let shrunkWidth = max(10, key.widthRatio - globeKeyWidth)
                    newItems.append(.key(globe))
                    newItems.append(.key(key.withWidthRatio(shrunkWidth)))
                    inserted = true
                } else {
                    newItems.append(item)
                }
            }
            return KeyboardRow(items: newItems)
        }
        return KeyboardLayout(kind: layout.kind, rows: updatedRows)
    }

    // MARK: - JSON 解码

    private static func decodeKeyboard(_ raw: RawKeyboard,
                                       kind: LayoutKind,
                                       name: String) throws -> KeyboardLayout {
        guard !raw.rows.isEmpty else {
            throw KeyboardLayoutStoreError.emptyRows(name)
        }
        let rows = try raw.rows.map { rawRow -> KeyboardRow in
            let items = try rawRow.items.map(decodeRowItem)
            return KeyboardRow(items: items)
        }
        return KeyboardLayout(kind: kind, rows: rows)
    }

    private static func decodeRowItem(_ raw: RawRowItem) throws -> KeyboardRowItem {
        if let spacer = raw.spacer {
            return .spacer(spacer)
        }
        guard let id = raw.id,
              let label = raw.label,
              let width = raw.width,
              let rawAction = raw.action
        else {
            throw KeyboardLayoutStoreError.invalidRowItem
        }
        let action = try decodeAction(rawAction)
        let composingAction = try raw.composingAction.map(decodeAction)
        var gestures: [KeyGesture: KeyAction] = [:]
        if let rawGestures = raw.gestures {
            for (gestureKey, gestureAction) in rawGestures {
                let gesture = try decodeGesture(gestureKey)
                gestures[gesture] = try decodeAction(gestureAction)
            }
        }
        let colors = KeyColorRefs(
            back: raw.colors?.back,
            text: raw.colors?.text,
            symbol: raw.colors?.symbol,
            hilitedBack: raw.colors?.hilitedBack,
            hilitedText: raw.colors?.hilitedText
        )
        let key = Key(
            id: id,
            label: label,
            asciiLabel: raw.asciiLabel,
            symbolLabel: raw.symbolLabel,
            action: action,
            composingAction: composingAction,
            composingLabel: raw.composingLabel,
            widthRatio: width,
            gestures: gestures,
            textSize: raw.textSize,
            symbolSize: raw.symbolSize,
            colors: colors,
            isRepeatable: raw.repeatable ?? false,
            slidesCursor: raw.slideCursor ?? false
        )
        return .key(key)
    }

    private static func decodeGesture(_ raw: String) throws -> KeyGesture {
        switch raw {
        case "long_press": return .longPress
        case "swipe_up": return .swipeUp
        case "swipe_down": return .swipeDown
        case "swipe_left": return .swipeLeft
        case "swipe_right": return .swipeRight
        default:
            throw KeyboardLayoutStoreError.unknownGesture(raw)
        }
    }

    private static func decodeAction(_ raw: RawAction) throws -> KeyAction {
        switch raw.type {
        case "character":
            guard let text = raw.stringValue, !text.isEmpty else {
                throw KeyboardLayoutStoreError.invalidAction("character 缺少 value")
            }
            return .character(text)
        case "text":
            guard let text = raw.stringValue, !text.isEmpty else {
                throw KeyboardLayoutStoreError.invalidAction("text 缺少 value")
            }
            return .text(text)
        case "pair":
            guard let text = raw.stringValue, !text.isEmpty else {
                throw KeyboardLayoutStoreError.invalidAction("pair 缺少 value")
            }
            return .pair(text)
        case "backspace":
            return .backspace
        case "return":
            return .return
        case "space":
            return .space
        case "shift":
            return .shift
        case "shift_lock":
            return .shiftLock
        case "escape":
            return .escape
        case "clear":
            return .clear
        case "cursor":
            guard let offset = raw.intValue else {
                throw KeyboardLayoutStoreError.invalidAction("cursor 缺少整数 value")
            }
            return .moveCursor(offset)
        case "date":
            guard let format = raw.stringValue, !format.isEmpty else {
                throw KeyboardLayoutStoreError.invalidAction("date 缺少 format value")
            }
            return .insertDate(format: format)
        case "toggle_ascii":
            return .toggleAscii
        case "keyboard":
            switch raw.stringValue {
            case "default": return .switchLayout(.chinese)
            case "number": return .switchLayout(.number)
            default:
                throw KeyboardLayoutStoreError.invalidAction("未知 keyboard 目标：\(raw.stringValue ?? "nil")")
            }
        case "english":
            return .switchToEnglish
        case "panel":
            guard let name = raw.stringValue, let kind = KeyboardPanelKind(rawValue: name) else {
                throw KeyboardLayoutStoreError.invalidAction("未知 panel：\(raw.stringValue ?? "nil")")
            }
            return .showPanel(kind)
        case "next_schema":
            return .nextSchema
        case "dismiss":
            return .dismiss
        case "edit":
            guard let name = raw.stringValue, let command = EditCommand(rawValue: name) else {
                throw KeyboardLayoutStoreError.invalidAction("未知 edit：\(raw.stringValue ?? "nil")")
            }
            return .edit(command)
        default:
            throw KeyboardLayoutStoreError.invalidAction("未知动作类型：\(raw.type)")
        }
    }

    // MARK: - Raw JSON 模型

    private struct RawFile: Decodable {
        let schemaVersion: Int
        let keyboards: [String: RawKeyboard]

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
            case keyboards
        }
    }

    private struct RawKeyboard: Decodable {
        let rows: [RawRow]
    }

    private struct RawRow: Decodable {
        let items: [RawRowItem]
    }

    private struct RawColors: Decodable {
        let back: String?
        let text: String?
        let symbol: String?
        let hilitedBack: String?
        let hilitedText: String?

        enum CodingKeys: String, CodingKey {
            case back
            case text
            case symbol
            case hilitedBack = "hilited_back"
            case hilitedText = "hilited_text"
        }
    }

    private struct RawAction: Decodable {
        let type: String
        let stringValue: String?
        let intValue: Int?

        enum CodingKeys: String, CodingKey {
            case type
            case value
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.type = try container.decode(String.self, forKey: .type)
            if container.contains(.value) {
                if let intVal = try? container.decode(Int.self, forKey: .value) {
                    self.intValue = intVal
                    self.stringValue = nil
                } else if let strVal = try? container.decode(String.self, forKey: .value) {
                    self.stringValue = strVal
                    self.intValue = Int(strVal)
                } else {
                    self.stringValue = nil
                    self.intValue = nil
                }
            } else {
                self.stringValue = nil
                self.intValue = nil
            }
        }
    }

    private struct RawRowItem: Decodable {
        let spacer: Double?
        let id: String?
        let label: String?
        let asciiLabel: String?
        let symbolLabel: String?
        let width: Double?
        let action: RawAction?
        let composingAction: RawAction?
        let composingLabel: String?
        let gestures: [String: RawAction]?
        let textSize: Double?
        let symbolSize: Double?
        let colors: RawColors?
        let repeatable: Bool?
        let slideCursor: Bool?

        enum CodingKeys: String, CodingKey {
            case spacer
            case id
            case label
            case asciiLabel = "ascii_label"
            case symbolLabel = "symbol_label"
            case width
            case action
            case composingAction = "composing_action"
            case composingLabel = "composing_label"
            case gestures
            case textSize = "text_size"
            case symbolSize = "symbol_size"
            case colors
            case repeatable
            case slideCursor = "slide_cursor"
        }
    }
}
