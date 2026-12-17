// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class CalculatorStateTests: XCTestCase {

    private func press(_ tokens: String, into state: inout CalculatorState) {
        for character in tokens {
            switch character {
            case "C": state.press(.clear)
            case "b": state.press(.backspace)
            case "(": state.press(.parentheses)
            case ")": state.press(.parentheses)
            case "=": state.press(.equals)
            case "+": state.press(.plus)
            case "-": state.press(.minus)
            case "*":
                state.press(.times)
            case "/": state.press(.divide)
            case "%": state.press(.percent)
            case ".": state.press(.decimal)
            default:
                if let digit = character.wholeNumberValue, (0...9).contains(digit) {
                    state.press(CalculatorKey.allCases[digit])
                } else {
                    XCTFail("未知测试按键：\(character)")
                }
            }
        }
    }

    func testBasicAdditionAndMultiplication() {
        var state = CalculatorState()
        press("1+2*3=", into: &state)
        XCTAssertEqual(state.display, "7")
        XCTAssertEqual(state.expression, "7")
        XCTAssertEqual(state.lastEquation, "1+2×3=7")
        XCTAssertEqual(state.commitText, "7")
        XCTAssertTrue(state.isEvaluated)
        XCTAssertFalse(state.hasError)
    }

    func testParenthesesEvaluation() {
        var state = CalculatorState()
        press("(1+2)*3=", into: &state)
        XCTAssertEqual(state.display, "9")
        XCTAssertEqual(state.lastEquation, "(1+2)×3=9")
        XCTAssertEqual(state.commitText, "9")
    }

    func testParenthesisAutoInsertion() {
        var state = CalculatorState()
        press("1", into: &state)
        state.press(.parentheses)
        XCTAssertEqual(state.expression, "1×(")
        press("2", into: &state)
        state.press(.parentheses)
        XCTAssertEqual(state.expression, "1×(2)")
        state.press(.parentheses)
        XCTAssertEqual(state.expression, "1×(2)×(")
    }

    func testDivisionByZeroShowsErrorAndBlocksCommit() {
        var state = CalculatorState()
        press("1/0=", into: &state)
        XCTAssertEqual(state.display, "表达式错误")
        XCTAssertTrue(state.hasError)
        XCTAssertNil(state.commitText)
        // 错误后输入数字会清空并重新开始。
        press("2", into: &state)
        XCTAssertEqual(state.display, "2")
        XCTAssertFalse(state.hasError)
    }

    func testMalformedExpressionShowsError() {
        var state = CalculatorState()
        press("2+=", into: &state)
        XCTAssertEqual(state.display, "表达式错误")
        XCTAssertTrue(state.hasError)
        XCTAssertNil(state.commitText)
        // 错误后按退格会清空。
        state.press(.backspace)
        XCTAssertEqual(state.display, "0")
        XCTAssertEqual(state.expression, "")
        XCTAssertFalse(state.hasError)
    }

    func testRepeatedEqualsKeepsResult() {
        var state = CalculatorState()
        press("1+2=", into: &state)
        XCTAssertEqual(state.display, "3")
        XCTAssertEqual(state.lastEquation, "1+2=3")
        state.press(.equals)
        XCTAssertEqual(state.display, "3")
        XCTAssertEqual(state.lastEquation, "3=3")
        state.press(.equals)
        XCTAssertEqual(state.display, "3")
    }

    func testOperatorReplacementAndMinus() {
        var state = CalculatorState()
        press("1+/", into: &state)
        XCTAssertEqual(state.display, "1÷")
        press("+-", into: &state)
        XCTAssertEqual(state.display, "1+−")
        press("2", into: &state)
        state.press(.equals)
        XCTAssertEqual(state.display, "-1")
    }

    func testEvaluatedNumberStartsNewExpressionButOperatorContinues() {
        var state = CalculatorState()
        press("1+2=", into: &state)
        state.press(.plus)
        XCTAssertEqual(state.display, "3+")
        state.press(.six)
        state.press(.equals)
        XCTAssertEqual(state.display, "9")
        state.press(.five)
        XCTAssertEqual(state.display, "5")
        press("1+2=", into: &state)
        XCTAssertEqual(state.display, "53", "结果后先输入数字会重新开始，后续数字继续追加")
    }

    func testBackspaceClearsResultAndEditsExpression() {
        var state = CalculatorState()
        press("12", into: &state)
        state.press(.backspace)
        XCTAssertEqual(state.display, "1")
        press("+2=", into: &state)
        XCTAssertEqual(state.display, "3")
        state.press(.backspace)
        XCTAssertEqual(state.display, "0")
        XCTAssertEqual(state.expression, "")
    }

    func testMaximumLengthIs96() {
        var state = CalculatorState()
        for _ in 0..<120 {
            state.press(.one)
        }
        XCTAssertEqual(state.expression.count, 96)
        XCTAssertEqual(state.display.count, 96)
    }

    func testClearResetsEverything() {
        var state = CalculatorState()
        press("12+3=", into: &state)
        state.press(.clear)
        XCTAssertEqual(state.display, "0")
        XCTAssertEqual(state.expression, "")
        XCTAssertEqual(state.lastEquation, "")
        XCTAssertFalse(state.isEvaluated)
        XCTAssertFalse(state.hasError)
        XCTAssertNil(state.commitText)
        XCTAssertNil(state.longPressCommitText)
    }

    func testEmptyEvaluateDoesNothingAndLongPressUsesLastEquation() {
        var state = CalculatorState()
        state.press(.equals)
        XCTAssertEqual(state.display, "0")
        XCTAssertNil(state.commitText)
        press("1+1=", into: &state)
        XCTAssertEqual(state.longPressCommitText, "1+1=2")
    }

    func testKeyIdentifiers() {
        XCTAssertEqual(CalculatorKey.one.identifier, "calc.1")
        XCTAssertEqual(CalculatorKey.plus.identifier, "calc.plus")
        XCTAssertEqual(CalculatorKey.times.identifier, "calc.times")
        XCTAssertEqual(CalculatorKey.equals.identifier, "calc.equals")
        XCTAssertEqual(CalculatorKey.zero.title, "0")
        XCTAssertEqual(CalculatorKey.minus.token, "−")
    }
}
