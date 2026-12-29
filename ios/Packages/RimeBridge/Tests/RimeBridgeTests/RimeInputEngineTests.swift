// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// RimeInputEngine + InputController 的端到端测试：真实 librime、真实词库。
//
// 与 RimeEngineTests 共用 TestEnvironment（同一个进程、同一个 user_data_dir），
// 因此这些用例只在设置了 RIME_SHARED_DIR 的模拟器 / macOS 上跑。

import XCTest

import MyTrimeCore
@testable import RimeBridge

/// 内存版文本输出，记录键盘“上屏”了什么。
///
/// 不加 `@MainActor`：`TextOutput` 是非隔离协议（见 MyTrimeCore），UI 侧用
/// `TextOutputBuffer` + 主线程 flush 落盘，测试里直接记账即可。
private final class RecordingTextOutput: TextOutput {
    private(set) var text = ""
    private(set) var deleteCount = 0
    private(set) var cursorMoves: [Int] = []

    func insertText(_ text: String) {
        self.text += text
    }

    func deleteBackward() {
        deleteCount += 1
        if !text.isEmpty { text.removeLast() }
    }

    func moveCursor(by offset: Int) {
        guard offset != 0 else { return }
        cursorMoves.append(offset)
    }

    var hasText: Bool { !text.isEmpty }
}

final class RimeInputEngineTests: XCTestCase {

    /// 一次用例需要的全部对象。
    private struct System {
        let context: TestEnvironment.Context
        let output: RecordingTextOutput
        let engine: RimeInputEngine
        let controller: InputController
    }

    /// 不用 `setUp()`：`TestEnvironment.context()` 会抛 `XCTSkip`（没有
    /// `RIME_SHARED_DIR` 时整组跳过），必须留在用例里才能正确跳过。
    private func makeSystem(schemaId: String = "double_pinyin_flypy") throws -> System {
        let context = try TestEnvironment.shared.context()
        guard let engine = RimeInputEngine(engine: context.engine, schemaId: schemaId) else {
            throw TestEnvironmentError.engineUnavailable
        }
        let output = RecordingTextOutput()
        let controller = InputController(engine: engine, output: output)
        return System(context: context, output: output, engine: engine, controller: controller)
    }

    private func type(_ text: String, into controller: InputController) {
        for character in text {
            controller.handle(.character(String(character)))
        }
    }

    // MARK: - 输入链路

    func testNihcThenSpaceCommitsNihao() throws {
        let system = try makeSystem()
        // 小鹤双拼：ni + hc（hc = hao）
        type("nihc", into: system.controller)

        let snapshot = system.controller.state.snapshot
        XCTAssertTrue(snapshot.isComposing, "nihc 应该进入组字状态")
        // 双拼方案的 preedit_format 会把双拼码转成全拼（ni hao），
        // 去掉分隔符后应等于全拼。
        let raw = snapshot.preedit.filter { !" '".contains($0) }
        XCTAssertEqual(raw, "nihao", "组字串去掉分隔符后应等于全拼，实际：\(snapshot.preedit)")
        XCTAssertFalse(snapshot.candidates.isEmpty, "应该有候选")
        XCTAssertEqual(system.output.text, "", "组字过程中不应上屏")

        system.controller.handle(.space)

        XCTAssertTrue(system.output.text.contains("你好"),
                      "空格应选首选词，实际上屏：\(system.output.text)")
        XCTAssertFalse(system.controller.state.snapshot.isComposing)
    }

    func testTappingFirstCandidateCommitsNihao() throws {
        let system = try makeSystem()
        type("nihc", into: system.controller)
        XCTAssertFalse(system.controller.state.snapshot.candidates.isEmpty)

        system.controller.selectCandidate(at: 0)

        XCTAssertTrue(system.output.text.contains("你好"),
                      "点第 0 个候选应上屏“你好”，实际：\(system.output.text)")
        XCTAssertFalse(system.controller.state.snapshot.isComposing)
        XCTAssertTrue(system.controller.state.snapshot.candidates.isEmpty)
    }

    /// 回车由 rime 处理（express_editor → commit_composition）：上屏原始按键，
    /// 不换行。
    func testReturnCommitsRawInputForPinyin() throws {
        let system = try makeSystem()
        type("nihc", into: system.controller)
        XCTAssertTrue(system.controller.state.snapshot.isComposing)

        system.controller.handle(.return)

        XCTAssertEqual(system.output.text, "nihc", "实际上屏：\(system.output.text)")
        XCTAssertFalse(system.controller.state.snapshot.isComposing)
    }

