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
// 引擎与部署目录由 `TestEnvironment.shared` 统一创建（进程内只有一次
// `setup()`，`RimeDeployerTests` 共用同一份）。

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

    func testPinyin() throws {
        let (engine, session) = try makeSession(schemaId: "PY_c")
        XCTAssertTrue(engine.inputString("nihao", session: session))

        let snapshot = try candidates(engine, session: session)
        let top5 = snapshot.candidates.prefix(5).map(\.text)
        XCTAssertTrue(top5.contains("你好"),
                      "前 5 个候选不含“你好”：\(top5)（preedit=\(snapshot.preedit)）")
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

    // MARK: lua 过滤器

    func testLuaDateFilter() throws {
        let (engine, session) = try makeSession(schemaId: "PY_c")

        // 日期：rime.lua 的 current_date_time_filter 在候选“日期”之后插入
        // os.date("%Y-%m-%d")
        XCTAssertTrue(engine.inputString("riqi", session: session))
        let dateSnapshot = try candidates(engine, session: session)
        let dateTexts = dateSnapshot.candidates.map(\.text)
        XCTAssertTrue(dateTexts.contains { $0.range(of: #"^\d{4}-\d{2}-\d{2}$"#,
                                                   options: .regularExpression) != nil },
                      "riqi 候选里没有日期（lua 过滤器未生效？）：\(dateTexts.prefix(10))")

        engine.clearComposition(session: session)
        XCTAssertEqual(try candidates(engine, session: session).preedit, "")

        // 时间：候选“时间”之后插入 os.date("%H:%M:%S")
        XCTAssertTrue(engine.inputString("shijian", session: session))
        let timeSnapshot = try candidates(engine, session: session)
        let timeTexts = timeSnapshot.candidates.map(\.text)
        XCTAssertTrue(timeTexts.contains { $0.range(of: #"^\d{2}:\d{2}:\d{2}$"#,
                                                   options: .regularExpression) != nil },
                      "shijian 候选里没有时间（lua 过滤器未生效？）：\(timeTexts.prefix(10))")
    }

    // MARK: 候选上限

    func testCandidateCap() throws {
        let (engine, session) = try makeSession(schemaId: "PY_c")
        XCTAssertTrue(engine.inputString("ni", session: session))

        let capped = try candidates(engine, session: session, maxCandidates: 100)
        XCTAssertGreaterThan(capped.candidates.count, 0)
        XCTAssertLessThanOrEqual(capped.candidates.count, 100,
                                 "候选数超过 maxCandidates：\(capped.candidates.count)")
        // default.yaml 的 menu/page_size 是 30，PY_c 对 "ni" 有 6416 条前缀
        // 候选；能超过一页说明走的是 candidate_list_* 迭代器，而不是 menu 兜底。
        XCTAssertGreaterThan(capped.candidates.count, 30,
                             "候选只拿到一页，candidate_list_* 迭代器可能未生效")

        let tiny = try candidates(engine, session: session, maxCandidates: 3)
        XCTAssertLessThanOrEqual(tiny.candidates.count, 3)
    }
    // MARK: - P4 选项与符号

    func testSchemaSwitchesExposeAsciiAndFullShape() throws {
        let engine = try self.engine()
        let switches = engine.schemaSwitches(schemaId: "PY_c")
        let byName = Dictionary(uniqueKeysWithValues: switches.map { ($0.name, $0) })
        let ascii = try XCTUnwrap(byName["ascii_mode"], "PY_c 缺少 ascii_mode 开关：\(switches)")
        let fullShape = try XCTUnwrap(byName["full_shape"], "PY_c 缺少 full_shape 开关：\(switches)")
        XCTAssertEqual(ascii.states.count, 2)
        XCTAssertEqual(fullShape.states.count, 2)
    }

    func testAsciiModeCommitsLetterDirectly() throws {
        let (engine, session) = try makeSession(schemaId: "PY_c")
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
        let (engine, session) = try makeSession(schemaId: "PY_c")
        XCTAssertTrue(engine.inputString(",", session: session))
        XCTAssertEqual(engine.commitText(session: session), "，",
                       "PY_c 默认半角逗号应由 punctuator 上屏中文逗号")
    }

    func testSlashCommandProducesCandidates() throws {
        let (engine, session) = try makeSession(schemaId: "PY_c")
        XCTAssertTrue(engine.inputString("/fh", session: session))
        let snapshot = try candidates(engine, session: session, maxCandidates: 20)
        let texts = snapshot.candidates.prefix(20).map(\.text)
        XCTAssertFalse(texts.isEmpty,
                       "输入 /fh 后没有候选（preedit=\(snapshot.preedit)）")
        XCTAssertTrue(texts.contains("©"),
                      "/fh 符号候选应含 ©：\(texts)")
    }

}
