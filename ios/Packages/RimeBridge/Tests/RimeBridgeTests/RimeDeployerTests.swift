// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// RimeDeployer 的集成测试（模拟器）。
//
// 前置条件与 `RimeEngineTests` 相同：`RIME_SHARED_DIR` 指向与 App 相同的
// 精简数据集（由 `ios/Scripts/assemble-rime-data.sh` 组装）。引擎与 staging 目录来自
// `TestEnvironment.shared`（进程内 setup 只能一次，两组测试必须共用）。
//
// 注意：每次 `deploy()` 都会清空 staging 并全量重编译（38MB 数据），
// 因此这里刻意只保留两次真正会部署的用例（A / B），其余用例只读。

import MyTrimeCore
import XCTest

@testable import RimeBridge

final class RimeDeployerTests: XCTestCase {

    private var context: TestEnvironment.Context!

    override func setUpWithError() throws {
        context = try TestEnvironment.shared.context()
    }

    // MARK: - 首次部署

    /// 首次部署：无版本戳 → `needsDeployment() == true` → 部署成功 →
    /// App Group 里出现两个方案的编译产物与可读回的版本戳。
    func testAFirstDeploymentProducesArtifactsAndStamp() async throws {
        let deployer = context.makeDeployer()
        let paths = context.paths

        // 先回到“从未部署”的状态：删掉版本戳与 App Group 里的 build/。
        // 不依赖用例执行顺序（XCTest 按名字排序，但重试/乱序也能自洽）。
        try? FileManager.default.removeItem(at: paths.stampFile)
        try? FileManager.default.removeItem(at: paths.appGroupBuildDir)
        XCTAssertNil(deployer.currentStamp())
        XCTAssertTrue(deployer.needsDeployment(), "没有版本戳时必须要求部署")

        // 放一个用户可编辑文件，验证部署会把它带进 staging 并回写。
        try FileManager.default.createDirectory(at: paths.appGroupRimeDir,
                                                withIntermediateDirectories: true)
        try Data("# 用户定制（测试用，空 patch）\n".utf8)
            .write(to: paths.appGroupRimeDir.appendingPathComponent("double_pinyin_flypy.custom.yaml"))

        let stamp = try await deployer.deploy()

        XCTAssertFalse(deployer.needsDeployment(), "部署完成后不应再要求部署")
        XCTAssertEqual(deployer.currentStamp()?.appBuild, context.appBuild)
        XCTAssertEqual(deployer.currentStamp()?.appVersion, context.appVersion)
        XCTAssertEqual(deployer.currentStamp()?.librimeVersion, context.engine.librimeVersion)
        XCTAssertTrue(try XCTUnwrap(deployer.currentStamp()).matches(stamp))

        // 方案编译产物：librime 的 SchemaUpdate 为每个方案写 <schema_id>.schema.yaml。
        let build = paths.appGroupBuildDir
        let listing = (try? FileManager.default.contentsOfDirectory(atPath: build.path).sorted()) ?? []
        for name in RimeDeployer.requiredBuildArtifacts {
            XCTAssertTrue(listing.contains(name), "build/ 缺少 \(name)，实际内容：\(listing)")
        }
        // 词典编译产物（DictCompiler 总会生成 .prism.bin / .table.bin）：
        // 小鹤双拼的方案名是 double_pinyin_flypy，词典名是 pinyin_simp。
        XCTAssertTrue(listing.contains("double_pinyin_flypy.prism.bin"),
                      "build/ 缺少 double_pinyin_flypy.prism.bin，实际内容：\(listing)")
        XCTAssertTrue(listing.contains("pinyin_simp.table.bin"),
                      "build/ 缺少 pinyin_simp.table.bin，实际内容：\(listing)")

        // 用户定制被回写 App Group（内容不变）。
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: paths.appGroupRimeDir.appendingPathComponent("double_pinyin_flypy.custom.yaml").path
        ))

        // 没有中间目录残留。
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.appGroupBuildNewDir.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.appGroupBuildOldDir.path))

        // 只读校验：不再 setup（进程内只允许一次），改为核对文件 + 版本戳。
        XCTAssertEqual(context.engine.configuredUserDataDir, paths.stagingRimeDir.path,
                       "主 App 的 user_data_dir 必须固定为 staging")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: paths.stagingBuildDir.appendingPathComponent("double_pinyin_flypy.schema.yaml").path
        ))
        print("[RimeDeployerTests] build/ 内容（\(listing.count) 项）：\(listing)")
        print("[RimeDeployerTests] 版本戳：\(String(describing: deployer.currentStamp()))")
    }

    // MARK: - 版本戳失配 → 重新部署

    /// 手动写入一个不匹配的版本戳：`needsDeployment() == true`，再次部署成功，
    /// 且旧的 `build/` 被整体替换（旧文件不残留）。
    func testBStampMismatchTriggersRedeploy() async throws {
        let deployer = context.makeDeployer()
        let paths = context.paths

        // 先确保有一个可用的部署（A 失败或顺序变化时这里也能自洽）。
        if deployer.needsDeployment() {
            _ = try await deployer.deploy()
        }

        // 塞一个只可能出现在旧 build 里的文件，验证整目录被替换。
        let staleMarker = paths.appGroupBuildDir.appendingPathComponent("stale-marker.txt")
        try Data("stale".utf8).write(to: staleMarker)

        // 篡改版本戳：appBuild 对不上 → 需要重新部署。
        var tampered = try XCTUnwrap(deployer.currentStamp())
        tampered.appBuild = "999"
        try tampered.jsonData().write(to: paths.stampFile)
        XCTAssertTrue(deployer.needsDeployment(), "版本戳失配时必须要求部署")

        let stamp = try await deployer.deploy()
        XCTAssertFalse(deployer.needsDeployment())
        XCTAssertTrue(stamp.matches(try XCTUnwrap(deployer.currentStamp())))
        XCTAssertEqual(deployer.currentStamp()?.appBuild, context.appBuild)

        XCTAssertFalse(FileManager.default.fileExists(atPath: staleMarker.path),
                       "重新部署必须整体替换 build/，旧文件不能残留")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: paths.appGroupBuildDir.appendingPathComponent("double_pinyin_flypy.prism.bin").path
        ))
    }

    // MARK: - 只读校验

    /// 部署完成后：版本戳与期望值一致、指纹与直接计算一致。
    func testCStampMatchesExpectedFingerprint() async throws {
        let deployer = context.makeDeployer()
        if deployer.needsDeployment() {
            _ = try await deployer.deploy()
        }

        let expected = try deployer.expectedStamp()
        let current = try XCTUnwrap(deployer.currentStamp())
        XCTAssertTrue(current.matches(expected))
        // 不部署的路径也要能拿到已初始化的引擎（否则方案列表为空）。
        XCTAssertTrue(deployer.prepareEngine(), "setup 幂等，且必须指向 staging")
        let schemas = context.engine.schemaList().map(\.schemaId)
        XCTAssertEqual(schemas, ["double_pinyin_flypy", "tigress"],
                       "部署后应只列出小鹤双拼与虎码，实际：\(schemas)")
        XCTAssertEqual(current.dataFingerprint,
                       try DeploymentStamp.fingerprint(sharedDataDir: context.sharedDataDir))
        XCTAssertTrue(try deployer.isDeploymentCurrent())
        XCTAssertFalse(deployer.needsDeployment())
    }

    /// 删掉版本戳就应重新要求部署（不实际部署，最后把戳写回去，避免影响其他用例）。
    func testZMissingStampRequestsDeployment() async throws {
        let deployer = context.makeDeployer()
        if deployer.needsDeployment() {
            _ = try await deployer.deploy()
        }
        let original = try XCTUnwrap(deployer.currentStamp())

        try FileManager.default.removeItem(at: context.paths.stampFile)
        XCTAssertTrue(deployer.needsDeployment(), "版本戳缺失时必须要求部署")

        try original.jsonData().write(to: context.paths.stampFile)
        XCTAssertFalse(deployer.needsDeployment())
    }
}
