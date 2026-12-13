// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 计算器表达式求值过程中抛出的错误。
///
/// 与 Android 版 `ArithmeticExpressionEvaluator` 抛出的 `IllegalArgumentException` 一一对应：
/// 同样的失败条件、同样的出错位置（以 UTF-16 码元计）。
public enum ArithmeticExpressionError: Error, Equatable {
    /// 表达式长度超过 ``ArithmeticExpressionEvaluator/maximumExpressionLength``。
    case expressionTooLong
    /// 表达式解析完成后仍有剩余字符，`position` 为第一个未消费的 UTF-16 下标。
    case unexpectedToken(position: Int)
    /// 除数为零（`/` 与 `%` 共用）。
    case divisionByZero
    /// 缺少右括号。
    case missingClosingParenthesis
    /// 期望一个数字，`position` 为数字应当开始的位置。
    case numberExpected(position: Int)
    /// `%` 的整数商需要超过 16 位有效数字才能表示。
    ///
    /// 对应 Java `BigDecimal.divideToIntegralValue(divisor, mc)` 抛出的
    /// `ArithmeticException("Division impossible")`。
    case divisionImpossible
    /// 结果超出 `Foundation.Decimal` 可表示的十进制指数范围（约 1e-127 ~ 1e144）。
    ///
    /// Kotlin 侧 `BigDecimal` 的指数上限为 `Int`，因此形如 `1e200` 的字面量在 Android 上能正常求值，
    /// 而这里会抛错。见类型文档的「已知差异」。
    case resultOutOfRange
}

/// 解析器使用的 ASCII 定界符（按 UTF-16 码元比较）。
private enum AsciiToken {
    static let plus: UInt8 = 0x2B // +
    static let minus: UInt8 = 0x2D // -
    static let asterisk: UInt8 = 0x2A // *
    static let slash: UInt8 = 0x2F // /
    static let percent: UInt8 = 0x25 // %
    static let leftParenthesis: UInt8 = 0x28 // (
    static let rightParenthesis: UInt8 = 0x29 // )
    static let period: UInt8 = 0x2E // .
    static let zero: UInt8 = 0x30 // 0
    static let nine: UInt8 = 0x39 // 9
}

/// 纯 Swift 的四则运算求值器，语义与 Android 版
/// `com.osfans.trime.ime.calculator.ArithmeticExpressionEvaluator` 等价。
///
/// 移植自 Kotlin 实现（GPL-3.0-or-later），保持以下行为不变：
///
/// - 运算符优先级：`+`/`-` < `*`/`/`/`%` < 一元 `+`/`-` < 括号、数字；
/// - 同级运算符左结合，一元运算符右结合（`--5` 合法）；
/// - 输入归一化：`×`→`*`、`÷`→`/`、`−`→`-`（U+2212 减号）；
/// - 所有中间结果与字面量都按 16 位有效数字、HALF_EVEN 舍入（等价于
///   `java.math.MathContext.DECIMAL64`）；
/// - 结果格式化：数值为零时输出 `"0"`，否则去掉小数部分多余的零，且永不使用科学计数法。
///
/// 数字运算基于 `Foundation.Decimal`（38 位十进制尾数），每次运算后显式舍入到 16 位有效数字，
/// 从而与 Kotlin 侧 `BigDecimal(MathContext.DECIMAL64)` 的舍入结果一致。
///
/// ## 已知差异
///
/// 1. 指数范围：`Decimal` 的十进制指数约为 ±127，Kotlin 侧 `BigDecimal` 为 `Int`。
///    极端的量级（如 256 位整数）在 Android 上可求值，这里抛 ``ArithmeticExpressionError/resultOutOfRange``。
/// 2. 尾随小数点：`"5."` 按 `5` 处理，与 Java `BigDecimal("5.")` 一致（已用 JDK 实测）。
/// 3. `%` 的余数：Kotlin 侧 `BigDecimal` 精度无限，这里的余数受 38 位尾数限制，
///    只有在被除数与除数都接近 38 位有效数字时才可能出现末位差异。
/// 4. 其余错误全部与 Kotlin 一一对应（类型见 ``ArithmeticExpressionError``）。
public enum ArithmeticExpressionEvaluator {
    /// Kotlin 侧以 `rawExpression.length`（UTF-16 码元数）判长，这里保持一致。
    public static let maximumExpressionLength = 256

