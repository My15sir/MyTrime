// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 部署版本戳：记录“App Group 里的 build/ 是用哪份共享数据、哪个 librime
/// 编译出来的”，用于避免每次启动都重新部署。
///
/// 版本戳写在 `<group>/Rime/.mytrime-deploy.json`（见 ``RimePaths/stampFile``），
/// 键盘扩展只读它、与自身的期望值比对，不做任何部署动作。
public struct DeploymentStamp: Codable, Equatable, Sendable {

    /// 主 App 的 `CFBundleShortVersionString`。
    public var appVersion: String
    /// 主 App 的 `CFBundleVersion`。
    public var appBuild: String
    /// ``fingerprint(sharedDataDir:)`` 的结果。
    public var dataFingerprint: String
    /// `RimeEngine.librimeVersion`，例如 "1.18.0"。
    public var librimeVersion: String
    /// 部署完成时间。
    public var deployedAt: Date

    public init(appVersion: String,
                appBuild: String,
                dataFingerprint: String,
                librimeVersion: String,
                deployedAt: Date = Date()) {
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.dataFingerprint = dataFingerprint
        self.librimeVersion = librimeVersion
        self.deployedAt = deployedAt
    }

    /// 是否需要重新部署。
    ///
    /// 只比较会影响部署产物的三项：`appBuild`（每次发版都递增，覆盖方案数据
    /// 以外的改动）、`dataFingerprint`（共享数据内容）、`librimeVersion`
    /// （编译器版本变化会让旧 `.bin` 失效）。`appVersion` 与 `deployedAt`
    /// 仅作展示，不参与比较。
    public func matches(_ other: DeploymentStamp) -> Bool {
        appBuild == other.appBuild
            && dataFingerprint == other.dataFingerprint
            && librimeVersion == other.librimeVersion
    }

    // MARK: - 共享数据指纹

    /// 计算共享数据目录的指纹。
    ///
    /// 规则：递归收集所有**普通文件**（跳过目录与符号链接），按相对路径
    /// 排序后，依次把「相对路径 \0 字节数 \0 内容 SHA-256 的原始 32 字节 \n」
    /// 喂给一个增量 SHA-256，最终得到 64 位十六进制字符串。
    ///
    /// 相对路径参与哈希：重命名文件同样算数据变化。内部喂的是摘要的原始
    /// 字节（不是十六进制字符串），与 `sha256sum` 的十六进制输出不同——
    /// 指纹只用于与自身历史值比较，不需要与人手算的值对齐。
    public static func fingerprint(sharedDataDir: URL) throws -> String {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: sharedDataDir.path, isDirectory: &isDirectory) else {
            throw DeploymentStampError.sharedDataDirectoryMissing(sharedDataDir)
        }
        guard isDirectory.boolValue else {
            throw DeploymentStampError.sharedDataDirectoryNotDirectory(sharedDataDir)
        }

        let relativePaths = try fileManager.subpathsOfDirectory(atPath: sharedDataDir.path).sorted()

        var hasher = SHA256()
        for relativePath in relativePaths {
            let fileURL = sharedDataDir.appendingPathComponent(relativePath)
            let attributes: [FileAttributeKey: Any]
            do {
                attributes = try fileManager.attributesOfItem(atPath: fileURL.path)
            } catch {
                throw DeploymentStampError.unreadableFile(fileURL, underlying: error)
            }
            guard attributes[.type] as? FileAttributeType == .typeRegular else { continue }
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0

            let digest = try fileDigest(fileURL)
            hasher.update(Data(relativePath.utf8))
            hasher.update([0x00])
            hasher.update(Data(String(size).utf8))
            hasher.update([0x00])
            hasher.update(digest)
            hasher.update([0x0a])
        }
        return SHA256.hexString(hasher.finalize())
    }

    /// 分块（1MB）计算单文件 SHA-256，避免把 22MB 的 `tigress.extended.dict.yaml` 整个读进内存。
    private static func fileDigest(_ url: URL) throws -> [UInt8] {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw DeploymentStampError.unreadableFile(url, underlying: error)
        }
        defer { try? handle.close() }

        var hasher = SHA256()
        do {
            while let chunk = try handle.read(upToCount: fileDigestChunkSize), !chunk.isEmpty {
                hasher.update(chunk)
            }
        } catch {
            throw DeploymentStampError.unreadableFile(url, underlying: error)
        }
        return hasher.finalize()
    }

    private static let fileDigestChunkSize = 1 << 20

    // MARK: - JSON 编解码

    /// 版本戳的 JSON 编码（ISO 8601 时间，便于人工排查）。
    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    /// 从 JSON 还原。注意 ISO 8601 编码会丢掉亚秒精度。
    public init(jsonData: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self = try decoder.decode(DeploymentStamp.self, from: jsonData)
    }
}

/// 计算共享数据指纹时的错误。
public enum DeploymentStampError: Error, CustomStringConvertible {
    case sharedDataDirectoryMissing(URL)
    case sharedDataDirectoryNotDirectory(URL)
    case unreadableFile(URL, underlying: Error)

    public var description: String {
        switch self {
        case let .sharedDataDirectoryMissing(url):
            return "共享数据目录不存在：\(url.path)"
        case let .sharedDataDirectoryNotDirectory(url):
            return "共享数据路径不是目录：\(url.path)"
        case let .unreadableFile(url, underlying):
            return "读取共享数据文件失败：\(url.path)（\(underlying)）"
        }
    }
}
