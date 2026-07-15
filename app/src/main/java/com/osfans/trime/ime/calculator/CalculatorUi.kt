/*
 * SPDX-FileCopyrightText: 2026 MyTrime contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

package com.osfans.trime.ime.calculator

import android.R
import android.content.Context
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.util.TypedValue
import android.view.Gravity
import android.view.ViewGroup
import android.widget.Button
import android.widget.GridLayout
import android.widget.LinearLayout
import androidx.appcompat.widget.AppCompatButton
import androidx.appcompat.widget.AppCompatTextView
import androidx.core.widget.TextViewCompat
import com.osfans.trime.data.theme.ColorManager
import com.osfans.trime.data.theme.Theme
import kotlin.math.roundToInt

internal class CalculatorUi(
    context: Context,
    theme: Theme,
) {
    val returnButton =
        AppCompatButton(context).apply {
            text = "键盘"
            isAllCaps = false
            minHeight = 0
            minWidth = 0
            gravity = Gravity.CENTER
            includeFontPadding = false
            setPadding(8.dp(context), 0, 8.dp(context), 0)
            textSize = 14f
            TextViewCompat.setAutoSizeTextTypeUniformWithConfiguration(
                this,
                10,
                14,
                1,
                TypedValue.COMPLEX_UNIT_SP,
            )
            setTextColor(ColorManager.getColor("key_text_color"))
            background = createButtonBackground(theme.generalStyle.roundCorner, context)
        }

    val displayView =
        AppCompatTextView(context).apply {
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
            maxLines = 2
            includeFontPadding = false
            setPadding(16.dp(context), 8.dp(context), 16.dp(context), 8.dp(context))
            setTextColor(ColorManager.getColor("candidate_text_color"))
            textSize = 22f
            typeface = Typeface.MONOSPACE
            setBackgroundColor(ColorManager.getColor("candidate_background"))
            TextViewCompat.setAutoSizeTextTypeUniformWithConfiguration(
                this,
                14,
                22,
                1,
                TypedValue.COMPLEX_UNIT_SP,
            )
        }

    val buttons = mutableMapOf<String, Button>()

    private val displayRow =
        LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(
                displayView,
                LinearLayout.LayoutParams(
                    0,
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    1f,
                ),
            )
            addView(
                returnButton,
                LinearLayout.LayoutParams(
                    64.dp(context),
                    ViewGroup.LayoutParams.MATCH_PARENT,
                ).apply {
                    setMargins(2.dp(context), 2.dp(context), 2.dp(context), 2.dp(context))
                },
            )
        }

    private val grid =
        GridLayout(context).apply {
            rowCount = 5
            columnCount = 4
            alignmentMode = GridLayout.ALIGN_BOUNDS
        }

    val root =
        LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(ColorManager.getColor("keyboard_back_color"))
            addView(
                displayRow,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    0,
                    1f,
                ),
            )
            addView(
                grid,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    0,
                    4f,
                ),
            )
        }

    init {
        val labels =
            listOf(
                "C",
                "⌫",
                "%",
                "÷",
                "7",
                "8",
                "9",
                "×",
                "4",
                "5",
                "6",
                "−",
                "1",
                "2",
                "3",
                "+",
                "()",
                "0",
                ".",
                "=",
            )
        labels.forEachIndexed { index, label ->
            val button =
                AppCompatButton(context).apply {
                    text = label
                    isAllCaps = false
                    minHeight = 0
                    minWidth = 0
                    gravity = Gravity.CENTER
                    includeFontPadding = false
                    setPadding(0, 0, 0, 0)
                    textSize = theme.generalStyle.keyTextSize.coerceAtMost(18f)
                    TextViewCompat.setAutoSizeTextTypeUniformWithConfiguration(
                        this,
                        12,
                        18,
                        1,
                        TypedValue.COMPLEX_UNIT_SP,
                    )
                    setTextColor(ColorManager.getColor("key_text_color"))
                    background = createButtonBackground(theme.generalStyle.roundCorner, context)
                }
            val params =
                GridLayout.LayoutParams().apply {
                    rowSpec = GridLayout.spec(index / 4, 1, 1f)
                    columnSpec = GridLayout.spec(index % 4, 1, 1f)
                    width = 0
                    height = 0
                    setMargins(2.dp(context), 2.dp(context), 2.dp(context), 2.dp(context))
                    setGravity(Gravity.FILL)
                }
            grid.addView(button, params)
            buttons[label] = button
        }
    }

    private fun createButtonBackground(
        cornerRadius: Float,
        context: Context,
    ) = StateListDrawable().apply {
        addState(
            intArrayOf(R.attr.state_pressed),
            roundedDrawable(ColorManager.getColor("hilited_key_back_color"), cornerRadius.dp(context)),
        )
        addState(
            intArrayOf(),
            roundedDrawable(ColorManager.getColor("key_back_color"), cornerRadius.dp(context)),
        )
    }

    private fun roundedDrawable(
        color: Int,
        radius: Float,
    ) = GradientDrawable().apply {
        shape = GradientDrawable.RECTANGLE
        setColor(color)
        cornerRadius = radius
    }

    private fun Int.dp(context: Context): Int = (this * context.resources.displayMetrics.density).roundToInt()

    private fun Float.dp(context: Context): Float = this * context.resources.displayMetrics.density
}
