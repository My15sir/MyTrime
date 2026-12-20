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

    func insertText(_ text: String) {
        self.text += text
    }

    func deleteBackward() {
        deleteCount += 1
        if !text.isEmpty { text.removeLast() }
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

    // MARK: - 扩展引导（只验证拒绝路径：本进程的 setup 已绑定 staging 目录）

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

    private func writeStamp(_ stamp: DeploymentStamp, paths: RimePaths) throws {
        try FileManager.default.createDirectory(at: paths.appGroupRimeDir,
                                                withIntermediateDirectories: true)
        try stamp.jsonData().write(to: paths.stampFile)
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
        let bootstrap = KeyboardRimeBootstrap(
            paths: paths,
            sharedDataDir: paths.appGroupContainer.appendingPathComponent("RimeShared", isDirectory: true),
            appBuild: "1",
            selectedSchemaId: "double_pinyin_flypy"
        )
        let reason = failure(of: bootstrap)
        guard case .missingSharedData? = reason else {
            return XCTFail("应当报 missingSharedData，实际：\(String(describing: reason))")
        }
    }

    func testBootstrapRejectsMissingStamp() throws {
        let paths = try makeTempPaths()
        let bootstrap = KeyboardRimeBootstrap(paths: paths,
                                              sharedDataDir: try makeSystem().context.sharedDataDir,
                                              appBuild: "1",
                                              selectedSchemaId: "double_pinyin_flypy")
        XCTAssertEqual(failure(of: bootstrap), .notDeployed)
    }

    func testBootstrapRejectsStaleAppBuild() throws {
        let system = try makeSystem()
        let paths = try makeTempPaths()
        try writeStamp(DeploymentStamp(appVersion: "0.1.0",
                                       appBuild: "1",
                                       dataFingerprint: "deadbeef",
                                       librimeVersion: system.context.engine.librimeVersion),
                       paths: paths)

        let bootstrap = KeyboardRimeBootstrap(paths: paths,
                                              sharedDataDir: system.context.sharedDataDir,
                                              appBuild: "2",
                                              selectedSchemaId: "double_pinyin_flypy")
        XCTAssertEqual(failure(of: bootstrap),
                       .staleDeployment(deployedAppBuild: "1", currentAppBuild: "2"))
    }

    func testBootstrapRejectsLibrimeVersionMismatch() throws {
        let system = try makeSystem()
        let paths = try makeTempPaths()
        try writeStamp(DeploymentStamp(appVersion: "0.1.0",
                                       appBuild: "1",
                                       dataFingerprint: "deadbeef",
                                       librimeVersion: "0.0.1"),
                       paths: paths)

        let bootstrap = KeyboardRimeBootstrap(paths: paths,
                                              sharedDataDir: system.context.sharedDataDir,
                                              appBuild: "1",
                                              selectedSchemaId: "double_pinyin_flypy")
        XCTAssertEqual(failure(of: bootstrap),
                       .librimeVersionMismatch(deployedVersion: "0.0.1",
                                               currentVersion: system.context.engine.librimeVersion))
    }

    /// 版本戳完全匹配时，引导会走到 `setup()`；本进程的 setup 已绑定 staging，
    /// 因此必须被 ``KeyboardBootstrapFailure/userDataDirMismatch(actual:)`` 拦下，
    /// 绝不能悄悄用错目录建会话。
    func testBootstrapRefusesWhenSetupBoundToAnotherDirectory() throws {
        let system = try makeSystem()
        let paths = try makeTempPaths()
        try writeStamp(DeploymentStamp(appVersion: "0.1.0",
                                       appBuild: "1",
                                       dataFingerprint: "deadbeef",
                                       librimeVersion: system.context.engine.librimeVersion),
                       paths: paths)

        let bootstrap = KeyboardRimeBootstrap(paths: paths,
                                              sharedDataDir: system.context.sharedDataDir,
                                              appBuild: "1",
                                              selectedSchemaId: "double_pinyin_flypy")
        let reason = failure(of: bootstrap)
        guard case let .userDataDirMismatch(actual)? = reason else {
            return XCTFail("应当报 userDataDirMismatch，实际：\(String(describing: reason))")
        }
        XCTAssertEqual(actual, system.context.paths.stagingRimeDir.path,
                       "setup 已经生效到 TestEnvironment 的 staging 目录")
    }

    func testResolvedSchemaIdFallsBackToDefault() throws {
        let system = try makeSystem()
        let paths = try makeTempPaths()
        let suiteName = "mytrime.keyboard.bootstrap.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { defaults.removePersistentDomain(forName: suiteName) }

        let bootstrap = KeyboardRimeBootstrap(paths: paths,
                                              sharedDataDir: system.context.sharedDataDir,
                                              appBuild: "1",
                                              userDefaults: defaults)
        XCTAssertEqual(bootstrap.resolvedSchemaId(), AppGroup.defaultSchemaId)

        defaults.set("luna_pinyin", forKey: AppGroup.selectedSchemaIdKey)
        XCTAssertEqual(bootstrap.resolvedSchemaId(), "luna_pinyin")

        let explicit = KeyboardRimeBootstrap(paths: paths,
                                             sharedDataDir: system.context.sharedDataDir,
                                             appBuild: "1",
                                             selectedSchemaId: "double_pinyin",
                                             userDefaults: defaults)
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
