// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// 需要一份可用的 Rime 共享数据目录（本仓库的 app/src/main/assets/shared）。
// 通过环境变量传入：
//   RIME_SHARED_DIR=/abs/path/to/app/src/main/assets/shared
// CI 上用 xcodebuild 的 TEST_RUNNER_ 前缀注入：
//   TEST_RUNNER_RIME_SHARED_DIR=$GITHUB_WORKSPACE/app/src/main/assets/shared
//
// 引擎与测试 user 目录由 `TestEnvironment.shared` 统一创建（进程内只有一次
// `setup()`，`RimeInputEngineTests` 共用同一份）。

import XCTest

@testable import RimeBridge

final class RimeEngineTests: XCTestCase {

    // MARK: 共享引导

    private func engine() throws -> RimeEngine {
        try TestEnvironment.shared.context().engine
    }

    /// 新建会话；调用方通过 teardown block 自动销毁。
    private func makeSession(schemaId: String? = nil) throws -> (RimeEngine, RimeSessionId) {
        let engine = try self.engine()
        let session = try XCTUnwrap(engine.createSession(), "create_session 失败")
        addTeardownBlock {
            engine.destroySession(session)
        }
        if let schemaId {
            XCTAssertTrue(engine.selectSchema(schemaId, session: session),
                          "select_schema(\(schemaId)) 失败")
        }
        return (engine, session)
    }

    private func candidates(_ engine: RimeEngine,
                            session: RimeSessionId,
                            maxCandidates: Int = 100) throws -> RimeContextSnapshot {
        try XCTUnwrap(engine.context(session: session, maxCandidates: maxCandidates),
                      "get_context 失败")
    }

    // MARK: 模块

    func testPluginModulesRegistered() throws {
        let engine = try self.engine()
        for name in ["lua", "octagram", "predict"] {
            XCTAssertTrue(engine.hasModule(name), "模块 \(name) 未注册（静态链接被裁剪？）")
        }
        // 核心模块也应在默认模块列表里
        XCTAssertTrue(engine.hasModule("default"), "模块 default 未注册")
    }

    // MARK: 拼音

    /// P6：iOS 精简数据集不含全拼方案，默认方案是小鹤双拼。
    func testDefaultSchemaIsDoublePinyinFlypy() throws {
        let engine = try self.engine()
        let schemas = engine.schemaList().map(\.schemaId)
        XCTAssertEqual(schemas.prefix(2), ["double_pinyin_flypy", "tigress"],
                       "schema_list 应只有小鹤双拼与虎码：\(schemas)")
        XCTAssertFalse(schemas.contains("PY_c"), "iOS 数据集不应包含全拼方案：\(schemas)")
    }

    func testDoublePinyinFlypy() throws {
        let (engine, session) = try makeSession(schemaId: "double_pinyin_flypy")
        // 小鹤双拼：ni + hc（hc = hao，见 double_pinyin_flypy.schema.yaml 的
        // xform/(.)ao$/$1C/ 与末尾 xlit 小写化）
        XCTAssertTrue(engine.inputString("nihc", session: session))

        let snapshot = try candidates(engine, session: session)
        let texts = snapshot.candidates.prefix(10).map(\.text)
        XCTAssertTrue(texts.contains("你好"),
                      "候选不含“你好”：\(texts)（preedit=\(snapshot.preedit)）")
    }

    // MARK: 虎码

    func testTigress() throws {
        let (engine, session) = try makeSession(schemaId: "tigress")
        XCTAssertEqual(engine.currentSchemaId(session: session), "tigress")

        // 编码来源：app/src/main/assets/shared/tigress.dict.yaml:22
        //   "的\t10359470\tu\tun"  （columns: text / weight / code / stem）
        // 选 1 码而不是 4 码：tigress.schema.yaml 的 speller 配了
        // auto_select: true + max_code_length: 4，打满 4 码会直接上屏，
        // 菜单就取不到候选了（speller.cc:148 AutoSelectAtMaxCodeLength）。
        XCTAssertTrue(engine.inputString("u", session: session))

        let snapshot = try candidates(engine, session: session)
        let texts = snapshot.candidates.map(\.text)
        XCTAssertFalse(texts.isEmpty,
                       "tigress 输入 u 无候选（preedit=\(snapshot.preedit)）")
        XCTAssertTrue(texts.contains("的"),
                      "tigress 输入 u 的候选里没有“的”：\(texts.prefix(5))")
    }

