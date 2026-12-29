// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 一个候选词。
public struct InputCandidate: Hashable, Sendable {
    public let text: String
    /// 编码提示/注释（rime 的 `comment`），可能为空。
    public let comment: String

    public init(text: String, comment: String = "") {
        self.text = text
        self.comment = comment
    }
}

/// 某一时刻的输入状态快照，供 UI 渲染候选栏与预编辑。
public struct InputSnapshot: Equatable, Sendable {
    /// 组字串（rime 的 `preedit`，已按 `preedit_format` 格式化）。
    public let preedit: String
    public let candidates: [InputCandidate]
    /// 高亮候选下标（相对 `candidates`）。
    public let highlightedIndex: Int
    /// 是否正在组字。
    public let isComposing: Bool

    public init(preedit: String = "",
                candidates: [InputCandidate] = [],
                highlightedIndex: Int = 0,
                isComposing: Bool = false) {
        self.preedit = preedit
        self.candidates = candidates
        self.highlightedIndex = highlightedIndex
        self.isComposing = isComposing
    }

    /// 空快照（无组字、无候选）。
    public static let empty = InputSnapshot()
}

/// 文本输出目标（`textDocumentProxy` 或测试用的内存实现）。
///
/// 刻意**不**标 `@MainActor`：`InputController` 是纯状态机，UI 侧的真正落盘由
/// ``TextOutputBuffer`` 记录、宿主在主线程 flush（见该类型注释）。这样
/// `InputController` 在任何线程都能测，UIKit 侧的 `@MainActor` 实现也不需要
/// 跨 actor 桥接。
public protocol TextOutput: AnyObject {
    func insertText(_ text: String)
    func deleteBackward()
    func moveCursor(by offset: Int)
    var hasText: Bool { get }
}

/// 一个二态方案开关（rime `switches` 中带 `name` 且有 `states/@0`、`states/@1` 的条目）。
public struct SwitchInfo: Hashable, Sendable {
    public let name: String
    /// `[关闭状态文字, 开启状态文字]`。
    public let states: [String]
    public let isOn: Bool

    public init(name: String, states: [String], isOn: Bool) {
        self.name = name
        self.states = states
        self.isOn = isOn
    }

    /// 当前状态文字（`false` 取 `states[0]`，`true` 取 `states[1]`）。
    public var stateLabel: String {
        guard !states.isEmpty else { return isOn ? "on" : "off" }
        let index = isOn ? min(1, states.count - 1) : 0
        return states[index]
    }
}

/// 方案列表项。
public struct SchemaInfo: Hashable, Sendable {
    public let schemaId: String
    public let name: String

    public init(schemaId: String, name: String) {
        self.schemaId = schemaId
        self.name = name
    }

    public var displayName: String {
        name.isEmpty ? schemaId : name
    }
}

/// 抽象出来的 rime 会话。
///
/// 这样 `InputController` 完全不知道 librime 的存在：Linux 单测用
/// `MockInputEngine`，iOS 上用 RimeBridge 的 `RimeInputEngine`。
public protocol InputEngine: AnyObject {
    /// 引擎是否可用（会话创建成功、词库已部署）。
    var isAvailable: Bool { get }

    /// 送入一个按键。`keycode` 用 X11 keysym（ASCII 直接用小写字符码）。
    @discardableResult
    func processKey(keycode: Int32, mask: Int32) -> Bool

    @discardableResult
    func selectCandidate(index: Int) -> Bool

    /// 取出并清空提交串；没有提交时返回 nil。
    func commitText() -> String?

    func clearComposition()

    func snapshot(limit: Int) -> InputSnapshot

    func setOption(_ name: String, value: Bool)

    /// 读取当前会话的选项（如 `ascii_mode`）。
    func option(_ name: String) -> Bool

    /// 当前方案的所有二态开关（含当前值）。
    func switches() -> [SwitchInfo]

    /// 可用方案列表。
    func schemaList() -> [SchemaInfo]

    /// 当前会话的方案 id。
    func currentSchemaId() -> String?

    /// 送一串字符给 rime（符号表中的 `/code`）。
    @discardableResult
    func inputString(_ text: String) -> Bool

    @discardableResult
    func selectSchema(_ schemaId: String) -> Bool
}

// MARK: - 键码常量

/// librime 使用的键码（等价于 X11 keysym）。
public enum RimeKeycode {
    /// `XK_BackSpace`
    public static let backspace: Int32 = 0xff08
    /// `XK_Return`
    public static let `return`: Int32 = 0xff0d
    /// `XK_Left`
    public static let left: Int32 = 0xff51
    /// `XK_Right`
    public static let right: Int32 = 0xff53
    /// 空格就是 ASCII 0x20。
    public static let space: Int32 = 0x20
    /// 无修饰。
    public static let noMask: Int32 = 0

    /// 单字符的键码：ASCII 字符取其字节值。
    public static func ascii(_ text: String) -> Int32? {
        guard text.count == 1, let scalar = text.unicodeScalars.first, scalar.isASCII else {
            return nil
        }
        return Int32(scalar.value)
    }
}