    /// 双拼的 preedit 显示的是转换后的全拼，回车必须上屏用户实际按下的键。
    func testReturnCommitsTypedKeysForDoublePinyin() throws {
        let system = try makeSystem(schemaId: "double_pinyin_flypy")
        type("uijm", into: system.controller)
        XCTAssertTrue(system.controller.state.snapshot.isComposing)

        system.controller.handle(.return)

        XCTAssertEqual(system.output.text, "uijm", "实际上屏：\(system.output.text)")
        XCTAssertFalse(system.controller.state.snapshot.isComposing)
    }

    /// 端到端：工具栏切到 En 后，字母经 InputController 直接上屏（rime 拒绝键，
    /// 前端负责插入）。
    func testToggleModeThenLettersCommitDirectly() throws {
        let system = try makeSystem()
        system.controller.toggleMode()
        XCTAssertTrue(system.controller.state.asciiMode)

        type("ab", into: system.controller)

        XCTAssertEqual(system.output.text, "ab")
        XCTAssertFalse(system.controller.state.snapshot.isComposing)
        system.controller.toggleMode()
        XCTAssertFalse(system.controller.state.asciiMode)
    }

    func testBackspaceClearsCompositionWithoutTouchingHostText() throws {
        let system = try makeSystem()
        type("nihc", into: system.controller)
        XCTAssertTrue(system.controller.state.snapshot.isComposing)

        for _ in 0..<4 {
            system.controller.handle(.backspace)
        }

        XCTAssertFalse(system.controller.state.snapshot.isComposing, "退格应逐字删掉组字")
        XCTAssertEqual(system.controller.state.snapshot.preedit, "")
        XCTAssertEqual(system.output.text, "", "组字期间退格不能删宿主文本")
        XCTAssertEqual(system.output.deleteCount, 0)
    }

    func testSnapshotLimitIsRespected() throws {
        let system = try makeSystem()
        type("nihc", into: system.controller)
        XCTAssertLessThanOrEqual(system.engine.snapshot(limit: 3).candidates.count, 3)
        XCTAssertGreaterThan(system.engine.snapshot(limit: 100).candidates.count, 3)
    }

    func testSelectedSchemaIsDoublePinyinFlypy() throws {
        let system = try makeSystem()
        XCTAssertEqual(system.engine.currentSchemaId(), "double_pinyin_flypy")
    }

    /// 小鹤双拼中文模式下依次执行成对符号：每次上屏两个字符、光标 -1 且不残留组字。
    func testAndroidPairsWithRealEngine() throws {
        let system = try makeSystem(schemaId: "double_pinyin_flypy")
        XCTAssertFalse(system.controller.state.asciiMode)

        for pair in ["\"\"", "''", "[]", "()"] {
            let beforeCount = system.output.text.count
            let beforeMoves = system.output.cursorMoves.count

            system.controller.handle(.pair(pair))

            let insertedCount = system.output.text.count - beforeCount
            XCTAssertEqual(insertedCount, 2,
                           "pair \(pair) 应上屏 2 个字符，实际新增 \(insertedCount)（累计：\(system.output.text)）")
            XCTAssertEqual(Array(system.output.cursorMoves.dropFirst(beforeMoves)), [-1],
                           "pair \(pair) 应左移光标 1 格")
            XCTAssertFalse(system.controller.state.snapshot.isComposing,
                           "pair \(pair) 执行后不应残留组字")
        }
    }

    // MARK: - 扩展引导（预编译模式：本进程的 setup 已绑定 TestEnvironment 目录）

    private func makeTempPaths() throws -> RimePaths {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("mytrime-keyboard-bootstrap-\(UUID().uuidString)", isDirectory: true)
        let group = root.appendingPathComponent("group", isDirectory: true)
        let appSupport = root.appendingPathComponent("appSupport", isDirectory: true)
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return RimePaths(appGroupContainer: group, appSupportDirectory: appSupport)
    }

