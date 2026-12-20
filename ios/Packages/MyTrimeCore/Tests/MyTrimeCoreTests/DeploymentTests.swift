// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// 部署路径、数据指纹与两步落盘（staging → App Group）的单元测试。
///
/// 全部在临时目录里构造假的 group / appSupport / shared 目录，
/// 不依赖 librime，因此可以在 Linux 上跑。
final class DeploymentTests: XCTestCase {

    private let fileManager = FileManager.default
    private var root: URL!
    private var groupContainer: URL!
    private var appSupport: URL!
    private var sharedData: URL!
    private var paths: RimePaths!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("mytrime-deployment-tests-\(UUID().uuidString)", isDirectory: true)
        groupContainer = root.appendingPathComponent("group", isDirectory: true)
        appSupport = root.appendingPathComponent("appSupport", isDirectory: true)
        sharedData = root.appendingPathComponent("shared", isDirectory: true)
        for directory in [groupContainer!, appSupport!, sharedData!] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        paths = RimePaths(appGroupContainer: groupContainer, appSupportDirectory: appSupport)
    }

    override func tearDownWithError() throws {
        if let root {
            try? fileManager.removeItem(at: root)
        }
    }

    // MARK: - 目录约定

    func testPathsLayout() throws {
        let paths = try XCTUnwrap(self.paths)
        XCTAssertEqual(paths.appGroupRimeDir.path,
                       groupContainer.appendingPathComponent("Rime").path)
        XCTAssertEqual(paths.appGroupBuildDir.path,
                       groupContainer.appendingPathComponent("Rime/build").path)
        XCTAssertEqual(paths.appGroupBuildNewDir.path,
                       groupContainer.appendingPathComponent("Rime/build.new").path)
        XCTAssertEqual(paths.appGroupBuildOldDir.path,
                       groupContainer.appendingPathComponent("Rime/build.old").path)
        XCTAssertEqual(paths.stagingRimeDir.path,
                       appSupport.appendingPathComponent("Rime.staging").path)
        XCTAssertEqual(paths.stagingBuildDir.path,
                       appSupport.appendingPathComponent("Rime.staging/build").path)
        XCTAssertEqual(paths.stampFile.path,
                       groupContainer.appendingPathComponent("Rime/.mytrime-deploy.json").path)
    }

    // MARK: - 数据指纹

    func testFingerprintIsStableAndOrderIndependent() throws {
        try writeSharedFile("default.yaml", "schema_list: [double_pinyin_flypy]\n")
        try writeSharedFile("opencc/emoji.json", "{\"emoji\":[]}")
        try writeSharedFile("double_pinyin_flypy.schema.yaml", "schema: {schema_id: double_pinyin_flypy}\n")

        let first = try DeploymentStamp.fingerprint(sharedDataDir: sharedData)
        let second = try DeploymentStamp.fingerprint(sharedDataDir: sharedData)
        XCTAssertEqual(first, second, "同内容两次指纹必须相同")
        XCTAssertEqual(first.count, 64, "指纹应为 64 位十六进制")

        // 触碰 mtime 不应改变指纹（只看路径 + 大小 + 内容）。
        let file = sharedData.appendingPathComponent("default.yaml")
        try fileManager.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)],
                                      ofItemAtPath: file.path)
        XCTAssertEqual(try DeploymentStamp.fingerprint(sharedDataDir: sharedData), first)
    }

    func testFingerprintChangesWithOneByte() throws {
        try writeSharedFile("default.yaml", "schema_list: [double_pinyin_flypy]\n")
        let before = try DeploymentStamp.fingerprint(sharedDataDir: sharedData)

        try writeSharedFile("default.yaml", "schema_list: [double_pinyin_flypX]\n")
        let after = try DeploymentStamp.fingerprint(sharedDataDir: sharedData)
        XCTAssertNotEqual(before, after, "改 1 个字节必须改变指纹")
    }

    func testFingerprintChangesWhenFileAddedOrRemoved() throws {
        try writeSharedFile("default.yaml", "a")
        let base = try DeploymentStamp.fingerprint(sharedDataDir: sharedData)

        try writeSharedFile("extra.yaml", "")
        let added = try DeploymentStamp.fingerprint(sharedDataDir: sharedData)
        XCTAssertNotEqual(base, added, "新增文件（即使是空文件）必须改变指纹")

        try fileManager.removeItem(at: sharedData.appendingPathComponent("extra.yaml"))
        XCTAssertEqual(try DeploymentStamp.fingerprint(sharedDataDir: sharedData), base)

        try fileManager.removeItem(at: sharedData.appendingPathComponent("default.yaml"))
        XCTAssertNotEqual(try DeploymentStamp.fingerprint(sharedDataDir: sharedData), base,
                          "删除文件必须改变指纹")
    }

    func testFingerprintRejectsMissingDirectory() {
        let missing = root.appendingPathComponent("nope", isDirectory: true)
        XCTAssertThrowsError(try DeploymentStamp.fingerprint(sharedDataDir: missing))
    }

    // MARK: - prepareStaging

    func testPrepareStagingCopiesUserFilesButNotBuild() throws {
        let rime = paths.appGroupRimeDir
        try fileManager.createDirectory(at: rime, withIntermediateDirectories: true)
        try write("double_pinyin_flypy.custom.yaml", "patch: {}\n", in: rime)
        try write("installation.yaml", "installation_id: abc\n", in: rime)
        try write("user.txt", "词\tci\n", in: rime)
        try write("double_pinyin_flypy.userdb/CURRENT", "MANIFEST-000001\n", in: rime)
        try write("default.yaml", "schema_list: []\n", in: rime)
        try write("build/double_pinyin_flypy.schema.yaml", "stale\n", in: rime)
        try write(RimePaths.stampFileName, "{}", in: rime)

        let synchronizer = StagingSynchronizer()
        try synchronizer.prepareStaging(paths: paths)

        let staging = paths.stagingRimeDir
        for expected in ["double_pinyin_flypy.custom.yaml", "installation.yaml", "user.txt", "double_pinyin_flypy.userdb/CURRENT"] {
            XCTAssertTrue(fileManager.fileExists(atPath: staging.appendingPathComponent(expected).path),
                          "应复制 \(expected)")
        }
        for unexpected in ["build", "default.yaml", RimePaths.stampFileName] {
            XCTAssertFalse(fileManager.fileExists(atPath: staging.appendingPathComponent(unexpected).path),
                           "不应复制 \(unexpected)")
        }
    }

    func testPrepareStagingWipesPreviousStaging() throws {
        try write("build/leftover.bin", "x", in: paths.stagingRimeDir)
        try write("stale.tmp", "x", in: paths.stagingRimeDir)

        let synchronizer = StagingSynchronizer()
        try synchronizer.prepareStaging(paths: paths)

        XCTAssertFalse(fileManager.fileExists(atPath: paths.stagingBuildDir.path))
        XCTAssertFalse(fileManager.fileExists(atPath: paths.stagingRimeDir.appendingPathComponent("stale.tmp").path))
        var isDirectory: ObjCBool = false
        XCTAssertTrue(fileManager.fileExists(atPath: paths.stagingRimeDir.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
    }

    // MARK: - commit

    func testCommitReplacesBuildAndWritesStamp() throws {
        // 旧 build + 用户配置
        try write("build/double_pinyin_flypy.schema.yaml", "old\n", in: paths.appGroupRimeDir)
        try write("double_pinyin_flypy.custom.yaml", "patch: {}\n", in: paths.appGroupRimeDir)
        // staging（部署产物 + 用户改过的配置）
        try write("build/double_pinyin_flypy.schema.yaml", "new\n", in: paths.stagingRimeDir)
        try write("build/double_pinyin_flypy.prism.bin", "prism", in: paths.stagingRimeDir)
        try write("double_pinyin_flypy.custom.yaml", "patch: {edited: true}\n", in: paths.stagingRimeDir)

        let stamp = makeStamp()
        let synchronizer = StagingSynchronizer()
        try synchronizer.commit(paths: paths, stamp: stamp)

        let build = paths.appGroupBuildDir
        XCTAssertEqual(try String(contentsOf: build.appendingPathComponent("double_pinyin_flypy.schema.yaml"), encoding: .utf8),
                       "new\n")
        XCTAssertTrue(fileManager.fileExists(atPath: build.appendingPathComponent("double_pinyin_flypy.prism.bin").path))
        XCTAssertFalse(fileManager.fileExists(atPath: paths.appGroupBuildNewDir.path))
        XCTAssertFalse(fileManager.fileExists(atPath: paths.appGroupBuildOldDir.path))

        // 用户配置被回写
        XCTAssertEqual(try String(contentsOf: paths.appGroupRimeDir.appendingPathComponent("double_pinyin_flypy.custom.yaml"),
                                  encoding: .utf8),
                       "patch: {edited: true}\n")

        // 版本戳可读回且匹配
        let readBack = try XCTUnwrap(synchronizer.readStamp(paths: paths))
        XCTAssertTrue(readBack.matches(stamp))
        XCTAssertEqual(readBack.dataFingerprint, stamp.dataFingerprint)
        XCTAssertTrue(synchronizer.isDeploymentCurrent(paths: paths, expected: stamp))

        var other = stamp
        other.appBuild = "999"
        XCTAssertFalse(synchronizer.isDeploymentCurrent(paths: paths, expected: other))
    }

    func testStampRoundTripKeepsComparableFields() throws {
        let stamp = makeStamp()
        let decoded = try DeploymentStamp(jsonData: try stamp.jsonData())
        XCTAssertTrue(decoded.matches(stamp))
        XCTAssertEqual(decoded.appVersion, stamp.appVersion)
        XCTAssertEqual(decoded.appBuild, stamp.appBuild)
        XCTAssertEqual(decoded.librimeVersion, stamp.librimeVersion)
        XCTAssertEqual(decoded.dataFingerprint, stamp.dataFingerprint)
        // ISO 8601 只有秒精度
        XCTAssertEqual(decoded.deployedAt.timeIntervalSince1970,
                       stamp.deployedAt.timeIntervalSince1970,
                       accuracy: 1.0)
    }

    func testMatchesIgnoresVersionAndTimestamp() {
        var a = makeStamp()
        let b = a
        a.appVersion = "9.9.9"
        a.deployedAt = Date(timeIntervalSince1970: 1)
        XCTAssertTrue(a.matches(b), "appVersion / deployedAt 不参与比较")

        a.dataFingerprint = "changed"
        XCTAssertFalse(a.matches(b))
    }

    func testSecondCommitOverwritesExistingBuild() throws {
        let synchronizer = StagingSynchronizer()
        try write("build/artifact.txt", "v1", in: paths.stagingRimeDir)
        try synchronizer.commit(paths: paths, stamp: makeStamp(appBuild: "1"))
        XCTAssertEqual(try artifact(), "v1")

        try fileManager.removeItem(at: paths.stagingRimeDir)
        try write("build/artifact.txt", "v2", in: paths.stagingRimeDir)
        try write("build/extra.bin", "extra", in: paths.stagingRimeDir)
        try synchronizer.commit(paths: paths, stamp: makeStamp(appBuild: "2"))

        XCTAssertEqual(try artifact(), "v2", "第二次 commit 应整体替换 build")
        XCTAssertTrue(fileManager.fileExists(atPath: paths.appGroupBuildDir.appendingPathComponent("extra.bin").path))
        XCTAssertEqual(synchronizer.readStamp(paths: paths)?.appBuild, "2")
        XCTAssertFalse(fileManager.fileExists(atPath: paths.appGroupBuildOldDir.path))
    }

    /// 中断恢复：commit 在写版本戳之前抛错，旧 build 必须逐字节保持原样，
    /// 且下一次 commit 能正常完成。
    func testCommitFailureBeforeStampKeepsOldBuildIntact() throws {
        try write("build/double_pinyin_flypy.schema.yaml", "old\n", in: paths.appGroupRimeDir)
        try write("build/old-only.bin", "keep", in: paths.appGroupRimeDir)
        try write("build/artifact.txt", "new", in: paths.stagingRimeDir)

        struct InjectedFailure: Error {}
        let failing = StagingSynchronizer(failureHook: { stage in
            if stage == .beforeWriteStamp {
                throw InjectedFailure()
            }
        })
        XCTAssertThrowsError(try failing.commit(paths: paths, stamp: makeStamp()))

        // 旧 build 完整未变
        XCTAssertEqual(try String(contentsOf: paths.appGroupBuildDir.appendingPathComponent("double_pinyin_flypy.schema.yaml"),
                                  encoding: .utf8),
                       "old\n")
        XCTAssertTrue(fileManager.fileExists(atPath: paths.appGroupBuildDir.appendingPathComponent("old-only.bin").path))
        XCTAssertFalse(fileManager.fileExists(atPath: paths.appGroupBuildDir.appendingPathComponent("artifact.txt").path))
        // 中间目录与版本戳都被清理
        XCTAssertFalse(fileManager.fileExists(atPath: paths.appGroupBuildNewDir.path))
        XCTAssertFalse(fileManager.fileExists(atPath: paths.appGroupBuildOldDir.path))
        XCTAssertNil(failing.readStamp(paths: paths), "失败的部署不应留下版本戳")
        XCTAssertTrue(failing.isDeploymentCurrent(paths: paths, expected: makeStamp()) == false)

        // 重试成功
        let synchronizer = StagingSynchronizer()
        try synchronizer.commit(paths: paths, stamp: makeStamp())
        XCTAssertEqual(try artifact(), "new")
        XCTAssertNotNil(synchronizer.readStamp(paths: paths))
    }

    /// 中断恢复：commit 在复制 build.new 之后抛错，`build.new` 必须被清理。
    func testCommitFailureAfterCopyCleansBuildNew() throws {
        try write("build/artifact.txt", "old", in: paths.appGroupRimeDir)
        try write("build/artifact.txt", "new", in: paths.stagingRimeDir)

        struct InjectedFailure: Error {}
        let failing = StagingSynchronizer(failureHook: { stage in
            if stage == .afterCopyBuild { throw InjectedFailure() }
        })
        XCTAssertThrowsError(try failing.commit(paths: paths, stamp: makeStamp()))

        XCTAssertEqual(try artifact(), "old")
        XCTAssertFalse(fileManager.fileExists(atPath: paths.appGroupBuildNewDir.path))
        XCTAssertFalse(fileManager.fileExists(atPath: paths.appGroupBuildOldDir.path))

        try StagingSynchronizer().commit(paths: paths, stamp: makeStamp())
        XCTAssertEqual(try artifact(), "new")
    }

    /// 模拟“进程在两次 rename 之间被杀”：只剩 build.old，没有 build。
    /// 下次 commit 必须先把 build.old 还原成 build，再正常替换。
    func testCommitRecoversFromKilledSwap() throws {
        try write("build.old/artifact.txt", "old", in: paths.appGroupRimeDir)
        try write("build.new/artifact.txt", "half", in: paths.appGroupRimeDir)
        try write("build/artifact.txt", "new", in: paths.stagingRimeDir)

        let synchronizer = StagingSynchronizer()
        try synchronizer.recoverInterruptedCommit(paths: paths)
        XCTAssertEqual(try artifact(), "old", "build.old 应被还原成 build")
        XCTAssertFalse(fileManager.fileExists(atPath: paths.appGroupBuildNewDir.path))

        try synchronizer.commit(paths: paths, stamp: makeStamp())
        XCTAssertEqual(try artifact(), "new")
    }

    /// 模拟“进程在交换之后被杀”：build 与 build.old 同时存在。
    func testCommitDropsStaleBuildOld() throws {
        try write("build/artifact.txt", "new", in: paths.appGroupRimeDir)
        try write("build.old/artifact.txt", "old", in: paths.appGroupRimeDir)

        let synchronizer = StagingSynchronizer()
        try synchronizer.recoverInterruptedCommit(paths: paths)
        XCTAssertEqual(try artifact(), "new")
        XCTAssertFalse(fileManager.fileExists(atPath: paths.appGroupBuildOldDir.path))
    }

    func testCommitWithoutStagingBuildThrows() {
        let synchronizer = StagingSynchronizer()
        XCTAssertThrowsError(try synchronizer.commit(paths: paths, stamp: makeStamp())) { error in
            guard case StagingSynchronizerError.missingStagingBuild = error else {
                return XCTFail("错误类型不对：\(error)")
            }
        }
        XCTAssertFalse(fileManager.fileExists(atPath: paths.appGroupBuildDir.path))
    }

    // MARK: - 辅助

    private func makeStamp(appBuild: String = "1") -> DeploymentStamp {
        DeploymentStamp(appVersion: "0.1.0",
                        appBuild: appBuild,
                        dataFingerprint: "fingerprint",
                        librimeVersion: "1.18.0",
                        deployedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    private func artifact() throws -> String {
        try String(contentsOf: paths.appGroupBuildDir.appendingPathComponent("artifact.txt"),
                   encoding: .utf8)
    }

    private func writeSharedFile(_ relativePath: String, _ contents: String) throws {
        try write(relativePath, contents, in: sharedData)
    }

    private func write(_ relativePath: String, _ contents: String, in base: URL) throws {
        let url = base.appendingPathComponent(relativePath)
        try fileManager.createDirectory(at: url.deletingLastPathComponent(),
                                        withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
    }
}
