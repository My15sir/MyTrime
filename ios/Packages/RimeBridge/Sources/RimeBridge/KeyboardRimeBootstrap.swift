// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// 键盘扩展启动 librime 的预编译模式（P8）：
//
// * 词库在 CI 里用 librime 编译好，随 IPA 放在主 App 的 `RimeShared/build/`；
//   主 App 与键盘都直接加载它，不在设备上部署。
// * librime 的 `CreateDeployedResourceResolver` 先查 `staging_dir` 再回退
//   `prebuilt_data_dir`（`rime/service.cc:181`），所以这里把两者都指向
//   `RimeShared/build`，即使 App Group 不可用、`user_data_dir` 是空的也能读词库。
// * `user_data_dir` 优先用 App Group 的 `Rime/`（将来共享用户词库），
//   不可用时退回扩展自身沙盒的 `Application Support/Rime`；不再要求 App Group。
// * 不再读取部署版本戳，不再要求 App Group。

import Foundation
import MyTrimeCore

/// 键盘启动失败原因。
public enum KeyboardBootstrapFailure: Error, Equatable, Sendable, CustomStringConvertible {

    /// 主 App 的 `RimeShared` 目录缺失（侧载工具可能只装了扩展）。
    case missingSharedData(path: String)

    /// `RimeShared/build/default.yaml` 不存在（IPA 打包时漏了预编译词库）。
    case missingPrebuiltData(path: String)

    /// `rime_get_api()` 返回空。
    case engineUnavailable

    /// `setup()` 进程内已绑定到别的 `user_data_dir`。
    case userDataDirMismatch(actual: String?)

    /// 无法创建 librime 会话。
    case sessionCreationFailed

    /// 给用户看的简短提示。
    public var userMessage: String {
        switch self {
        case .missingSharedData:
            return "键盘数据缺失，请重新安装 MyTrime"
        case .missingPrebuiltData:
            return "键盘词库缺失，请重新安装 MyTrime"
        case .engineUnavailable, .userDataDirMismatch, .sessionCreationFailed:
            return "词库加载失败，请重开键盘"
        }
    }

    public var description: String {
        switch self {
        case .missingSharedData(let path):
            return "missingSharedData(\(path))"
        case .missingPrebuiltData(let path):
            return "missingPrebuiltData(\(path))"
        case .engineUnavailable:
            return "engineUnavailable"
        case .userDataDirMismatch(let actual):
            return "userDataDirMismatch(actual: \(actual ?? "nil"))"
        case .sessionCreationFailed:
            return "sessionCreationFailed"
        }
    }
}

/// 键盘扩展启动 Rime 的入口（预编译模式）。
public struct KeyboardRimeBootstrap: @unchecked Sendable {

    public let paths: RimePaths

    /// 主 App 的 `RimeShared` 目录（含源 yaml 与 `build/` 预编译产物）。
    public let sharedDataDir: URL

    /// 显式指定的方案 ID；为空时从 `UserDefaults` 读取，再退回默认方案。
    public let selectedSchemaId: String?

    /// 注入的 `UserDefaults`（测试用）；nil 时优先 App Group，否则标准 defaults。
    public let userDefaults: UserDefaults?

    private let fileManager: FileManager

    public init(paths: RimePaths,
                sharedDataDir: URL,
                selectedSchemaId: String? = nil,
                userDefaults: UserDefaults? = nil,
                fileManager: FileManager = .default) {
        self.paths = paths
        self.sharedDataDir = sharedDataDir
        self.selectedSchemaId = selectedSchemaId
        self.userDefaults = userDefaults
        self.fileManager = fileManager
    }

    /// 预编译词库目录：`<shared>/build`。
    public var prebuiltDataDir: URL {
        sharedDataDir.appendingPathComponent("build", isDirectory: true)
    }

    /// 启动引擎并创建会话。
    public func start() -> Result<RimeInputEngine, KeyboardBootstrapFailure> {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: sharedDataDir.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return .failure(.missingSharedData(path: sharedDataDir.path))
        }

        let buildDir = prebuiltDataDir
        let defaultYaml = buildDir.appendingPathComponent("default.yaml")
        guard fileManager.fileExists(atPath: defaultYaml.path) else {
            return .failure(.missingPrebuiltData(path: defaultYaml.path))
        }

        guard let engine = RimeEngine() else {
            return .failure(.engineUnavailable)
        }

        let userDataDir = paths.keyboardUserDataDir
        // 扩展自己的沙盒目录（或 App Group 目录）必须先存在，librime 才不会把
        // 用户词库写到别处；App Group 不可用时这里是扩展自己的 Application Support。
        try? fileManager.createDirectory(at: userDataDir, withIntermediateDirectories: true)

        engine.setup(sharedDataDir: sharedDataDir.path,
                     userDataDir: userDataDir.path,
                     prebuiltDataDir: buildDir.path,
                     stagingDir: buildDir.path)

        guard engine.configuredUserDataDir == userDataDir.path else {
            return .failure(.userDataDirMismatch(actual: engine.configuredUserDataDir))
        }

        guard let inputEngine = RimeInputEngine(engine: engine, schemaId: resolvedSchemaId()) else {
            return .failure(.sessionCreationFailed)
        }
        return .success(inputEngine)
    }

    /// 解析当前应使用的方案 ID：显式参数 → 持久化的选择 → 默认方案。
    ///
    /// App Group 可用时读写共享 `UserDefaults`；不可用时用扩展自身的
    /// `UserDefaults.standard`（主 App 同样回退到自己的 standard）。
    public func resolvedSchemaId() -> String {
        if let selectedSchemaId, !selectedSchemaId.isEmpty {
            return selectedSchemaId
        }
        let defaults = userDefaults
            ?? AppGroupContainerResolver.resolve().makeUserDefaults()
            ?? .standard
        if let stored = defaults.string(forKey: AppGroup.selectedSchemaIdKey), !stored.isEmpty {
            return stored
        }
        return AppGroup.defaultSchemaId
    }

    /// 键盘扩展 bundle 的 `RimeShared` 位置：`<App.app>/PlugIns/<Keyboard.appex>`
    /// 向上两级到主 App bundle，再拼 `RimeShared`。
    public static func extensionSharedDataDir(extensionBundleURL: URL,
                                              fileManager: FileManager = .default) -> URL {
        extensionBundleURL
            .deletingLastPathComponent() // PlugIns
            .deletingLastPathComponent() // MyTrime.app
            .appendingPathComponent("RimeShared", isDirectory: true)
    }

    /// 按宿主 bundle 推导 `RimeShared` 并启动。
    public static func forPaths(paths: RimePaths,
                                bundle: Bundle = .main,
                                selectedSchemaId: String? = nil) -> Result<RimeInputEngine, KeyboardBootstrapFailure> {
        let bootstrap = KeyboardRimeBootstrap(
            paths: paths,
            sharedDataDir: extensionSharedDataDir(extensionBundleURL: bundle.bundleURL),
            selectedSchemaId: selectedSchemaId
        )
        return bootstrap.start()
    }
}
