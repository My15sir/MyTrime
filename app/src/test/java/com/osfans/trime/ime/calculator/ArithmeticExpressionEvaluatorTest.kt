// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

package com.osfans.trime.ime.calculator

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.core.spec.style.StringSpec
import io.kotest.matchers.shouldBe

class ArithmeticExpressionEvaluatorTest :
    StringSpec({
        "respects operator precedence" {
            ArithmeticExpressionEvaluator.evaluate("1+2×3") shouldBe "7"
        }

        "supports parentheses and unary signs" {
            ArithmeticExpressionEvaluator.evaluate("-(2+3)×4") shouldBe "-20"
        }

        "supports decimal division" {
            ArithmeticExpressionEvaluator.evaluate("1÷8") shouldBe "0.125"
        }

        "supports modulo" {
            ArithmeticExpressionEvaluator.evaluate("17%5") shouldBe "2"
        }

        "rejects division by zero" {
            shouldThrow<IllegalArgumentException> {
                ArithmeticExpressionEvaluator.evaluate("1÷0")
            }
        }

        "rejects malformed expressions" {
            shouldThrow<IllegalArgumentException> {
                ArithmeticExpressionEvaluator.evaluate("1+(2×3")
            }
        }
    })
