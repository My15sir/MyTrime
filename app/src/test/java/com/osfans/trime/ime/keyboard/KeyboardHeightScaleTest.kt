// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

package com.osfans.trime.ime.keyboard

import io.kotest.core.spec.style.StringSpec
import io.kotest.matchers.shouldBe

class KeyboardHeightScaleTest :
    StringSpec({
        "keeps the theme height at one hundred percent" {
            scaleKeyboardHeight(262, 100) shouldBe 262
        }

        "scales and rounds the theme height" {
            scaleKeyboardHeight(262, 70) shouldBe 183
            scaleKeyboardHeight(262, 105) shouldBe 275
            scaleKeyboardHeight(262, 140) shouldBe 367
        }
    })