    /// 有效数字位数，对应 `MathContext.DECIMAL64.precision`。
    static let significantDigits = 16

    /// 求值并返回格式化后的结果。
    ///
    /// - Parameter rawExpression: 用户输入的表达式，可含 `×`/`÷`/`−` 与空白。
    /// - Throws: ``ArithmeticExpressionError``
    public static func evaluate(_ rawExpression: String) throws -> String {
        guard rawExpression.utf16.count <= maximumExpressionLength else {
            throw ArithmeticExpressionError.expressionTooLong
        }
        let normalized = rawExpression
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
        var parser = Parser(source: normalized)
        let result = try parser.parse()
        if result.isZero {
            return "0"
        }
        return format(result)
    }

    // MARK: - 结果格式化

    /// 等价于 `BigDecimal.stripTrailingZeros().toPlainString()`：
    /// 去掉小数部分末尾的零，绝不输出科学计数法。
    static func format(_ value: Decimal) -> String {
        var text = value.description
        guard text.contains(".") else { return text }
        while text.hasSuffix("0") {
            text.removeLast()
        }
        if text.hasSuffix(".") {
            text.removeLast()
        }
        return text
    }

    // MARK: - DECIMAL64 舍入

    /// 按 `MathContext.DECIMAL64` 舍入：16 位有效数字，HALF_EVEN。
    static func rounded(_ value: Decimal) throws -> Decimal {
        if value.isZero {
            return Decimal(0)
        }
        var input = value
        var result = Decimal()
        let scale = significantDigits - integerDigitCount(of: value)
        NSDecimalRound(&result, &input, scale, .bankers)
        guard !result.isNaN else {
            throw ArithmeticExpressionError.resultOutOfRange
        }
        return result
    }

    /// 数值整数部分的十进制位数（小于 1 的数返回 0 或负数）。
    private static func integerDigitCount(of value: Decimal) -> Int {
        // Decimal.significand 是无符号尾数，description 为纯数字串。
        value.significand.description.count + value.exponent
    }

    // MARK: - 除法

    /// 除以 `divisor` 并舍入到 16 位有效数字（HALF_EVEN），等价于
    /// `BigDecimal.divide(divisor, DECIMAL64)`。
    static func divided(_ dividend: Decimal, by divisor: Decimal) throws -> Decimal {
        if dividend.isZero {
            return Decimal(0)
        }
        if let exact = try divideExactly(dividend, by: divisor) {
            return exact
        }
        // 兜底：尾数过长时退回 38 位 Decimal 除法后再舍入。
        let approximate = dividend / divisor
        guard !approximate.isNaN else {
            throw ArithmeticExpressionError.resultOutOfRange
        }
        return try rounded(approximate)
    }

    /// 尾数不超过 18 位时走精确的整数除法（128 位中间结果），否则返回 `nil`。
    ///
    /// 之所以不直接用 `Decimal` 的 `/`：`Foundation.Decimal` 只有 38 位尾数，
    /// 商直接舍入到 16 位会二重舍入；swift-corelibs-foundation 的 `NSDecimalDivide`
    /// 在大数量级下还会明显失真（实测 `1.98e15 / 1.38e-20` 相对误差达 1.7e-4）。
    private static func divideExactly(
        _ dividend: Decimal,
        by divisor: Decimal
    ) throws -> Decimal? {
        guard let numerator = digitMantissa(of: dividend),
              let denominator = digitMantissa(of: divisor),
              denominator.value != 0,
              numerator.digitCount <= 18,
              denominator.digitCount <= 18 else {
            return nil
        }
        let scale = 18 - numerator.digitCount
        let (scaledNumerator, overflow) = numerator.value.multipliedReportingOverflow(
            by: pow10(scale)
        )
        guard !overflow else { return nil }
        let wide = scaledNumerator.multipliedFullWidth(by: pow10(denominator.digitCount))
        guard wide.high < denominator.value else { return nil }
        let (quotient, remainder) = denominator.value.dividingFullWidth(wide)
        let digits = String(quotient)
        let rounded = roundHalfEven(digits, sticky: remainder != 0)
        let exponent = dividend.exponent - divisor.exponent
            + numerator.digitCount - denominator.digitCount - 18 + rounded.dropped
        var mantissa = Decimal(UInt64(rounded.digits) ?? 0)
        var result = Decimal()
        let calculationError = NSDecimalMultiplyByPowerOf10(
            &result,
            &mantissa,
            Int16(clamping: exponent),
            .bankers
        )
        guard calculationError == .noError, !result.isNaN else {
            throw ArithmeticExpressionError.resultOutOfRange
        }
        if (dividend.sign == .minus) != (divisor.sign == .minus) {
            result = -result
        }
        return result
    }