    // MARK: 反查

    /// 虎码反查（P6）：` 前缀 + 小鹤双拼编码（nihc = ni hao）应走
    /// reverse_lookup_translator，查 mytrime_pinyin 出候选，preedit 带 tips。
    func testTigressReverseLookupWithDoublePinyin() throws {
        let (engine, session) = try makeSession(schemaId: "tigress")
        XCTAssertTrue(engine.inputString("`nihc", session: session))

        let snapshot = try candidates(engine, session: session)
        XCTAssertFalse(snapshot.candidates.isEmpty,
                       "虎码反查 `nihc 无候选（preedit=\(snapshot.preedit)）")
        XCTAssertTrue(snapshot.preedit.contains("〔双拼〕"),
                      "反查 preedit 应带“〔双拼〕”提示，实际：\(snapshot.preedit)")
    }

    // MARK: lua 过滤器

    func testLuaDateFilter() throws {
        let (engine, session) = try makeSession(schemaId: "double_pinyin_flypy")

        // 日期：rime.lua 的 current_date_time_filter 在候选“日期”之后插入
        // os.date("%Y-%m-%d")。小鹤双拼 riqi = ri + qi（i 不转换）。
        XCTAssertTrue(engine.inputString("riqi", session: session))
        let dateSnapshot = try candidates(engine, session: session)
        let dateTexts = dateSnapshot.candidates.map(\.text)
        XCTAssertTrue(dateTexts.contains { $0.range(of: #"^\d{4}-\d{2}-\d{2}$"#,
                                                   options: .regularExpression) != nil },
                      "riqi 候选里没有日期（lua 过滤器未生效？）：\(dateTexts.prefix(10))")

        engine.clearComposition(session: session)
        XCTAssertEqual(try candidates(engine, session: session).preedit, "")

        // 时间：候选“时间”之后插入 os.date("%H:%M:%S")
        // 小鹤双拼 shijian = shi(ui) + jian(jm) = uijm。
        XCTAssertTrue(engine.inputString("uijm", session: session))
        let timeSnapshot = try candidates(engine, session: session)
        let timeTexts = timeSnapshot.candidates.map(\.text)
        XCTAssertTrue(timeTexts.contains { $0.range(of: #"^\d{2}:\d{2}:\d{2}$"#,
                                                   options: .regularExpression) != nil },
                      "shijian 候选里没有时间（lua 过滤器未生效？）：\(timeTexts.prefix(10))")
    }

    // MARK: 候选上限

    func testCandidateCap() throws {
        let (engine, session) = try makeSession(schemaId: "double_pinyin_flypy")
        XCTAssertTrue(engine.inputString("ni", session: session))

        let capped = try candidates(engine, session: session, maxCandidates: 100)
        XCTAssertGreaterThan(capped.candidates.count, 0)
        XCTAssertLessThanOrEqual(capped.candidates.count, 100,
                                 "候选数超过 maxCandidates：\(capped.candidates.count)")
        // default.yaml 的 menu/page_size 是 30，mytrime_pinyin 对 "ni" 有大量
        // 前缀候选；能超过一页说明走的是 candidate_list_* 迭代器，而不是 menu 兜底。
        XCTAssertGreaterThan(capped.candidates.count, 30,
                             "候选只拿到一页，candidate_list_* 迭代器可能未生效")

        let tiny = try candidates(engine, session: session, maxCandidates: 3)
        XCTAssertLessThanOrEqual(tiny.candidates.count, 3)
    }
    // MARK: - P4 选项与符号

    func testSchemaSwitchesExposeAsciiAndFullShape() throws {
        let engine = try self.engine()
        let switches = engine.schemaSwitches(schemaId: "double_pinyin_flypy")
        let byName = Dictionary(uniqueKeysWithValues: switches.map { ($0.name, $0) })
        let ascii = try XCTUnwrap(byName["ascii_mode"], "小鹤双拼缺少 ascii_mode 开关：\(switches)")
        let fullShape = try XCTUnwrap(byName["full_shape"], "小鹤双拼缺少 full_shape 开关：\(switches)")
        XCTAssertEqual(ascii.states.count, 2)
        XCTAssertEqual(fullShape.states.count, 2)
    }