    private func makeSharedWithBuild(defaultYaml: Bool = true) throws -> URL {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("mytrime-keyboard-shared-\(UUID().uuidString)", isDirectory: true)
        let build = root.appendingPathComponent("build", isDirectory: true)
        try FileManager.default.createDirectory(at: build, withIntermediateDirectories: true)
        if defaultYaml {
            try Data("schema_list: []\n".utf8).write(to: build.appendingPathComponent("default.yaml"))
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func failure(of bootstrap: KeyboardRimeBootstrap) -> KeyboardBootstrapFailure? {
        switch bootstrap.start() {
        case .success:
            return nil
        case let .failure(reason):
            return reason
        }
    }

    func testBootstrapRejectsMissingSharedData() throws {
        let paths = try makeTempPaths()
        let missing = paths.appSupportDirectory.appendingPathComponent("RimeShared", isDirectory: true)
        let bootstrap = KeyboardRimeBootstrap(
            paths: paths,
            sharedDataDir: missing,
            selectedSchemaId: "double_pinyin_flypy"
        )
        let reason = failure(of: bootstrap)
        guard case .missingSharedData? = reason else {
            return XCTFail("应当报 missingSharedData，实际：\(String(describing: reason))")
        }
    }

    func testBootstrapRejectsMissingPrebuiltData() throws {
        let paths = try makeTempPaths()
        let shared = try makeSharedWithBuild(defaultYaml: false)
        let bootstrap = KeyboardRimeBootstrap(
            paths: paths,
            sharedDataDir: shared,
            selectedSchemaId: "double_pinyin_flypy"
        )
        let reason = failure(of: bootstrap)
        let expected = shared.appendingPathComponent("build/default.yaml").path
        guard case let .missingPrebuiltData(path)? = reason else {
            return XCTFail("应当报 missingPrebuiltData，实际：\(String(describing: reason))")
        }
        XCTAssertEqual(path, expected)
    }

    /// 预编译产物齐全时，引导会走到 `setup()`；本进程的 setup 已绑定
    /// TestEnvironment 的 user 目录，因此必须被
    /// ``KeyboardBootstrapFailure/userDataDirMismatch(actual:)`` 拦下，
    /// 绝不能悄悄用错目录建会话。
    func testBootstrapRefusesWhenSetupBoundToAnotherDirectory() throws {
        let system = try makeSystem()
        let paths = try makeTempPaths()
        let shared = try makeSharedWithBuild()
        let bootstrap = KeyboardRimeBootstrap(
            paths: paths,
            sharedDataDir: shared,
            selectedSchemaId: "double_pinyin_flypy"
        )
        let reason = failure(of: bootstrap)
        guard case let .userDataDirMismatch(actual)? = reason else {
            return XCTFail("应当报 userDataDirMismatch，实际：\(String(describing: reason))")
        }
        XCTAssertEqual(actual, system.context.paths.keyboardUserDataDir.path,
                       "setup 已经生效到 TestEnvironment 的 user 目录")
    }

    func testPathsDeriveUserDataDirFromAppGroupOrLocalSandbox() throws {
        let paths = try makeTempPaths()
        XCTAssertEqual(paths.keyboardUserDataDir, paths.appGroupRimeDir)
        XCTAssertEqual(paths.appGroupRimeDir?.lastPathComponent, AppGroup.rimeUserDirectoryName)

        let local = RimePaths(appGroupContainer: nil,
                              appSupportDirectory: paths.appSupportDirectory)
        XCTAssertNil(local.appGroupRimeDir)
        XCTAssertEqual(
            local.keyboardUserDataDir.path,
            paths.appSupportDirectory.appendingPathComponent(AppGroup.rimeUserDirectoryName).path
        )
    }

    func testResolvedSchemaIdFallsBackToDefault() throws {
        let paths = try makeTempPaths()
        let suiteName = "mytrime.keyboard.bootstrap.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { defaults.removePersistentDomain(forName: suiteName) }

        let bootstrap = KeyboardRimeBootstrap(
            paths: paths,
            sharedDataDir: paths.appSupportDirectory.appendingPathComponent("RimeShared", isDirectory: true),
            userDefaults: defaults
        )
        XCTAssertEqual(bootstrap.resolvedSchemaId(), AppGroup.defaultSchemaId)

        defaults.set("luna_pinyin", forKey: AppGroup.selectedSchemaIdKey)
        XCTAssertEqual(bootstrap.resolvedSchemaId(), "luna_pinyin")

        let explicit = KeyboardRimeBootstrap(
            paths: paths,
            sharedDataDir: paths.appSupportDirectory.appendingPathComponent("RimeShared", isDirectory: true),
            selectedSchemaId: "double_pinyin",
            userDefaults: defaults
        )
        XCTAssertEqual(explicit.resolvedSchemaId(), "double_pinyin")
    }

    func testExtensionSharedDataDirIsTwoLevelsUpFromAppex() {
        let appex = URL(fileURLWithPath: "/Applications/MyTrime.app/PlugIns/MyTrimeKeyboard.appex",
                        isDirectory: true)
        XCTAssertEqual(
            KeyboardRimeBootstrap.extensionSharedDataDir(extensionBundleURL: appex).path,
            "/Applications/MyTrime.app/RimeShared"
        )
    }
}