    private struct DigitMantissa {
        let value: UInt64
        let digitCount: Int
    }

    private static func digitMantissa(of value: Decimal) -> DigitMantissa? {
        let digits = value.significand.description
        guard digits.count <= 19, let mantissa = UInt64(digits) else {
            return nil
        }
        return DigitMantissa(value: mantissa, digitCount: digits.count)
    }

    /// `10^exponent`，`exponent` 取值范围 0...18。
    private static func pow10(_ exponent: Int) -> UInt64 {
        var result: UInt64 = 1
        for _ in 0..<max(0, exponent) {
            result *= 10
        }
        return result
    }

    // MARK: - 整数商（`%` 用）

    /// 等价于 `BigDecimal.divideToIntegralValue(divisor, DECIMAL64)`：
    /// 返回向零截断的整数商。整数部分需要超过 16 位有效数字才能表示时抛
    /// ``ArithmeticExpressionError/divisionImpossible``。
    ///
    /// 实现为十进制数字串的精确长除法，因此不受 `Decimal` 尾数位宽与
    /// `NSDecimalDivide` 精度问题影响。
    static func integerQuotient(_ dividend: Decimal, by divisor: Decimal) throws -> Decimal {
        let numerator = decimalDigits(of: dividend)
        let denominator = decimalDigits(of: divisor)
        var numeratorDigits = numerator.digits
        var denominatorDigits = denominator.digits
        let shift = numerator.exponent - denominator.exponent
        if shift >= 0 {
            numeratorDigits += Array(repeating: 0, count: shift)
        } else {
            denominatorDigits += Array(repeating: 0, count: -shift)
        }
        let quotient = longDivide(numeratorDigits, by: denominatorDigits).quotient
        guard quotient.count <= significantDigits else {
            throw ArithmeticExpressionError.divisionImpossible
        }
        var magnitude: UInt64 = 0
        for digit in quotient {
            magnitude = magnitude * 10 + UInt64(digit)
        }
        let result = Decimal(magnitude)
        return (dividend.sign == .minus) != (divisor.sign == .minus) ? -result : result
    }

    /// 把 `Decimal` 拆成整数数字串与十进制指数：`value = digits × 10^exponent`。
    private static func decimalDigits(of value: Decimal) -> (digits: [UInt8], exponent: Int) {
        let digits = value.magnitude.significand.description
            .compactMap { $0.wholeNumberValue.map(UInt8.init) }
        return (digits.isEmpty ? [0] : digits, value.exponent)
    }

    /// 十进制数字串的长除法（仅整数除法），返回无前导零的商与余数。
    private static func longDivide(
        _ numerator: [UInt8],
        by denominator: [UInt8]
    ) -> (quotient: [UInt8], remainder: [UInt8]) {
        var quotient: [UInt8] = []
        var remainder: [UInt8] = []
        for digit in numerator {
            remainder.append(digit)
            trimLeadingZeros(&remainder)
            var count: UInt8 = 0
            while compareDigits(remainder, denominator) >= 0 {
                remainder = subtractDigits(remainder, denominator)
                count += 1
            }
            quotient.append(count)
        }
        trimLeadingZeros(&quotient)
        return (quotient, remainder)
    }

    /// 比较两个无前导零数字串的大小。
    private static func compareDigits(_ lhs: [UInt8], _ rhs: [UInt8]) -> Int {
        if lhs.count != rhs.count {
            return lhs.count < rhs.count ? -1 : 1
        }
        for (left, right) in zip(lhs, rhs) where left != right {
            return left < right ? -1 : 1
        }
        return 0
    }

