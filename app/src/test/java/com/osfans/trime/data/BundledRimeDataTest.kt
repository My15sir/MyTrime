// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

package com.osfans.trime.data

import com.osfans.trime.data.theme.Theme
import com.osfans.trime.util.yaml.Yaml
import com.osfans.trime.util.yaml.int
import com.osfans.trime.util.yaml.mapping
import com.osfans.trime.util.yaml.sequence
import com.osfans.trime.util.yaml.string
import io.kotest.core.spec.style.StringSpec
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import java.io.File

class BundledRimeDataTest :
    StringSpec({
        val sharedDir = File("src/main/assets/shared")

        "ships only the curated Rime resource set" {
            val expected =
                listOf(
                    "PY_c.dict.yaml",
                    "PY_c.schema.yaml",
                    "default.yaml",
                    "double_pinyin_flypy.schema.yaml",
                    "mytrime.trime.yaml",
                    "opencc/emoji.json",
                    "opencc/emoji.txt",
                    "pinyin_simp.dict.yaml",
                    "rime.lua",
                    "symbols.yaml",
                    "tigress.dict.yaml",
                    "tigress.extended.dict.yaml",
                    "tigress.schema.yaml",
                    "tigress_ci.dict.yaml",
                    "tigress_simp_ci.dict.yaml",
                )
            val actual =
                sharedDir
                    .walkTopDown()
                    .filter(File::isFile)
                    .map { it.relativeTo(sharedDir).invariantSeparatorsPath }
                    .sorted()
                    .toList()

            actual shouldContainExactly expected.sorted()
        }

        "enables exactly the requested schemas" {
            val root = Yaml.parseToYamlNode(sharedDir.resolve("default.yaml").readText()).mapping!!
            val schemas =
                root["schema_list"]!!
                    .sequence!!
                    .map { it.mapping!!["schema"]!!.string!! }

            schemas shouldContainExactly listOf("double_pinyin_flypy", "PY_c", "tigress")
        }

        "keeps Emoji candidates enabled for every bundled schema" {
            listOf("double_pinyin_flypy", "PY_c", "tigress").forEach { schemaId ->
                val root =
                    Yaml.parseToYamlNode(sharedDir.resolve("$schemaId.schema.yaml").readText()).mapping!!
                val emojiSwitch =
                    root["switches"]!!
                        .sequence!!
                        .map { it.mapping!! }
                        .single { it["name"]!!.string == "emoji" }
                val filters =
                    root["engine"]!!
                        .mapping!!["filters"]!!
                        .sequence!!
                        .map { it.string!! }
                val emojiConfig = root["emoji"]!!.mapping!!

                emojiSwitch["reset"]!!.int shouldBe 1
                filters shouldContain "simplifier@emoji"
                emojiConfig["opencc_config"]!!.string shouldBe "emoji.json"
                emojiConfig["option_name"]!!.string shouldBe "emoji"
            }
            sharedDir.resolve("opencc/emoji.json").readText().contains("emoji.txt") shouldBe true
        }

        "adds current date and time candidates to every bundled schema" {
            listOf("double_pinyin_flypy", "PY_c", "tigress").forEach { schemaId ->
                val root =
                    Yaml.parseToYamlNode(sharedDir.resolve("$schemaId.schema.yaml").readText()).mapping!!
                val filters =
                    root["engine"]!!
                        .mapping!!["filters"]!!
                        .sequence!!
                        .map { it.string!! }

                filters shouldContain "lua_filter@current_date_time_filter"
            }

            val script = sharedDir.resolve("rime.lua").readText()
            script.contains("candidate.text == \"时间\"") shouldBe true
            script.contains("os.date(\"%H:%M:%S\")") shouldBe true
            script.contains("candidate.text == \"日期\"") shouldBe true
            script.contains("os.date(\"%Y-%m-%d\")") shouldBe true
        }

        "loads the MyTrime theme and native actions" {
            val root = Yaml.parseToYamlNode(sharedDir.resolve("mytrime.trime.yaml").readText()).mapping!!
            val theme = Theme.decode(root)
            val defaultColors = theme.colorSchemes.single { it.id == "default" }.colors
            val defaultKeyboard = theme.presetKeyboards.getValue("default")
            val letterKeyboard = theme.presetKeyboards.getValue("letter")

            theme.name shouldBe "同文风增强版"
            theme.generalStyle.candidateSpacing shouldBe 2f
            theme.generalStyle.candidateTextSize shouldBe 20f
            theme.generalStyle.commentHeight shouldBe 15
            theme.generalStyle.commentPosition shouldBe
                com.osfans.trime.data.theme.model.GeneralStyle.CommentPosition.TOP
            theme.generalStyle.commentTextSize shouldBe 13f
            theme.generalStyle.keyTextSize shouldBe 21f
            theme.generalStyle.labelTextSize shouldBe 18f
            theme.liquidKeyboard.singleWidth shouldBe 60
            theme.liquidKeyboard.keyHeight shouldBe 40
            defaultColors["dark_scheme"] shouldBe null
            defaultColors["hilited_candidate_back_color"]?.lowercase() shouldBe "0x00000000"
            defaultColors["hilited_candidate_text_color"]?.lowercase() shouldBe "0xff007dc7"
            defaultColors["key_back_color"]?.lowercase() shouldBe "0xffffffff"
            defaultColors["keyboard_back_color"]?.lowercase() shouldBe "0xffe5e6eb"
            defaultColors["bksb"]?.lowercase() shouldBe "0xffe63549"
            defaultColors["hcb"]?.lowercase() shouldBe "0xff007dc7"
            defaultKeyboard.name shouldBe "默认26键"
            defaultKeyboard.author shouldBe "SivanLaai"
            defaultKeyboard.height shouldBe 53f
            defaultKeyboard.horizontalGap shouldBe 4
            defaultKeyboard.verticalGap shouldBe 10
            defaultKeyboard.lock shouldBe true
            defaultKeyboard.asciiKeyboard shouldBe "letter"
            defaultKeyboard.keys.takeLast(5).map { it.width } shouldContainExactly
                listOf(17f, 14f, 38f, 14f, 17f)
            defaultKeyboard.keys.takeLast(5).map { it.click } shouldContainExactly
                listOf("Keyboard_number", ",", "space", ".", "Return")
            letterKeyboard.name shouldBe "letter26键"
            letterKeyboard.author shouldBe "SivanLaai"
            letterKeyboard.asciiMode shouldBe true
            letterKeyboard.height shouldBe defaultKeyboard.height
            letterKeyboard.horizontalGap shouldBe defaultKeyboard.horizontalGap
            letterKeyboard.verticalGap shouldBe defaultKeyboard.verticalGap
            letterKeyboard.keys.map { it.width } shouldContainExactly
                defaultKeyboard.keys.map { it.width }
            letterKeyboard.keys.map { it.keyBackColor } shouldContainExactly
                defaultKeyboard.keys.map { it.keyBackColor }
            theme.presetKeys["mytrime_calculator"]?.command shouldBe "calculator"
            theme.presetKeys["mytrime_symbols"]?.command shouldBe "liquid_keyboard"
            theme.presetKeys["mytrime_clear_clipboard"]?.command shouldBe "clear_clipboard"
            theme.presetKeys["liquid_keyboard_emoji"]?.command shouldBe "liquid_keyboard"
            theme.presetKeys["liquid_keyboard_emoji"]?.option shouldBe "emoji"
        }
    })
