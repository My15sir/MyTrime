// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 计算器按键（与 Android `CalculatorWindow` 的按钮标签一一对应）。
public enum CalculatorKey: String, CaseIterable, Equatable, Sendable {
    case zero = "0"
    case one = "1"
    case two = "2"
    case three = "3"
    case four = "4"
    case five = "5"
    case six = "6"
    case seven = "7"
    case eight = "8"
    case nine = "9"
    case decimal = "decimal"
    case clear = "clear"
    case backspace = "backspace"
    case percent = "percent"
    case divide = "divide"
    case times = "times"
    case minus = "minus"
    case plus = "plus"
    case parentheses = "parentheses"
    case equals = "equals"

    /// 按键上显示的文字。
    public var title: String {
        switch self {
        case .zero: return "0"
        case .one: return "1"
        case .two: return "2"
        case .three: return "3"
        case .four: return "4"
        case .five: return "5"
        case .six: return "6"
        case .seven: return "7"
        case .eight: return "8"
        case .nine: return "9"
        case .decimal: return "."
        case .clear: return "C"
        case .backspace: return "⌫"
        case .percent: return "%"
        case .divide: return "÷"
        case .times: return "×"
        case .minus: return "−"
        case .plus: return "+"
        case .parentheses: return "()"
        case .equals: return "="
        }
    }

    /// 送入表达式（或触发求值）的 token。
    public var token: String {
        switch self {
        case .decimal: return "."
        case .divide: return "÷"
        case .times: return "×"
        case .minus: return "−"
        case .plus: return "+"
        case .percent: return "%"
        case .parentheses: return "()"
        case .clear, .backspace, .equals:
            return rawValue
        default:
            return rawValue
        }
    }

    /// UI 标识符（`calc.<符号名>`）。
    public var identifier: String {
        switch self {
        case .zero, .one, .two, .three, .four, .five, .six, .seven, .eight, .nine:
            return "calc.\(title)"
        default:
            return "calc.\(rawValue)"
        }
    }
}

/// 计算器状态机，行为逐条对齐 Android `CalculatorWindow`。
///
/// 所有表达式编辑、求值、错误显示与上屏文本都在这里完成，方便 Linux 单测；
/// UIKit 的 `CalculatorView` 只负责把按键转发给 ``press(_:)``。
public struct CalculatorState: Equatable, Sendable {

    public static let maximumExpressionLength = 96
    public static let errorText = "表达式错误"

    private static let operators: Set<String> = ["+", "−", "×", "÷", "%"]

    public private(set) var expression: String = ""
    public private(set) var display: String = "0"
    public private(set) var lastEquation: String = ""
    public private(set) var isEvaluated: Bool = false
    public private(set) var hasError: Bool = false

    public init() {}

    /// 当前是否可以提交结果，返回值就是应上屏的文本。
    public var commitText: String? {
        guard !hasError, !expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return expression
    }

    /// 长按显示区时上屏的文本（最近一次等式，否则当前表达式）。
    public var longPressCommitText: String? {
        let text = lastEquation.isEmpty ? expression : lastEquation
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    public mutating func press(_ key: CalculatorKey) {
        switch key {
        case .clear:
            clear()
        case .backspace:
            backspace()
        case .parentheses:
            appendParenthesis()
        case .equals:
            evaluate()
        case .zero, .one, .two, .three, .four, .five,
             .six, .seven, .eight, .nine,
             .decimal, .percent, .divide, .times, .minus, .plus:
            append(key.token)
        }
    }

    public mutating func clear() {
        expression = ""
        lastEquation = ""
        isEvaluated = false
        hasError = false
        render()
    }

    public mutating func append(_ token: String) {
        guard !token.isEmpty else { return }
        if hasError || (isEvaluated && !Self.operators.contains(token)) {
            clear()
        }
        if isEvaluated {
            isEvaluated = false
        }

        let lastToken = expression.last.map(String.init)
        if Self.operators.contains(token),
           let lastToken, Self.operators.contains(lastToken) {
            if token == "−" && lastToken != "−" {
                expression += token
            } else {
                expression.removeLast()
                expression += token
            }
        } else if expression.count < Self.maximumExpressionLength {
            expression += token
        }
        render()
    }

    public mutating func appendParenthesis() {
        if hasError || isEvaluated {
            clear()
        }
        let opens = expression.filter { $0 == "(" }.count
        let closes = expression.filter { $0 == ")" }.count
        let last = expression.last
        let lastIsDigitOrRightParen = last.map { $0.isNumber || $0 == ")" } ?? false
        if opens > closes && lastIsDigitOrRightParen {
            expression += ")"
        } else if lastIsDigitOrRightParen {
            expression += "×("
        } else {
            expression += "("
        }
        render()
    }

    public mutating func backspace() {
        if hasError || isEvaluated {
            clear()
        } else if !expression.isEmpty {
            expression.removeLast()
            render()
        }
    }

    public mutating func evaluate() {
        guard !expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let source = expression
        do {
            let result = try ArithmeticExpressionEvaluator.evaluate(source)
            expression = result
            lastEquation = "\(source)=\(result)"
            isEvaluated = true
            hasError = false
            render()
        } catch {
            hasError = true
            isEvaluated = false
            display = Self.errorText
        }
    }

    private mutating func render() {
        display = expression.isEmpty ? "0" : expression
    }
}
