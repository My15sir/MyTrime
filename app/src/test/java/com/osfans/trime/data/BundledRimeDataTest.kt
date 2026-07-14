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

        "loads the MyTrime theme and native actions" {
            val root = Yaml.parseToYamlNode(sharedDir.resolve("mytrime.trime.yaml").readText()).mapping!!
            val theme = Theme.decode(root)

            theme.name shouldBe "同文风增强版"
            theme.presetKeys["mytrime_calculator"]?.command shouldBe "calculator"
            theme.presetKeys["mytrime_symbols"]?.command shouldBe "liquid_keyboard"
            theme.presetKeys["mytrime_clear_clipboard"]?.command shouldBe "clear_clipboard"
            theme.presetKeys["liquid_keyboard_emoji"]?.command shouldBe "liquid_keyboard"
            theme.presetKeys["liquid_keyboard_emoji"]?.option shouldBe "emoji"
        }
    })
