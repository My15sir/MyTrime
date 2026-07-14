/*
 * SPDX-FileCopyrightText: 2026 MyTrime contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

package com.osfans.trime.ime.calculator

import java.math.BigDecimal
import java.math.MathContext

internal object ArithmeticExpressionEvaluator {
    private val mathContext = MathContext.DECIMAL64

    fun evaluate(rawExpression: String): String {
        require(rawExpression.length <= 256) { "Expression is too long" }
        val normalized =
            rawExpression
                .replace('×', '*')
                .replace('÷', '/')
                .replace('−', '-')
        val result = Parser(normalized).parse()
        return if (result.compareTo(BigDecimal.ZERO) == 0) {
            "0"
        } else {
            result.stripTrailingZeros().toPlainString()
        }
    }

    private class Parser(
        private val source: String,
    ) {
        private var position = 0

        fun parse(): BigDecimal {
            val value = parseExpression()
            skipWhitespace()
            require(position == source.length) { "Unexpected token at position $position" }
            return value
        }

        private fun parseExpression(): BigDecimal {
            var value = parseTerm()
            while (true) {
                value =
                    when {
                        consume('+') -> value.add(parseTerm(), mathContext)
                        consume('-') -> value.subtract(parseTerm(), mathContext)
                        else -> return value
                    }
            }
        }

        private fun parseTerm(): BigDecimal {
            var value = parseUnary()
            while (true) {
                value =
                    when {
                        consume('*') -> value.multiply(parseUnary(), mathContext)
                        consume('/') -> {
                            val divisor = parseUnary()
                            require(divisor.compareTo(BigDecimal.ZERO) != 0) { "Division by zero" }
                            value.divide(divisor, mathContext)
                        }
                        consume('%') -> {
                            val divisor = parseUnary()
                            require(divisor.compareTo(BigDecimal.ZERO) != 0) { "Division by zero" }
                            value.remainder(divisor, mathContext)
                        }
                        else -> return value
                    }
            }
        }

        private fun parseUnary(): BigDecimal = when {
            consume('+') -> parseUnary()
            consume('-') -> parseUnary().negate(mathContext)
            else -> parsePrimary()
        }

        private fun parsePrimary(): BigDecimal {
            if (consume('(')) {
                val value = parseExpression()
                require(consume(')')) { "Missing closing parenthesis" }
                return value
            }
            return parseNumber()
        }

        private fun parseNumber(): BigDecimal {
            skipWhitespace()
            val start = position
            var hasDigit = false
            var hasDecimalPoint = false
            while (position < source.length) {
                when (source[position]) {
                    in '0'..'9' -> {
                        hasDigit = true
                        position++
                    }
                    '.' -> {
                        if (hasDecimalPoint) break
                        hasDecimalPoint = true
                        position++
                    }
                    else -> break
                }
            }
            require(hasDigit) { "Number expected at position $start" }
            val token = source.substring(start, position)
            return BigDecimal(token, mathContext)
        }

        private fun consume(expected: Char): Boolean {
            skipWhitespace()
            if (source.getOrNull(position) != expected) return false
            position++
            return true
        }

        private fun skipWhitespace() {
            while (source.getOrNull(position)?.isWhitespace() == true) position++
        }
    }
}