    /// `lhs - rhs`，要求 `lhs >= rhs`；返回无前导零数字串。
    private static func subtractDigits(_ lhs: [UInt8], _ rhs: [UInt8]) -> [UInt8] {
        var result = lhs
        var borrow = 0
        var index = result.count - 1
        var rhsIndex = rhs.count - 1
        while index >= 0 {
            let subtrahend = rhsIndex >= 0 ? Int(rhs[rhsIndex]) : 0
            var difference = Int(result[index]) - subtrahend - borrow
            if difference < 0 {
                difference += 10
                borrow = 1
            } else {
                borrow = 0
            }
            result[index] = UInt8(difference)
            index -= 1
            rhsIndex -= 1
        }
        trimLeadingZeros(&result)
        return result
    }

    /// 去掉前导零，全零时保留一位。
    private static func trimLeadingZeros(_ digits: inout [UInt8]) {
        var index = 0
        while index < digits.count - 1, digits[index] == 0 {
            index += 1
        }
        if index > 0 {
            digits.removeFirst(index)
        }
    }

    // MARK: - 字面量解析

    /// 解析一个数字字面量，等价于 `BigDecimal(token, DECIMAL64)`：
    /// 有效数字超过 16 位时按 HALF_EVEN 舍入，前导零不计入有效数字。
    static func parseNumberToken(_ token: String) throws -> Decimal {
        var integerDigits = ""
        var fractionDigits = ""
        var seenDecimalPoint = false
        for character in token {
            if character == "." {
                seenDecimalPoint = true
            } else if seenDecimalPoint {
                fractionDigits.append(character)
            } else {
                integerDigits.append(character)
            }
        }
        let allDigits = integerDigits + fractionDigits
        let significant = allDigits.drop(while: { $0 == "0" })
        guard !significant.isEmpty else {
            return Decimal(0)
        }
        var digits = String(significant)
        var dropped = 0
        if digits.count > significantDigits {
            let rounding = roundHalfEven(digits)
            digits = rounding.digits
            dropped = rounding.dropped
        }
        let exponent = dropped - fractionDigits.count
        var mantissa = Decimal(string: digits) ?? Decimal(0)
        var result = Decimal()
        let calculationError = NSDecimalMultiplyByPowerOf10(
            &result,
            &mantissa,
            Int16(exponent),
            .bankers
        )
        guard calculationError == .noError, !result.isNaN else {
            throw ArithmeticExpressionError.resultOutOfRange
        }
        return result
    }

    /// 把 `digits` 从 16 位之后截断并做 HALF_EVEN 舍入。
    ///
    /// - Parameters:
    ///   - digits: 纯数字串（不含符号与小数点）。
    ///   - sticky: 被截断部分之后是否还有非零位（除法余数非零时为 `true`）。
    /// - Returns: 舍入后的数字串与丢弃的位数。
    private static func roundHalfEven(
        _ digits: String,
        sticky: Bool = false
    ) -> (digits: String, dropped: Int) {
        let dropped = max(0, digits.count - significantDigits)
        guard dropped > 0 else {
            return (digits, 0)
        }
        var kept = Array(digits.prefix(significantDigits))
        let nextIndex = digits.index(digits.startIndex, offsetBy: significantDigits)
        let next = digits[nextIndex]
        var roundUp = false
        if next > "5" {
            roundUp = true
        } else if next == "5" {
            let rest = digits[digits.index(after: nextIndex)...]
            if sticky || rest.contains(where: { $0 != "0" }) {
                roundUp = true
            } else {
                roundUp = Int(String(kept[significantDigits - 1])).map { $0 % 2 == 1 } ?? false
            }
        }
        if roundUp {
            var index = kept.count - 1
            while index >= 0 {
                if kept[index] == "9" {
                    kept[index] = "0"
                    index -= 1
                } else {
                    kept[index] = Character(String(Int(String(kept[index]))! + 1))
                    break
                }
            }
            if index < 0 {
                kept.insert("1", at: 0)
            }
        }
        return (String(kept), dropped)
    }

    // MARK: - 解析器

    /// 递归下降解析器，逐函数对应 Kotlin 的 `ArithmeticExpressionEvaluator.Parser`。
    private struct Parser {
        /// 按 UTF-16 码元存储，与 Kotlin `String[position]` 的下标语义一致。
        private let source: [UInt16]
        private var position = 0

        init(source: String) {
            self.source = Array(source.utf16)
        }

