// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import UIKit
import XCTest

/// 键盘预览页的端到端 UI 测试。
///
/// 为什么测预览页而不是系统键盘：键盘扩展要用户在系统设置里手动启用、还要跨
/// 进程驱动，CI 上不可靠；预览页嵌入的是**同一套** `KeyboardView` /
/// `CandidateBarView` / `InputController`（见 `ios/MyTrime/KeyboardPreviewView.swift`），
/// 因此这里验证的正是扩展里那份输入链路。
///
/// 前提：内置预编译词库加载完成（`engine.status` 变成“已就绪”），最长等 120s。
/// XCUIApplication / XCUIElement 在 Xcode 16+ 是 `@MainActor`：测试方法与辅助
/// 函数显式标 `@MainActor`（与 Xcode 模板一致），`setUpWithError` 保持非隔离。
final class KeyboardPreviewUITests: XCTestCase {

    private static let engineTimeout: TimeInterval = 120

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - 用例

    /// 中文（默认方案小鹤双拼）：点 n-i-h-c → 出现候选 → 空格上屏“你好”。
    @MainActor
    func testTypeNihcProducesNihao() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)
        attachScreenshot(app, name: "01-preview-light")

        // 小鹤双拼：ni + hc（hc = hao）
        for identifier in ["key.n", "key.i", "key.h", "key.c"] {
            tapKey(app, identifier)
        }

        let firstCandidate = element(app, "candidate.0")
        XCTAssertTrue(firstCandidate.waitForExistence(timeout: 15),
                      "输入 nihc 后没有出现候选：\n\(app.debugDescription)")
        attachScreenshot(app, name: "02-nihao-candidates")

        tapKey(app, "key.space")

        let value = textFieldValue(app)
        XCTAssertTrue(value.contains("你好"), "空格应上屏“你好”，实际文本：\(value)")
        attachScreenshot(app, name: "03-nihao-committed")

        // 浅色模式读回：页面空白区应接近白色（与深色用例互为对照）。
        let light = try XCTUnwrap(luminance(of: app.screenshot(), x: 0.5, y: 0.5))
        XCTAssertGreaterThan(light, 0.8, "浅色模式下页面背景应为浅色，亮度 \(light)")
    }

    /// 深色模式：启动参数强制深色，先截主键盘深色图，再输入 nihc 截图并对像素做亮度断言。
    @MainActor
    func testDarkModeRendersDarkPalette() throws {
        let app = launchApp(extraArguments: ["-MyTrimeUITestDarkMode"])
        waitForEngineReady(app)
        openKeyboardPreview(app)
        XCTAssertTrue(element(app, "key.q").waitForExistence(timeout: 15))
        attachScreenshot(app, name: "26-main-keyboard-dark")

        for identifier in ["key.n", "key.i", "key.h", "key.c"] {
            tapKey(app, identifier)
        }
        XCTAssertTrue(element(app, "candidate.0").waitForExistence(timeout: 15))

        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "04-preview-dark"
        attachment.lifetime = .keepAlways
        add(attachment)

        let page = try XCTUnwrap(luminance(of: screenshot, x: 0.5, y: 0.5))
        XCTAssertLessThan(page, 0.2, "深色模式下页面背景应为深色，亮度 \(page)")
    }

    @MainActor
    func testEnglishAndNumberLayouts() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "toolbar.mode")
        tapKey(app, "key.shift")
        attachScreenshot(app, name: "28-english-shift")
        tapKey(app, "key.h")
        tapKey(app, "key.i")

        var value = textFieldValue(app)
        XCTAssertTrue(value.contains("Hi"), "En 模式 Shift + h + i 应输出“Hi”，实际：\(value)")

        tapKey(app, "toolbar.mode")
        tapKey(app, "key.layout.number")
        XCTAssertTrue(element(app, "key.1").waitForExistence(timeout: 10))
        attachScreenshot(app, name: "27-number-layout")
        tapKey(app, "key.1")
        tapKey(app, "key.2")
        tapKey(app, "key.symbol.plus")

        value = textFieldValue(app)
        XCTAssertTrue(value.contains("12+"), "数字布局应输出“12+”，实际：\(value)")

        tapKey(app, "key.layout.chinese")
        XCTAssertTrue(element(app, "key.q").waitForExistence(timeout: 10),
                      "点返回键应回到主键盘")
    }

    /// 虎码反查：切到虎码，在 z 键上滑触发 `` ` `` 进入反查，再输入 ni 出现候选。
    @MainActor
    func testBacktickSwipeEntersReverseLookup() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "toolbar.schema")
        let toTigress = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "虎"),
            object: element(app, "toolbar.schema"))
        XCTAssertEqual(XCTWaiter().wait(for: [toTigress], timeout: 10), .completed,
                       "应切到虎码，实际：\(element(app, "toolbar.schema").label)")

        let zKey = element(app, "key.z")
        XCTAssertTrue(zKey.waitForExistence(timeout: 15), "找不到 key.z")
        let start = zKey.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 0, dy: -40))
        start.press(forDuration: 0.05, thenDragTo: end)

        let preedit = element(app, "candidate.preedit")
        XCTAssertTrue(preedit.waitForExistence(timeout: 15),
                      "z 键上滑后未进入反查组字：\n\(app.debugDescription)")
        XCTAssertTrue(preedit.label.contains("`") || preedit.label.contains("〔双拼〕"),
                      "反查预编辑应含 ` 或〔双拼〕，实际：\(preedit.label)")

        tapKey(app, "key.n")
        tapKey(app, "key.i")
        let firstCandidate = element(app, "candidate.0")
        XCTAssertTrue(firstCandidate.waitForExistence(timeout: 15),
                      "反查输入 ni 后没有出现候选：\n\(app.debugDescription)")
        attachScreenshot(app, name: "20-tigress-reverse-lookup")
    }

    /// 第一排按键短按（< 0.3s 长按阈值）：应按点击处理（进组字而非长按上屏 1），并截图。
    @MainActor
    func testTopRowPopupAboveKey() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        let qKey = element(app, "key.q")
        XCTAssertTrue(qKey.waitForExistence(timeout: 15), "找不到 key.q")
        qKey.press(forDuration: 0.12)
        attachScreenshot(app, name: "21-popup-top-row")
        XCTAssertTrue(element(app, "candidate.preedit").waitForExistence(timeout: 10),
                      "短按 key.q（< 0.3s）应按点击进入组字而非触发长按 1")
        XCTAssertFalse(textFieldValue(app).contains("1"),
                       "短按 key.q 不应上屏 1，实际：\(textFieldValue(app))")
    }

    /// 6.3 英寸竖屏键盘总高 260（候选栏 44 + 键盘 216）、4 行每行 54pt、按键可见高 48pt（≥ 47pt）。
    @MainActor
    func testKeyHeightAtLeast47() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        let qKey = element(app, "key.q")
        XCTAssertTrue(qKey.waitForExistence(timeout: 15), "找不到 key.q")
        attachScreenshot(app, name: "25-main-keyboard-light")
        XCTAssertGreaterThanOrEqual(qKey.frame.height, 47,
                                    "竖屏按键可见高度应 ≥ 47pt（设计值 48pt），实际：\(qKey.frame.height)")
    }

    /// 中文模式按 Shift 再按字母：大写直接上屏，之后仍可继续输入中文。
    @MainActor
    func testChineseShiftTypesUppercaseDirectly() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "key.shift")
        attachScreenshot(app, name: "30-chinese-shift")
        tapKey(app, "key.a")
        XCTAssertTrue(textFieldValue(app).contains("A"),
                      "中文模式 Shift + a 应直接上屏“A”，实际：\(textFieldValue(app))")
        XCTAssertFalse(element(app, "candidate.preedit").exists, "大写字母不应进入组字")

        tapKey(app, "key.n")
        XCTAssertTrue(element(app, "candidate.preedit").waitForExistence(timeout: 10),
                      "输入大写后应仍为中文模式")
    }

    /// 长按 Shift 锁定大写，连续输入都是大写；再点一下恢复中文输入。
    @MainActor
    func testShiftLongPressLocksUppercase() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        let shift = element(app, "key.shift")
        XCTAssertTrue(shift.waitForExistence(timeout: 15), "找不到 key.shift")
        shift.press(forDuration: 0.6)
        attachScreenshot(app, name: "31-shift-locked")
        for identifier in ["key.a", "key.b", "key.c"] { tapKey(app, identifier) }
        XCTAssertTrue(textFieldValue(app).contains("ABC"),
                      "长按 Shift 后应连续输出大写，实际：\(textFieldValue(app))")

        tapKey(app, "key.shift")
        tapKey(app, "key.n")
        XCTAssertTrue(element(app, "candidate.preedit").waitForExistence(timeout: 10),
                      "再点 Shift 后应恢复中文输入")
    }

    /// 长按 key.f（> 0.3s）应直接上屏中文分号「；」。
    @MainActor
    func testLongPressInsertsSymbol() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        let fKey = element(app, "key.f")
        XCTAssertTrue(fKey.waitForExistence(timeout: 15), "找不到 key.f")
        fKey.press(forDuration: 0.5)

        let field = app.textFields["preview.textField"]
        let inserted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", "；"),
            object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [inserted], timeout: 10), .completed,
                       "长按 key.f 应上屏“；”，实际：\(textFieldValue(app))")
    }

    /// 数字页：点按出数字、运算符与 `，@ 。`，长按符号键出其他常用符号。
    @MainActor
    func testNumberLayoutPunctuation() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "key.layout.number")
        for identifier in ["key.1", "key.punct.comma", "key.symbol.at", "key.0", "key.punct.period"] {
            tapKey(app, identifier)
        }
        for identifier in ["key.symbol.plus", "key.symbol.hyphen", "key.symbol.asterisk",
                           "key.symbol.slash", "key.punct.comma", "key.punct.period", "key.symbol.at"] {
            element(app, identifier).press(forDuration: 0.6)
        }
        // 长按 * 得成对括号且光标在括号内，后面的符号都落在里面。
        XCTAssertEqual(textFieldValue(app), "1，@0。=%(！？.:)")
    }

    /// 成对符号上屏后光标落在括号内：英文状态长按 m 得 `()`，再输 a 得 `(a)`。
    @MainActor
    func testPairLeavesCursorInside() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "toolbar.mode")
        element(app, "key.m").press(forDuration: 0.6)
        tapKey(app, "key.a")
        XCTAssertEqual(textFieldValue(app), "(a)")
    }

    /// 组字中左滑退格键清空编码且不残留预编辑。
    @MainActor
    func testBackspaceSwipeLeftClearsComposition() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "key.n")
        tapKey(app, "key.i")
        let preedit = element(app, "candidate.preedit")
        XCTAssertTrue(preedit.waitForExistence(timeout: 15), "输入 ni 后未出现预编辑")

        let backspace = element(app, "key.backspace")
        XCTAssertTrue(backspace.waitForExistence(timeout: 10), "找不到 key.backspace")
        let start = backspace.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: -45, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: end)

        let cleared = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: preedit)
        XCTAssertEqual(XCTWaiter().wait(for: [cleared], timeout: 10), .completed,
                       "左滑退格应清空组字")
        let value = textFieldValue(app)
        XCTAssertFalse(value.contains("你"), "左滑退格清空编码不应上屏文字，实际：\(value)")
    }

    /// 空格键横滑移动光标且抬手不输出空格。
    @MainActor
    func testSpaceSlideMovesCursor() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "toolbar.mode")
        tapKey(app, "key.a")
        tapKey(app, "key.b")
        tapKey(app, "key.c")
        XCTAssertTrue(textFieldValue(app).contains("abc"))

        let space = element(app, "key.space")
        XCTAssertTrue(space.waitForExistence(timeout: 10), "找不到 key.space")
        let start = space.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        let end = start.withOffset(CGVector(dx: -36, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: end)

        tapKey(app, "key.x")
        let value = textFieldValue(app)
        XCTAssertTrue(value.contains("x"), "移动光标后输入 x 应写入文本，实际：\(value)")
        XCTAssertFalse(value.hasSuffix("x"), "光标左移后 x 不应落在末尾，实际：\(value)")
        XCTAssertFalse(value.contains(" "), "空格横滑不应输出空格，实际：\(value)")
    }

    /// g 键下滑收起键盘。
    @MainActor
    func testSwipeDownOnGDismisses() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        let gKey = element(app, "key.g")
        XCTAssertTrue(gKey.waitForExistence(timeout: 15), "找不到 key.g")
        let start = gKey.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 0, dy: 45))
        start.press(forDuration: 0.05, thenDragTo: end)

        let dismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: gKey)
        XCTAssertEqual(XCTWaiter().wait(for: [dismissed], timeout: 10), .completed,
                       "g 键下滑应触发收起键盘")
    }

    /// 工具栏 `中/En` 切换后，rime 进入 ascii_mode，字母直接上屏。
    @MainActor
    func testToolbarModeToggle() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "toolbar.mode")
        let mode = element(app, "toolbar.mode")
        let toEnglish = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "En"), object: mode)
        XCTAssertEqual(XCTWaiter().wait(for: [toEnglish], timeout: 5), .completed,
                       "切换后工具栏状态应为 En，实际：\(mode.label)")
        attachScreenshot(app, name: "07-toolbar-mode-en")

        tapKey(app, "key.a")
        let value = textFieldValue(app)
        XCTAssertTrue(value.contains("a"), "ascii_mode 下按 a 应直接上屏 a，实际：\(value)")
        attachScreenshot(app, name: "08-toolbar-ascii-a")
    }

    /// 符号面板：打开即显示常用且第 0 项为「，」并上屏；切中文 Tab 截图；不含「表情」Tab；深色模式亮度断言。
    @MainActor
    func testSymbolPanelInsertsSymbol() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "toolbar.symbols")
        let firstCommon = element(app, "symbols.item.0.0")
        XCTAssertTrue(firstCommon.waitForExistence(timeout: 10),
                      "打开符号面板应默认显示常用且存在 symbols.item.0.0")
        XCTAssertEqual(firstCommon.label, "，",
                       "常用面板第 0 项应为「，」，实际：\(firstCommon.label)")
        firstCommon.tap()
        let value = textFieldValue(app)
        XCTAssertTrue(value.contains("，"), "点击常用符号“，”后文本框应含“，”，实际：\(value)")

        tapKey(app, "symbols.tab.1")
        XCTAssertTrue(element(app, "symbols.item.1.0").waitForExistence(timeout: 10),
                      "切到中文 Tab 后应出现符号网格")
        attachScreenshot(app, name: "11-symbols-cn")

        XCTAssertFalse(app.buttons["表情"].exists,
                       "符号面板不应存在标题为「表情」的 Tab")

        app.terminate()
        let darkApp = launchApp(extraArguments: ["-MyTrimeUITestDarkMode"])
        waitForEngineReady(darkApp)
        openKeyboardPreview(darkApp)
        tapKey(darkApp, "toolbar.symbols")
        XCTAssertTrue(element(darkApp, "symbols.item.0.0").waitForExistence(timeout: 10),
                      "深色模式打开符号面板失败")
        let darkShot = darkApp.screenshot()
        let attachment = XCTAttachment(screenshot: darkShot)
        attachment.name = "13-symbols-dark"
        attachment.lifetime = .keepAlways
        add(attachment)

        // 取网格右侧留白（面板背景）而非文字，避免采到高亮字形。
        let panel = try XCTUnwrap(luminance(of: darkShot, x: 0.99, y: 0.80))
        XCTAssertLessThan(panel, 0.2, "深色模式下符号面板背景应为深色，亮度 \(panel)")
    }

    /// 表情面板独立入口：点工具栏「表情」打开，首项为 🙂 并可点击上屏，且不含符号 Tab。
    @MainActor
    func testEmojiPanelIsSeparate() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "toolbar.emoji")
        let firstEmoji = element(app, "emoji.item.0.0")
        XCTAssertTrue(firstEmoji.waitForExistence(timeout: 10),
                      "打开表情面板后未找到 emoji.item.0.0：\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["中文"].exists,
                       "表情面板不应出现符号面板的「中文」Tab")
        firstEmoji.tap()

        let value = textFieldValue(app)
        XCTAssertTrue(value.contains("🙂"),
                      "点击 emoji.item.0.0 后文本框应含「🙂」，实际：\(value)")
        attachScreenshot(app, name: "12-emoji-panel")
    }

    /// 候选默认不含表情：小鹤双拼输入 hc，首选含「好」，第 2–6 个候选不含表情。
    @MainActor
    func testCandidatesHaveNoEmoji() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "key.h")
        tapKey(app, "key.c")

        let firstCandidate = element(app, "candidate.0")
        XCTAssertTrue(firstCandidate.waitForExistence(timeout: 15),
                      "输入 hc 后没有出现候选：\n\(app.debugDescription)")
        XCTAssertTrue(firstCandidate.label.contains("好"),
                      "小鹤双拼输入 hc 首选应含「好」，实际：\(firstCandidate.label)")

        let forbiddenEmoji = ["👌", "👍", "🆗", "🙆"]
        for index in 1...5 {
            let candidate = element(app, "candidate.\(index)")
            XCTAssertTrue(candidate.waitForExistence(timeout: 10),
                          "缺少候选 candidate.\(index)")
            let label = candidate.label
            for emoji in forbiddenEmoji {
                XCTAssertFalse(label.contains(emoji),
                               "candidate.\(index) 不应含表情 \(emoji)，实际：\(label)")
            }
            XCTAssertFalse(label.unicodeScalars.contains { $0.properties.isEmojiPresentation },
                           "candidate.\(index) 不应含 emoji 展示字符，实际：\(label)")
        }
        attachScreenshot(app, name: "29-candidates-no-emoji")
    }

    /// 方案键：默认小鹤双拼显示“鹤”，点击循环切到虎码（显示“虎”），
    /// 切完后输入虎码一码字 `u` 应出“的”（编码与 RimeEngineTests.testTigress 一致）。
    @MainActor
    func testSchemaKeyCyclesToTigress() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        let schemaKey = element(app, "toolbar.schema")
        XCTAssertTrue(schemaKey.waitForExistence(timeout: 15), "工具栏缺少方案键")
        XCTAssertTrue(schemaKey.label.contains("鹤"),
                      "默认方案键应显示“鹤”（小鹤双拼），实际：\(schemaKey.label)")
        attachScreenshot(app, name: "14-toolbar-schema-flypy")

        tapKey(app, "toolbar.schema")
        let toTigress = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "虎"),
            object: element(app, "toolbar.schema"))
        XCTAssertEqual(XCTWaiter().wait(for: [toTigress], timeout: 10), .completed,
                       "点击方案键后应切到虎码并显示“虎”，实际：\(element(app, "toolbar.schema").label)")
        attachScreenshot(app, name: "15-toolbar-schema-tigress")

        // 虎码一码字：tigress.dict.yaml 的 "的\t...\tu\tun"，1 码不触发 auto_select。
        tapKey(app, "key.u")
        let candidate = element(app, "candidate.0")
        XCTAssertTrue(candidate.waitForExistence(timeout: 15),
                      "虎码输入 u 后没有候选：\n\(app.debugDescription)")
        XCTAssertTrue(candidate.label.contains("的"),
                      "虎码输入 u 的首选应为“的”，实际：\(candidate.label)")
        attachScreenshot(app, name: "16-tigress-u-candidate")

        // 有候选时候选栏会盖住工具栏（KeyboardPanel.updateTopVisibility），
        // 先空格上屏“的”，工具栏重新出现后再点方案键循环回小鹤双拼。
        tapKey(app, "key.space")
        let committed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", "的"),
            object: app.textFields["preview.textField"])
        XCTAssertEqual(XCTWaiter().wait(for: [committed], timeout: 10), .completed,
                       "虎码空格应上屏“的”，实际：\(textFieldValue(app))")
        tapKey(app, "toolbar.schema")
        let toFlypy = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "鹤"),
            object: element(app, "toolbar.schema"))
        XCTAssertEqual(XCTWaiter().wait(for: [toFlypy], timeout: 10), .completed,
                       "再点方案键应循环回小鹤双拼，实际：\(element(app, "toolbar.schema").label)")
    }

    /// 主页诊断区：应显示随 App 打包的键盘扩展 Bundle ID。
    @MainActor
    func testDiagnosticsShowsKeyboardExtension() throws {
        let app = launchApp()
        waitForEngineReady(app)

        let extensionRow = app.staticTexts["diagnostics.keyboardExtension"]
        // 诊断区在列表底部；复制按钮是最后一行，滚到它可见为止
        //（List 懒加载，屏幕外的行不在无障碍树里）。
        let copyButton = element(app, "diagnostics.copy")
        for _ in 0..<8 where !(copyButton.exists && copyButton.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(extensionRow.waitForExistence(timeout: 15),
                      "主页诊断区没有键盘扩展行：\n\(app.debugDescription)")
        XCTAssertTrue(extensionRow.label.contains("com.my15sir.mytrime.keyboard"),
                      "诊断区应显示扩展 Bundle ID com.my15sir.mytrime.keyboard，实际：\(extensionRow.label)")
        XCTAssertTrue(app.staticTexts["diagnostics.bundleId"].exists,
                      "诊断区缺少 Bundle ID 校验行")
        let prebuiltRow = app.staticTexts["diagnostics.prebuilt"]
        XCTAssertTrue(prebuiltRow.waitForExistence(timeout: 10),
                      "诊断区缺少预编译词库行：\n\(app.debugDescription)")
        XCTAssertTrue(prebuiltRow.label.contains("预编译词库"),
                      "预编译词库行应包含“预编译词库”，实际：\(prebuiltRow.label)")
        XCTAssertTrue(prebuiltRow.label.contains("个文件"),
                      "预编译词库行应显示文件数，实际：\(prebuiltRow.label)")
        XCTAssertTrue(element(app, "diagnostics.copy").exists, "诊断区缺少复制按钮")
        attachScreenshot(app, name: "17-diagnostics")
    }

    /// 浅色模式下符号面板底栏按钮必须与底栏背景有可辨识差异（纯白底白字会看不出边界）。
    @MainActor
    func testLightModePanelButtonsHaveContrast() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "toolbar.symbols")
        let back = element(app, "symbols.back")
        XCTAssertTrue(back.waitForExistence(timeout: 10), "符号面板没有“返回键盘”按钮")
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "19-symbols-light-button-contrast"
        attachment.lifetime = .keepAlways
        add(attachment)

        let screen = app.windows.firstMatch.frame
        XCTAssertGreaterThan(screen.width, 0)
        XCTAssertGreaterThan(screen.height, 0)
        let frame = back.frame
        let buttonLuminance = try XCTUnwrap(
            luminance(of: screenshot,
                      x: (frame.midX - screen.minX) / screen.width,
                      y: (frame.midY - screen.minY) / screen.height),
            "取不到 symbols.back 中心像素"
        )
        // 中心像素可能落在“返回键盘”字形上；再取按钮内上沿背景（避开字形）
        // 验证按钮底色本身与底栏的边界，避免白底按钮被文字像素掩盖。
        let buttonBackgroundLuminance = try XCTUnwrap(
            luminance(of: screenshot,
                      x: (frame.midX - screen.minX) / screen.width,
                      y: (frame.minY + 4 - screen.minY) / screen.height),
            "取不到 symbols.back 背景像素"
        )
        // 按钮底边下方 2pt 位于 38pt 底栏内、按钮外的底栏背景。
        let barLuminance = try XCTUnwrap(
            luminance(of: screenshot,
                      x: (frame.midX - screen.minX) / screen.width,
                      y: (frame.maxY + 2 - screen.minY) / screen.height),
            "取不到底栏背景像素"
        )
        let difference = abs(buttonLuminance - barLuminance)
        XCTAssertGreaterThan(difference, 0.05,
                             "浅色模式下 symbols.back 与底栏背景亮度差应 > 0.05，实际按钮 \(buttonLuminance)，底栏 \(barLuminance)，差 \(difference)")
        let backgroundDifference = abs(buttonBackgroundLuminance - barLuminance)
        XCTAssertGreaterThan(backgroundDifference, 0.05,
                             "浅色模式下 symbols.back 按钮底色与底栏背景亮度差应 > 0.05，实际按钮底色 \(buttonBackgroundLuminance)，底栏 \(barLuminance)，差 \(backgroundDifference)")
    }

    /// 剪贴板与常用语是工具栏上两个独立按钮：剪贴板里左滑收藏 → 返回 → 常用语按钮打开 → 点击上屏并回到键盘。
    @MainActor
    func testClipboardAndPhrasesPanel() throws {
        let seedText = "MyTrime剪贴板测试"
        let app = launchApp(extraArguments: ["-MyTrimeUITestClipboardSeed", seedText])
        waitForEngineReady(app)
        openKeyboardPreview(app)

        tapKey(app, "toolbar.clipboard")
        let clipItem = element(app, "clip.item.0")
        XCTAssertTrue(clipItem.waitForExistence(timeout: 10),
                      "剪贴板面板未显示 clip.item.0：\n\(app.debugDescription)")
        XCTAssertTrue(clipItem.label.contains(seedText),
                      "剪贴板首条应包含“\(seedText)”，实际：\(clipItem.label)")
        attachScreenshot(app, name: "22-clipboard-panel")

        clipItem.swipeLeft()
        let favoriteButton = app.buttons["收藏"]
        XCTAssertTrue(favoriteButton.waitForExistence(timeout: 10),
                      "左滑 clip.item.0 后找不到“收藏”按钮：\n\(app.debugDescription)")
        favoriteButton.tap()

        XCTAssertFalse(element(app, "clip.tab.phrases").exists, "剪贴板面板内不应再有常用语标签")
        tapKey(app, "clip.back")
        tapKey(app, "toolbar.phrases")
        XCTAssertTrue(element(app, "phrase.title").waitForExistence(timeout: 10), "常用语按钮应打开常用语面板")
        let phraseItem = element(app, "clip.item.0")
        XCTAssertTrue(phraseItem.waitForExistence(timeout: 10),
                      "打开常用语面板后未显示 clip.item.0：\n\(app.debugDescription)")
        XCTAssertTrue(phraseItem.label.contains(seedText),
                      "常用语首条应包含“\(seedText)”，实际：\(phraseItem.label)")
        attachScreenshot(app, name: "23-phrases-panel")

        phraseItem.tap()
        let value = textFieldValue(app)
        XCTAssertTrue(value.contains(seedText),
                      "点击常用语后文本框应包含“\(seedText)”，实际：\(value)")
        XCTAssertTrue(element(app, "key.q").waitForExistence(timeout: 10),
                      "点击常用语后应关闭面板回到字母键盘")
    }

    /// 剪贴板快捷条：工具栏中间展示刚复制条目，点击直接上屏。
    @MainActor
    func testClipboardSuggestionChip() throws {
        let seedText = "MyTrime快捷条"
        let app = launchApp(extraArguments: ["-MyTrimeUITestClipboardSeed", seedText])
        waitForEngineReady(app)
        openKeyboardPreview(app)

        let chip = element(app, "toolbar.clipSuggestion")
        XCTAssertTrue(chip.waitForExistence(timeout: 10),
                      "工具栏未显示剪贴板快捷条：\n\(app.debugDescription)")
        XCTAssertTrue(chip.label.contains(seedText),
                      "剪贴板快捷条 label 应包含“\(seedText)”，实际：\(chip.label)")
        attachScreenshot(app, name: "24-clip-suggestion")

        chip.tap()
        let value = textFieldValue(app)
        XCTAssertTrue(value.contains(seedText),
                      "点击剪贴板快捷条后文本框应包含“\(seedText)”，实际：\(value)")
    }

    /// 工具栏“粘贴”键：系统剪贴板文字直接上屏，且按钮互不重叠。
    @MainActor
    func testToolbarPaste() throws {
        let seedText = "MyTrime粘贴键"
        let app = launchApp(extraArguments: ["-MyTrimeUITestPasteboardSeed", seedText])
        waitForEngineReady(app)
        openKeyboardPreview(app)

        let paste = element(app, "toolbar.paste")
        XCTAssertTrue(paste.waitForExistence(timeout: 10), "工具栏缺少粘贴键")
        XCTAssertFalse(paste.frame.intersects(element(app, "toolbar.clipboard").frame))
        XCTAssertFalse(element(app, "toolbar.symbols").frame.intersects(element(app, "toolbar.emoji").frame))
        attachScreenshot(app, name: "29-toolbar-paste")

        paste.tap()
        XCTAssertEqual(textFieldValue(app), seedText)
    }

    /// 键盘内设置：长按 `中/En` 进入，修改立即生效、重启后保留，并能恢复默认。
    @MainActor
    func testKeyboardSettings() throws {
        let app = launchApp()
        waitForEngineReady(app)
        openKeyboardPreview(app)
        openSettings(app)
        attachScreenshot(app, name: "30-settings-home")

        // 隐藏表情键，并把“剪”改成“贴”。
        tapKey(app, "settings.toolbar")
        attachScreenshot(app, name: "31-settings-toolbar")
        tapKey(app, "settings.toolbar.emoji")
        tapKey(app, "settings.visible")
        tapKey(app, "settings.back")
        tapKey(app, "settings.toolbar.clipboard")
        tapKey(app, "settings.rename")
        tapKey(app, "settings.choice.贴")
        tapKey(app, "settings.back")
        tapKey(app, "settings.back")

        // 数字页 + 键：点按改成 #，长按改成《》。
        tapKey(app, "settings.numberKeys")
        tapKey(app, "settings.number.key.symbol.plus")
        tapKey(app, "settings.tap")
        attachScreenshot(app, name: "32-settings-picker")
        tapKey(app, "settings.choice.#")
        tapKey(app, "settings.longPress")
        tapKey(app, "settings.choice.《》")
        tapKey(app, "settings.back")
        tapKey(app, "settings.back")

        // 字母键 q：长按改成半角 @，中文状态下也要原样上屏。
        tapKey(app, "settings.letters")
        tapKey(app, "settings.letter.key.q")
        tapKey(app, "settings.choice.@")
        // `，` `。` 在列表末尾，要滚动到底。
        let period = element(app, "settings.letter.key.period")
        for _ in 0..<8 where !(period.exists && period.isHittable) {
            element(app, "settings.list").swipeUp()
        }
        attachScreenshot(app, name: "35-settings-punctuation")
        period.tap()
        tapKey(app, "settings.choice.#")
        tapKey(app, "settings.back")
        tapKey(app, "settings.back")

        XCTAssertTrue(element(app, "toolbar.clipboard").waitForExistence(timeout: 10), "应回到键盘")
        XCTAssertFalse(element(app, "toolbar.emoji").exists, "表情键应已隐藏")
        attachScreenshot(app, name: "33-settings-applied")
        element(app, "key.q").press(forDuration: 0.6)
        element(app, "key.period").press(forDuration: 0.6)
        tapKey(app, "key.layout.number")
        tapKey(app, "key.symbol.plus")
        element(app, "key.symbol.plus").press(forDuration: 0.6)
        tapKey(app, "key.1")
        XCTAssertEqual(textFieldValue(app), "@##《1》")

        // 重启后仍然生效。
        app.terminate()
        let relaunched = launchApp(extraArguments: ["-MyTrimeUITestKeepSettings"])
        waitForEngineReady(relaunched)
        openKeyboardPreview(relaunched)
        XCTAssertTrue(element(relaunched, "toolbar.clipboard").waitForExistence(timeout: 10))
        XCTAssertFalse(element(relaunched, "toolbar.emoji").exists, "重启后表情键应仍隐藏")
        attachScreenshot(relaunched, name: "34-settings-relaunched")

        // 恢复默认要点两次。
        openSettings(relaunched)
        tapKey(relaunched, "settings.reset")
        tapKey(relaunched, "settings.reset")
        tapKey(relaunched, "settings.back")
        XCTAssertTrue(element(relaunched, "toolbar.emoji").waitForExistence(timeout: 10), "恢复默认后应显示表情键")
        element(relaunched, "key.q").press(forDuration: 0.6)
        XCTAssertEqual(textFieldValue(relaunched), "1")
    }

    // MARK: - 辅助

    @MainActor
    private func openSettings(_ app: XCUIApplication) {
        let mode = element(app, "toolbar.mode")
        XCTAssertTrue(mode.waitForExistence(timeout: 15), "工具栏缺少 中/En")
        mode.press(forDuration: 1)
        XCTAssertTrue(element(app, "settings.title").waitForExistence(timeout: 10),
                      "长按 中/En 应打开设置：\n\(app.debugDescription)")
    }

    @MainActor
    private func launchApp(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        // 每个用例从干净状态开始（方案选择、符号历史跨用例持久化）。
        app.launchArguments += ["-MyTrimeUITestResetState"]
        app.launchArguments += extraArguments
        app.launch()
        return app
    }

    /// 等引擎就绪：`engine.status` 的 label 含“已就绪”。
    @MainActor
    private func waitForEngineReady(_ app: XCUIApplication) {
        let status = app.staticTexts["engine.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 60), "主页找不到引擎状态行")
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "已就绪"),
            object: status
        )
        let result = XCTWaiter().wait(for: [ready], timeout: Self.engineTimeout)
        XCTAssertEqual(result, .completed,
                       "引擎未在 \(Int(Self.engineTimeout))s 内就绪，当前状态：\(status.label)")
    }

    @MainActor
    private func openKeyboardPreview(_ app: XCUIApplication) {
        let entry = element(app, "nav.keyboardPreview")
        XCTAssertTrue(entry.waitForExistence(timeout: 30), "主页找不到“键盘预览”入口")
        entry.tap()
        let field = app.textFields["preview.textField"]
        XCTAssertTrue(field.waitForExistence(timeout: 30), "预览页没有文本框")
    }

    /// 按标识符取元素。
    ///
    /// 用 `firstMatch`：SwiftUI / UIKit 都可能让容器和子视图同时带上同一个标识符，
    /// 直接下标取元素遇到多个匹配时 `tap()` 会报“Multiple matching elements”。
    @MainActor
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func tapKey(_ app: XCUIApplication, _ identifier: String) {
        let key = element(app, identifier)
        XCTAssertTrue(key.waitForExistence(timeout: 15),
                      "找不到按键 \(identifier)：\n\(app.debugDescription)")
        key.tap()
    }

    @MainActor
    private func textFieldValue(_ app: XCUIApplication) -> String {
        let field = app.textFields["preview.textField"]
        if let value = field.value as? String {
            return value
        }
        return ""
    }

    /// 截图上相对坐标 (x, y)（左上为原点，0…1）处像素的亮度（0 黑 … 1 白）。
    @MainActor
    private func luminance(of screenshot: XCUIScreenshot, x: CGFloat, y: CGFloat) -> CGFloat? {
        guard let image = screenshot.image.cgImage else { return nil }
        let px = min(image.width - 1, max(0, Int(CGFloat(image.width) * x)))
        let py = min(image.height - 1, max(0, Int(CGFloat(image.height) * y)))
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = pixel.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1,
                                          bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            // CoreGraphics 原点在左下：平移整张图，让目标像素落在 (0, 0)。
            context.draw(image, in: CGRect(x: -px, y: py - image.height + 1,
                                           width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        let r = CGFloat(pixel[0]), g = CGFloat(pixel[1]), b = CGFloat(pixel[2])
        return (0.299 * r + 0.587 * g + 0.114 * b) / 255
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