    func testAsciiModeCommitsLetterDirectly() throws {
        let (engine, session) = try makeSession(schemaId: "double_pinyin_flypy")
        XCTAssertFalse(engine.option("ascii_mode", session: session))
        engine.setOption("ascii_mode", value: true, session: session)
        XCTAssertTrue(engine.option("ascii_mode", session: session))

        // librime 约定：ascii_mode 下 ascii_composer 拒绝字母键（返回未处理），
        // 由前端自行上屏；不会产生 commit，也不进入组字。
        XCTAssertFalse(engine.processKey(keycode: 0x61, mask: 0, session: session),
                       "ascii_mode 下 rime 应拒绝字母键，交给前端上屏")
        XCTAssertNil(engine.commitText(session: session))
        let context = try candidates(engine, session: session, maxCandidates: 5)
        XCTAssertEqual(context.preedit, "", "ascii_mode 下不应进入组字")
        engine.setOption("ascii_mode", value: false, session: session)
    }

    func testHalfWidthCommaCommitsChineseComma() throws {
        let (engine, session) = try makeSession(schemaId: "double_pinyin_flypy")
        XCTAssertTrue(engine.inputString(",", session: session))
        XCTAssertEqual(engine.commitText(session: session), "，",
                       "默认半角逗号应由 punctuator 上屏中文逗号")
    }

    func testSlashCommandProducesCandidates() throws {
        let (engine, session) = try makeSession(schemaId: "double_pinyin_flypy")
        XCTAssertTrue(engine.inputString("/fh", session: session))
        let snapshot = try candidates(engine, session: session, maxCandidates: 20)
        let texts = snapshot.candidates.prefix(20).map(\.text)
        XCTAssertFalse(texts.isEmpty,
                       "输入 /fh 后没有候选（preedit=\(snapshot.preedit)）")
        XCTAssertTrue(texts.contains("©"),
                      "/fh 符号候选应含 ©：\(texts)")
    }

    // MARK: - P9c 候选默认不含表情

    func testEmojiCandidatesOffByDefault() throws {
        for schemaId in ["double_pinyin_flypy", "tigress"] {
            let (engine, session) = try makeSession(schemaId: schemaId)
            XCTAssertFalse(engine.option("emoji", session: session),
                           "\(schemaId) 新会话的 emoji 开关应默认关闭")
        }

        let (engine, session) = try makeSession(schemaId: "double_pinyin_flypy")
        XCTAssertTrue(engine.inputString("hc", session: session))
        let defaultSnapshot = try candidates(engine, session: session, maxCandidates: 20)
        let defaultTexts = defaultSnapshot.candidates.prefix(20).map(\.text)
        XCTAssertEqual(defaultTexts.first, "好",
                       "小鹤双拼输入 hc 首选应为「好」，实际：\(defaultTexts)")
        let forbiddenEmoji = ["👌", "👍", "🆗", "🙆"]
        for text in defaultTexts {
            for emoji in forbiddenEmoji {
                XCTAssertFalse(text.contains(emoji),
                               "默认候选不应包含表情 \(emoji)：\(defaultTexts)")
            }
            XCTAssertFalse(text.unicodeScalars.contains { $0.properties.isEmojiPresentation },
                           "默认候选不应包含 emoji 展示字符：\(text)（全部：\(defaultTexts)）")
        }

        engine.clearComposition(session: session)
        engine.setOption("emoji", value: true, session: session)
        XCTAssertTrue(engine.option("emoji", session: session))
        XCTAssertTrue(engine.inputString("hc", session: session))
        let emojiSnapshot = try candidates(engine, session: session, maxCandidates: 50)
        let emojiTexts = emojiSnapshot.candidates.map(\.text)
        XCTAssertTrue(emojiTexts.contains("👌"),
                      "开启 emoji 开关后输入 hc 候选应包含 👌（滤镜仍可用）：\(emojiTexts.prefix(20))")
    }

}
