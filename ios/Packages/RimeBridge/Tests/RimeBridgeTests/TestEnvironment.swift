// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// 进程内唯一的测试环境。
//
// 关键约束：librime 的 `setup()` 进程内只能生效一次。`RimeEngineTests` 与
// `RimeDeployerTests` 跑在同一个测试进程里，谁先跑都可能，因此两边必须
// **共用同一个 `user_data_dir`**：这里统一创建临时 App Group / App 沙盒目录，
// 并把 staging 目录（`<appSupport>/Rime.staging`）作为唯一的 `user_data_dir`。
// 这与主 App 的约定一致（见 RimeDeployer 的说明）。
//
// 首次访问时做一次全量部署（38MB 数据，模拟器上约 1 分钟），之后所有用例
// 复用。临时目录故意不删：部署产物是共享的，删了后续用例就要重新编译。

import Foundation
import MyTrimeCore
import XCTest

@testable import RimeBridge

enum TestEnvironmentError: Error, CustomStringConvertible {
    case deployFailed(sharedDir: String, userDir: String)
    case engineUnavailable

    var description: String {
        switch self {
        case let .deployFailed(sharedDir, userDir):
            return "librime 部署失败：shared=\(sharedDir) user=\(userDir)"
        case .engineUnavailable:
            return "rime_get_api() 返回空"
        }
    }
}

final class TestEnvironment {

    /// 一次引导的全部产物。
    struct Context {
        let root: URL
        let engine: RimeEngine
        let paths: RimePaths
        let sharedDataDir: URL

        /// 测试用的“App 版本”，故意固定，便于断言版本戳内容。
        var appVersion: String { "0.1.0" }
        var appBuild: String { "1" }

        func makeDeployer() -> RimeDeployer {
            RimeDeployer(engine: engine,
                         paths: paths,
                         sharedDataDir: sharedDataDir,
                         appVersion: appVersion,
                         appBuild: appBuild)
        }
    }

    static let shared = TestEnvironment()

    private let lock = NSLock()
    private var cached: Result<Context, Error>?

    private init() {}

    /// 拿到共享环境；未设置 `RIME_SHARED_DIR` 时抛 `XCTSkip`。
    func context() throws -> Context {
        lock.lock()
        defer { lock.unlock() }
        if let cached {
            return try cached.get()
        }
        let result = Result { try bootstrap() }
        cached = result
        return try result.get()
    }

    // MARK: - 引导

    private func bootstrap() throws -> Context {
        guard let sharedDirPath = ProcessInfo.processInfo.environment["RIME_SHARED_DIR"],
              !sharedDirPath.isEmpty
        else {
            throw XCTSkip("未设置 RIME_SHARED_DIR，跳过 RimeBridge 集成测试")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: sharedDirPath, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            throw XCTSkip("RIME_SHARED_DIR 不是目录：\(sharedDirPath)")
        }

        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("mytrime-rime-tests-\(UUID().uuidString)", isDirectory: true)
        let group = root.appendingPathComponent("group", isDirectory: true)
        let appSupport = root.appendingPathComponent("appSupport", isDirectory: true)
        let paths = RimePaths(appGroupContainer: group, appSupportDirectory: appSupport)
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: paths.stagingRimeDir, withIntermediateDirectories: true)

        guard let engine = RimeEngine() else {
            throw TestEnvironmentError.engineUnavailable
        }
        engine.setup(sharedDataDir: sharedDirPath, userDataDir: paths.stagingRimeDir.path)
        guard engine.deploy(fullCheck: true) else {
            throw TestEnvironmentError.deployFailed(sharedDir: sharedDirPath,
                                                    userDir: paths.stagingRimeDir.path)
        }

        return Context(root: root,
                       engine: engine,
                       paths: paths,
                       sharedDataDir: URL(fileURLWithPath: sharedDirPath, isDirectory: true))
    }
}
