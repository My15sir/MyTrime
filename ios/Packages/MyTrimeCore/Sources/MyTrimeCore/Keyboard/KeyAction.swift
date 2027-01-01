// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 键盘内嵌弹出面板种类（符号与表情已拆成独立面板，此处只触发符号/剪贴板面板）。
public enum KeyboardPanelKind: String, Hashable, Sendable {
    case symbols
    case clipboard
}

/// 编辑指令（剪贴板读/写与选区删除由宿主完成）。
public enum EditCommand: String, Hashable, Sendable {
    case cut
    case copy
    case paste
}

/// 单个按键支持的附加手势方向。
public enum KeyGesture: String, CaseIterable, Hashable, Sendable {
    case longPress
    case swipeUp
    case swipeDown
    case swipeLeft
    case swipeRight
}

/// 按键语义。视图层只负责把 `Key` 画出来并把 `action` 交回 `InputController` 或宿主。
public enum KeyAction: Hashable, Sendable {
    /// 普通字符键。字母一律存小写，大写由 Shift 状态决定。
    case character(String)
    /// 非 ASCII 或字面文本（如 `±`、`≠`），直接上屏。
    case text(String)
    /// 成对符号（如 `""`、`()`），插入后光标左移一格。
    case pair(String)
    case backspace
    case space
    case `return`
    case shift
    /// 锁定大写（长按 Shift），再点一次 Shift 取消。
    case shiftLock
    /// 清空当前组字。
    case escape
    /// 组字中清空编码；空闲时等同一次退格。
    case clear
    /// 移动光标（-1 左移，+1 右移）。
    case moveCursor(Int)
    /// 按格式插入当前日期/时间。
    case insertDate(format: String)
    /// 切换 `ascii_mode`（组字中先上屏原始编码）。
    case toggleAscii
    /// 切换到另一种键盘布局（主键盘 / 数字页）。
    case switchLayout(LayoutKind)
    /// 回到主键盘并打开 `ascii_mode`（数字页 `EN` 键）。
    case switchToEnglish
    /// 打开符号或剪贴板面板。
    case showPanel(KeyboardPanelKind)
    /// 循环切换下一个输入方案。
    case nextSchema
    /// 收起键盘。
    case dismiss
    /// 剪切 / 复制 / 粘贴。
    case edit(EditCommand)
    /// 地球键：切换系统输入法，由 `UIInputViewController.handleInputModeList` 处理。
    case nextKeyboard

    /// 只产生文字、不切布局也不开面板的动作（可在下一键按下时提前提交）。
    public var producesText: Bool {
        switch self {
        case .character, .text, .pair, .space: return true
        default: return false
        }
    }
}
