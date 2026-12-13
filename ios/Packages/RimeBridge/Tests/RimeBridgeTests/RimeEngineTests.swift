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
// 首次运行会在临时 user_data_dir 里全量部署（编译 *.bin），耗时较长。

import XCTest

@testable import RimeBridge

private enum BootstrapError: Error, CustomStringConvertible {
    case deployFailed(sharedDir: String, userDir: String)

    var description: String {
        switch self {
        case let .deployFailed(sharedDir, userDir):
            return "librime 部署失败：shared=\(sharedDir) user=\(userDir)"
        }
    }
}

final class RimeEngineTests: XCTestCase {

    // MARK: 共享引导

    private static var sharedEngine: RimeEngine?
    private static var bootstrapFailure: Error?

    override class func setUp() {
        super.setUp()
        do {
            sharedEngine = try bootstrap()
        } catch {
            bootstrapFailure = error
        }
    }

    /// 全部测试共用的 setup + deploy，只跑一次。
    private static func bootstrap() throws -> RimeEngine {
        guard let sharedDir = ProcessInfo.processInfo.environment["RIME_SHARED_DIR"],
              !sharedDir.isEmpty
        else {
            throw XCTSkip("未设置 RIME_SHARED_DIR，跳过 RimeBridge 集成测试")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: sharedDir, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            throw XCTSkip("RIME_SHARED_DIR 不是目录：\(sharedDir)")
        }

        let engine = try XCTUnwrap(RimeEngine(), "rime_get_api() 返回空")
        let userDir = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("mytrime-rime-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: userDir,
                                                withIntermediateDirectories: true)

        engine.setup(sharedDataDir: sharedDir, userDataDir: userDir)
        // class setUp 中的 XCTAssert 不一定归属到具体用例，部署失败必须抛出，
        // 让每个用例都以同一原因明确失败。
        guard engine.deploy(fullCheck: true) else {
            throw BootstrapError.deployFailed(sharedDir: sharedDir, userDir: userDir)
        }
        return engine
    }

    private func engine() throws -> RimeEngine {
        if let failure = RimeEngineTests.bootstrapFailure {
            throw failure
        }
        guard let engine = RimeEngineTests.sharedEngine else {
            throw XCTSkip("引擎未初始化")
        }
        return engine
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
}
