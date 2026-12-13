// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// 期望值全部来自 Android 版 Kotlin 实现（`BigDecimal` + `MathContext.DECIMAL64`）的实际输出。
final class ArithmeticExpressionEvaluatorTests: XCTestCase {
    // MARK: - 断言辅助

    private func assertValue(
        _ expression: String,
        _ expected: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        do {
            let actual = try ArithmeticExpressionEvaluator.evaluate(expression)
            XCTAssertEqual(actual, expected, "表达式 \(expression)", file: file, line: line)
        } catch {
            XCTFail("表达式 \(expression) 抛出 \(error)", file: file, line: line)
        }
    }

    private func assertError(
        _ expression: String,
        _ expected: ArithmeticExpressionError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(
            try ArithmeticExpressionEvaluator.evaluate(expression),
            "表达式 \(expression)",
            file: file,
            line: line
        ) { error in
            XCTAssertEqual(
                error as? ArithmeticExpressionError,
                expected,
                "表达式 \(expression)",
                file: file,
                line: line
            )
        }
    }

    // MARK: - 四则运算

    func testAdditionAndSubtraction() {
        assertValue("1+1", "2")
        assertValue("10-2-3", "5") // 同级左结合
        assertValue("42-58", "-16")
        assertValue("0.1+0.2", "0.3") // 十进制精确，不出现 0.30000000000000004
    }

    func testMultiplicationAndDivision() {
        assertValue("3.5*2", "7")
        assertValue("100/4", "25") // 整数结果不带 .0
        assertValue("8/2/2", "2") // 同级左结合
        assertValue("1/8", "0.125")
        assertValue("1/8*8", "1")
    }

    func testUnaryOperators() {
        assertValue("-5", "-5")
        assertValue("+5", "5")
        assertValue("--5", "5") // 一元运算符可叠加
        assertValue("-(2+3)*4", "-20")
    }

    func testOperatorPrecedence() {
        assertValue("1+2*3", "7")
        assertValue("2-3*4+5", "-5")
        assertValue("1+2*3-4/2", "5")
        assertValue("2*3+4*5", "26")
    }

    func testParentheses() {
        assertValue("(1+2)*3", "9")
        assertValue("2*(3+4)", "14")
        assertValue("((2))", "2")
        assertValue("((1+2)*(3+4))/2", "10.5")
    }

    // MARK: - 小数与结果格式化

    func testDecimalFormatting() {
        // 整数结果不带小数部分
        assertValue("1.50+0", "1.5")
        assertValue("1000000*1000000", "1000000000000")
        assertValue("1.0000001*1", "1.0000001")
        // 零统一输出 "0"
        assertValue("0", "0")
        assertValue("0.000", "0")
        assertValue("-0", "0")
        assertValue("1-1", "0")
        // 不使用科学计数法
        assertValue("0.0000001*0.0000001", "0.00000000000001")
    }

    func testSixteenSignificantDigits() {
        // DECIMAL64：16 位有效数字，HALF_EVEN
        assertValue("1/3", "0.3333333333333333")
        assertValue("2/3", "0.6666666666666667")
        assertValue("1/7", "0.1428571428571429")
        assertValue("22/7", "3.142857142857143")
        assertValue("2/3*3", "2") // 每次运算都舍入到 16 位，但此处恰好抵消
        assertValue("1.23456789012345678901234", "1.234567890123457")
        assertValue("0.5/9999999999999999", "0.00000000000000005000000000000001")
        assertValue("100000000000000000/3", "33333333333333330")
    }

    func testTrailingDecimalPoint() {
        // 已知差异：Kotlin 侧 BigDecimal("5.", mc) 抛未捕获的 NumberFormatException，这里不崩溃
        assertValue("5.", "5")
        assertValue("2*5.", "10")
    }

    // MARK: - 取余

    func testRemainder() {
        assertValue("17%5", "2")
        assertValue("-17%5", "-2") // 商向零截断，余数符号随被除数
        assertValue("5%-3", "2")
        assertValue("1.5%0.4", "0.3")
        assertValue("7%7", "0")
        // 16 位整数商仍允许：10000000000000000 / 3 的整数商恰为 16 位
        assertValue("10000000000000000%3", "1")
        assertValue("9999999999999999%2", "1")
        assertValue("0%5", "0")
    }

    func testRemainderIntegerPartTooLong() {
        // 整数商需要超过 16 位有效数字才能表示：Java 抛 ArithmeticException("Division impossible")
        assertError("100000000000000000%7", .divisionImpossible)
        assertError("9999999999999999%0.5", .divisionImpossible)
        // 整数商恰为 10^16（17 位）也要报错，即使余数恰好为 0
        assertError("10000000000000000%1", .divisionImpossible)
        assertError("5000000000000000%0.5", .divisionImpossible)
        assertError("1%0.00000000000000001", .divisionImpossible)
    }

    // MARK: - 错误处理

    func testDivisionByZero() {
        assertError("1/0", .divisionByZero)
        assertError("1/0.0", .divisionByZero)
        assertError("5%0", .divisionByZero)
    }

    func testMissingClosingParenthesis() {
        assertError("1+(2*3", .missingClosingParenthesis)
        assertError("(", .numberExpected(position: 1)) // 括号内先要求数字
    }

    func testNumberExpected() {
        assertError("", .numberExpected(position: 0))
        assertError("1+", .numberExpected(position: 2))
        assertError("2**3", .numberExpected(position: 2))
        assertError("*3", .numberExpected(position: 0))
    }

    func testUnexpectedToken() {
        assertError("(1+2))", .unexpectedToken(position: 5))
        assertError("1..2", .unexpectedToken(position: 2))
        assertError("1.2.3", .unexpectedToken(position: 3))
        assertError("3 3", .unexpectedToken(position: 2))
        assertError("1\u{3000}2", .unexpectedToken(position: 2)) // U+3000 是全角空格
    }

    func testExpressionLengthLimit() {
        // 256 个 UTF-16 码元以内可求值
        let allowed = String(repeating: "1+", count: 127) + "1"
        XCTAssertEqual(allowed.utf16.count, 255)
        assertValue(allowed, "128")
        // 超出上限
        let tooLong = String(repeating: "1+", count: 128) + "1"
        XCTAssertEqual(tooLong.utf16.count, 257)
        assertError(tooLong, .expressionTooLong)
    }

    func testResultOutOfRange() {
        // Foundation.Decimal 的十进制指数上限约 ±127，超出范围时显式报错而不是返回 NaN
        assertError(String(repeating: "1", count: 256), .resultOutOfRange)
    }

    // MARK: - 输入归一化

    func testUnicodeOperatorsAndWhitespace() {
        assertValue("6×7", "42")
        assertValue("1÷8", "0.125")
        assertValue("5−8", "-3") // U+2212
        assertValue("  42  ", "42")
        assertValue("1 + 2 × 3", "7")
        assertValue("\t1\n+\r2 ", "3")
    }
}

final class AppGroupTests: XCTestCase {
    func testIdentifiers() {
        XCTAssertEqual(AppGroup.appGroupIdentifier, "group.com.my15sir.mytrime")
        XCTAssertEqual(AppGroup.rimeUserDirectoryName, "Rime")
    }
}