        mutating func parse() throws -> Decimal {
            let value = try parseExpression()
            skipWhitespace()
            guard position == source.count else {
                throw ArithmeticExpressionError.unexpectedToken(position: position)
            }
            return value
        }

        private mutating func parseExpression() throws -> Decimal {
            var value = try parseTerm()
            while true {
                if consume(AsciiToken.plus) {
                    value = try ArithmeticExpressionEvaluator.rounded(value + parseTerm())
                } else if consume(AsciiToken.minus) {
                    value = try ArithmeticExpressionEvaluator.rounded(value - parseTerm())
                } else {
                    return value
                }
            }
        }

        private mutating func parseTerm() throws -> Decimal {
            var value = try parseUnary()
            while true {
                if consume(AsciiToken.asterisk) {
                    value = try ArithmeticExpressionEvaluator.rounded(value * parseUnary())
                } else if consume(AsciiToken.slash) {
                    let divisor = try parseUnary()
                    guard !divisor.isZero else {
                        throw ArithmeticExpressionError.divisionByZero
                    }
                    value = try ArithmeticExpressionEvaluator.divided(value, by: divisor)
                } else if consume(AsciiToken.percent) {
                    let divisor = try parseUnary()
                    guard !divisor.isZero else {
                        throw ArithmeticExpressionError.divisionByZero
                    }
                    // 注意：BigDecimal.remainder(divisor, mc) 的余数是精确值，不按 mc 舍入。
                    value = try remainder(dividend: value, divisor: divisor)
                } else {
                    return value
                }
            }
        }

        private mutating func parseUnary() throws -> Decimal {
            if consume(AsciiToken.plus) {
                return try parseUnary()
            }
            if consume(AsciiToken.minus) {
                return try ArithmeticExpressionEvaluator.rounded(-(try parseUnary()))
            }
            return try parsePrimary()
        }

        private mutating func parsePrimary() throws -> Decimal {
            if consume(AsciiToken.leftParenthesis) {
                let value = try parseExpression()
                guard consume(AsciiToken.rightParenthesis) else {
                    throw ArithmeticExpressionError.missingClosingParenthesis
                }
                return value
            }
            return try parseNumber()
        }

        private mutating func parseNumber() throws -> Decimal {
            skipWhitespace()
            let start = position
            var hasDigit = false
            var hasDecimalPoint = false
            while position < source.count {
                let unit = source[position]
                if unit >= AsciiToken.zero, unit <= AsciiToken.nine {
                    hasDigit = true
                    position += 1
                } else if unit == AsciiToken.period {
                    if hasDecimalPoint {
                        break
                    }
                    hasDecimalPoint = true
                    position += 1
                } else {
                    break
                }
            }
            guard hasDigit else {
                throw ArithmeticExpressionError.numberExpected(position: start)
            }
            let token = String(decoding: source[start..<position], as: UTF16.self)
            return try ArithmeticExpressionEvaluator.parseNumberToken(token)
        }

        /// 等价于 `BigDecimal.remainder(divisor, mathContext)`：
        /// 余数 = 被除数 − 整数商 × 除数，商向零截断，余数本身不按上下文舍入。
        /// 整数商超过 16 位有效数字时抛 ``ArithmeticExpressionError/divisionImpossible``。
        private func remainder(dividend: Decimal, divisor: Decimal) throws -> Decimal {
            let quotient = try ArithmeticExpressionEvaluator.integerQuotient(
                dividend,
                by: divisor
            )
            return dividend - quotient * divisor
        }

        private mutating func consume(_ expected: UInt8) -> Bool {
            skipWhitespace()
            guard position < source.count, source[position] == UInt16(expected) else {
                return false
            }
            position += 1
            return true
        }

        private mutating func skipWhitespace() {
            while position < source.count, Self.isWhitespace(source[position]) {
                position += 1
            }
        }

        /// 对齐 `java.lang.Character.isWhitespace`（注意不含 U+00A0、U+2007、U+202F）。
        private static func isWhitespace(_ unit: UInt16) -> Bool {
            switch unit {
            case 0x0009...0x000D, 0x001C...0x001F, 0x0020,
                 0x1680, 0x2000...0x2006, 0x2008...0x200A,
                 0x2028, 0x2029, 0x205F, 0x3000:
                return true
            default:
                return false
            }
        }
    }
}
