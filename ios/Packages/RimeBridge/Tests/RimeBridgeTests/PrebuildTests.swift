// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// P8 预编译词库的导出与运行时验证。
//
// librime 的 `setup()` 进程内只生效一次，因此这两个用例必须由
// `ios/Scripts/prebuild-rime-data.sh` 用 `-only-testing` 各自单独起进程运行：
//
// 1. `testExportPrebuiltData`：用精简数据集部署到临时 user 目录，导出
//    `<user>/build/`（除 `user.yaml`）到 `MYTRIME_PREBUILT_OUT`。
// 2. `testPrebuiltRuntime`：在一个全新进程里以已含 `build/` 的 RimeShared
//    作为 shared、空的临时目录作为 user，不调用 deploy，直接加载预编译产物。
//
// 默认运行整个 RimeBridgeTests target 时，两个环境变量都未设置，用例自动 skip，
// 不会与 RimeEngineTests / TestEnvironment 的进程级 setup 冲突。

import XCTest
@testable import RimeBridge

final class PrebuildTests: XCTestCase {

    // MARK: - 环境变量

    /// xcodebuild 会把 `TEST_RUNNER_` 前缀去掉后传给测试进程；
    /// 这里同时兼容直接设置未加前缀变量的场景。
    private func env(_ name: String) -> String? {
        let environment = ProcessInfo.processInfo.environment
        let value = environment[name] ?? environment["TEST_RUNNER_\(name)"]
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private func makeTempDirectory(_ name: String) throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("mytrime-prebuild-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - 导出预编译词库

    func testExportPrebuiltData() throws {
        guard let outPath = env("MYTRIME_PREBUILT_OUT") else {
            throw XCTSkip("未设置 MYTRIME_PREBUILT_OUT，跳过预编译词库导出")
        }
        guard let sharedPath = env("RIME_SHARED_DIR") else {
            throw XCTSkip("未设置 RIME_SHARED_DIR（TEST_RUNNER_RIME_SHARED_DIR），跳过预编译词库导出")
        }

        let fileManager = FileManager.default
        let userDir = try makeTempDirectory("export-user")
        defer { try? fileManager.removeItem(at: userDir) }

        let engine = try XCTUnwrap(RimeEngine(), "rime_get_api() 返回空")
        engine.setup(sharedDataDir: sharedPath, userDataDir: userDir.path)
        XCTAssertEqual(engine.configuredUserDataDir, userDir.path)
        XCTAssertTrue(engine.deploy(fullCheck: true), "deploy(fullCheck: true) 启动失败")

        let buildDir = userDir.appendingPathComponent("build", isDirectory: true)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(fileManager.fileExists(atPath: buildDir.path, isDirectory: &isDirectory),
                      "部署后没有生成 build/：\(buildDir.path)")
        XCTAssertTrue(isDirectory.boolValue)

        let outURL = URL(fileURLWithPath: outPath, isDirectory: true)
        if fileManager.fileExists(atPath: outURL.path) {
            try fileManager.removeItem(at: outURL)
        }
        try fileManager.createDirectory(at: outURL, withIntermediateDirectories: true)

        // 复制 <user>/build/ 里除 user.yaml 外的全部文件（递归，保留相对路径）。
        let buildPath = buildDir.standardizedFileURL.path
        let prefix = buildPath.hasSuffix("/") ? buildPath : buildPath + "/"
        guard let enumerator = fileManager.enumerator(
            at: buildDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        ) else {
            XCTFail("无法枚举 build 目录：\(buildDir.path)")
            return
        }

        for case let url as URL in enumerator {
            let standardized = url.standardizedFileURL
            guard standardized.path.hasPrefix(prefix) else { continue }
            let relative = String(standardized.path.dropFirst(prefix.count))
            if relative == "user.yaml" || relative.hasPrefix("user.yaml/") {
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            let destination = outURL.appendingPathComponent(relative)
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true {
                try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
            } else {
                try fileManager.createDirectory(at: destination.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
                try fileManager.copyItem(at: url, to: destination)
            }
        }

        // 打印文件清单与大小。
        let files = try fileManager.subpathsOfDirectory(atPath: outURL.path).sorted()
        var listing: [String] = []
        var regularFiles: [String] = []
        for relative in files {
            let url = outURL.appendingPathComponent(relative)
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
                continue
            }
            regularFiles.append(relative)
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            listing.append("  \(relative) (\(size) bytes)")
        }
        print("预编译词库文件（\(regularFiles.count) 个）：\n" + listing.joined(separator: "\n"))

        for required in ["default.yaml", "double_pinyin_flypy.schema.yaml", "tigress.schema.yaml"] {
            XCTAssertTrue(regularFiles.contains(required), "预编译词库缺少 \(required)")
        }
        XCTAssertTrue(regularFiles.contains { $0.hasSuffix(".prism.bin") },
                      "预编译词库缺少 *.prism.bin")
        XCTAssertTrue(regularFiles.contains { $0.hasSuffix(".table.bin") },
                      "预编译词库缺少 *.table.bin")
        XCTAssertFalse(regularFiles.contains("user.yaml"), "user.yaml 不应导出")
    }

    // MARK: - 预编译产物运行时加载

    func testPrebuiltRuntime() throws {
        guard let verifySharedPath = env("MYTRIME_PREBUILT_VERIFY_SHARED") else {
            throw XCTSkip("未设置 MYTRIME_PREBUILT_VERIFY_SHARED，跳过预编译运行时验证")
        }

        let fileManager = FileManager.default
        let sharedDir = URL(fileURLWithPath: verifySharedPath, isDirectory: true)
        let buildDir = sharedDir.appendingPathComponent("build", isDirectory: true)
        let userDir = try makeTempDirectory("runtime-user")
        defer { try? fileManager.removeItem(at: userDir) }

        let engine = try XCTUnwrap(RimeEngine(), "rime_get_api() 返回空")
        // staging_dir 与 prebuilt_data_dir 都指向 <shared>/build；不调用 deploy。
        engine.setup(sharedDataDir: sharedDir.path,
                     userDataDir: userDir.path,
                     prebuiltDataDir: buildDir.path,
                     stagingDir: buildDir.path)
        XCTAssertEqual(engine.configuredUserDataDir, userDir.path)

        let schemas = engine.schemaList().map(\.schemaId)
        XCTAssertEqual(schemas, ["double_pinyin_flypy", "tigress"],
                       "预编译产物加载的 schema_list 不对：\(schemas)")

        // 小鹤双拼：nihc 首选“你好”。
        let flypySession = try XCTUnwrap(engine.createSession())
        defer { engine.destroySession(flypySession) }
        XCTAssertTrue(engine.selectSchema("double_pinyin_flypy", session: flypySession))
        XCTAssertEqual(engine.currentSchemaId(session: flypySession), "double_pinyin_flypy")
        XCTAssertTrue(engine.inputString("nihc", session: flypySession))
        let flypyContext = try XCTUnwrap(engine.context(session: flypySession, maxCandidates: 10))
        XCTAssertEqual(flypyContext.candidates.first?.text, "你好",
                       "小鹤双拼 nihc 首选不是“你好”：\(flypyContext.candidates.prefix(5).map(\.text))")

        // 雾凇词库：旧词库打不出的常用词应为首选。
        for (code, word) in [("wzxbvifu", "微信支付"), ("qukklm", "区块链"), ("ihdmbc", "充电宝")] {
            engine.clearComposition(session: flypySession)
            XCTAssertTrue(engine.inputString(code, session: flypySession))
            let context = try XCTUnwrap(engine.context(session: flypySession, maxCandidates: 10))
            XCTAssertEqual(context.candidates.first?.text, word,
                           "\(code) 首选应为“\(word)”：\(context.candidates.prefix(5).map(\.text))")
        }

        // 虎码：u 候选含“的”；`nihc 反查有候选。
        let tigressSession = try XCTUnwrap(engine.createSession())
        defer { engine.destroySession(tigressSession) }
        XCTAssertTrue(engine.selectSchema("tigress", session: tigressSession))
        XCTAssertEqual(engine.currentSchemaId(session: tigressSession), "tigress")
        XCTAssertTrue(engine.inputString("u", session: tigressSession))
        let tigressContext = try XCTUnwrap(engine.context(session: tigressSession, maxCandidates: 100))
        XCTAssertTrue(tigressContext.candidates.map(\.text).contains("的"),
                      "虎码 u 候选里没有“的”：\(tigressContext.candidates.prefix(5).map(\.text))")

        engine.clearComposition(session: tigressSession)
        XCTAssertTrue(engine.inputString("`nihc", session: tigressSession))
        let reverseContext = try XCTUnwrap(engine.context(session: tigressSession, maxCandidates: 100))
        XCTAssertFalse(reverseContext.candidates.isEmpty,
                       "虎码反查 `nihc 无候选（preedit=\(reverseContext.preedit)）")
    }
}
