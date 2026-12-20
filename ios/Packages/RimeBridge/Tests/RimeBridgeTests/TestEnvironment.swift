// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// 进程内唯一的测试环境。
//
// 关键约束：librime 的 `setup()` 进程内只能生效一次。`RimeEngineTests` 与
// `RimeInputEngineTests` 跑在同一个测试进程里，谁先跑都可能，因此两边必须
// **共用同一个 `user_data_dir`**：这里统一创建临时 App Group / App 沙盒目录，
// 并做一次全量部署（把精简数据集编译到 `<user>/build/`），之后所有用例复用。
// 临时目录故意不删：部署产物是共享的，删了后续用例就要重新编译。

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
        try FileManager.default.createDirectory(at: paths.keyboardUserDataDir,
                                                withIntermediateDirectories: true)

        guard let engine = RimeEngine() else {
            throw TestEnvironmentError.engineUnavailable
        }
        engine.setup(sharedDataDir: sharedDirPath, userDataDir: paths.keyboardUserDataDir.path)
        guard engine.deploy(fullCheck: true) else {
            throw TestEnvironmentError.deployFailed(sharedDir: sharedDirPath,
                                                    userDir: paths.keyboardUserDataDir.path)
        }

        return Context(root: root,
                       engine: engine,
                       paths: paths,
                       sharedDataDir: URL(fileURLWithPath: sharedDirPath, isDirectory: true))
    }
}
