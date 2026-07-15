/*
 * SPDX-FileCopyrightText: 2026 MyTrime contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

package com.osfans.trime.ime.calculator

import android.view.View
import com.osfans.trime.R
import com.osfans.trime.data.theme.Theme
import com.osfans.trime.ime.core.TrimeInputMethodService
import com.osfans.trime.ime.keyboard.KeyboardWindow
import com.osfans.trime.ime.window.BoardWindow
import com.osfans.trime.ime.window.BoardWindowManager
import org.kodein.di.instance

class CalculatorWindow : BoardWindow.BarBoardWindow() {
    private val service: TrimeInputMethodService by di.instance()
    private val theme: Theme by di.instance()
    private val windowManager: BoardWindowManager by di.instance()

    private lateinit var ui: CalculatorUi
    private var expression = ""
    private var lastEquation = ""
    private var evaluated = false
    private var hasError = false

    override val title: String
        get() = context.getString(R.string.calculator)

    override fun onCreateView(): View = CalculatorUi(context, theme).also { calculatorUi ->
        ui = calculatorUi
        calculatorUi.buttons.forEach { (label, button) ->
            button.setOnClickListener { handleButton(label) }
        }
        calculatorUi.displayView.setOnClickListener { commitDisplayedText() }
        calculatorUi.displayView.setOnLongClickListener {
            commitText(lastEquation.ifEmpty { expression })
            true
        }
        calculatorUi.returnButton.setOnClickListener {
            windowManager.attachWindow(KeyboardWindow)
        }
        render()
    }.root

    private fun handleButton(label: String) {
        when (label) {
            "C" -> clear()
            "⌫" -> backspace()
            "()" -> appendParenthesis()
            "=" -> evaluate()
            else -> append(label)
        }
    }

    private fun append(token: String) {
        if (hasError || evaluated && token !in OPERATORS) clear()
        if (evaluated) evaluated = false

        val lastToken = expression.lastOrNull()?.toString()
        if (token in OPERATORS && lastToken?.let { it in OPERATORS } == true) {
            expression =
                if (token == "−" && lastToken != "−") {
                    expression + token
                } else {
                    expression.dropLast(1) + token
                }
        } else if (expression.length < MAX_EXPRESSION_LENGTH) {
            expression += token
        }
        render()
    }

    private fun appendParenthesis() {
        if (hasError || evaluated) clear()
        val opens = expression.count { it == '(' }
        val closes = expression.count { it == ')' }
        val last = expression.lastOrNull()
        expression +=
            when {
                opens > closes && last?.let { it.isDigit() || it == ')' } == true -> ")"
                last?.let { it.isDigit() || it == ')' } == true -> "×("
                else -> "("
            }
        render()
    }

    private fun backspace() {
        if (hasError || evaluated) {
            clear()
        } else if (expression.isNotEmpty()) {
            expression = expression.dropLast(1)
            render()
        }
    }

    private fun evaluate() {
        if (expression.isBlank()) return
        val source = expression
        runCatching { ArithmeticExpressionEvaluator.evaluate(source) }
            .onSuccess { result ->
                expression = result
                lastEquation = "$source=$result"
                evaluated = true
                hasError = false
                render()
            }.onFailure {
                hasError = true
                evaluated = false
                ui.displayView.text = context.getString(R.string.calculator_error)
            }
    }

    private fun clear() {
        expression = ""
        lastEquation = ""
        evaluated = false
        hasError = false
        render()
    }

    private fun render() {
        ui.displayView.text = expression.ifEmpty { "0" }
    }

    private fun commitDisplayedText() {
        if (!hasError) commitText(expression)
    }

    private fun commitText(text: String) {
        if (text.isBlank()) return
        service.commitText(text)
        windowManager.attachWindow(KeyboardWindow)
    }

    override fun onAttached() {}

    override fun onDetached() {}

    private companion object {
        const val MAX_EXPRESSION_LENGTH = 96
        val OPERATORS = setOf("+", "−", "×", "÷", "%")
    }
}
