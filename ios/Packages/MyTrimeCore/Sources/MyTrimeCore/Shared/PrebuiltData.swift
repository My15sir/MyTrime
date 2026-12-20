// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 构建期预编译词库目录（`RimeShared/build`）的统计信息。
public struct PrebuiltDataInfo: Equatable, Sendable {

    /// 目录下普通文件总数。
    public let fileCount: Int

    /// 目录下普通文件总字节数。
    public let totalBytes: Int64

    /// 是否存在 `build/default.yaml`（librime 加载 schema_list 的入口）。
    public let hasDefaultYaml: Bool

    public init(fileCount: Int, totalBytes: Int64, hasDefaultYaml: Bool) {
        self.fileCount = fileCount
        self.totalBytes = totalBytes
        self.hasDefaultYaml = hasDefaultYaml
    }

    /// 扫描预编译词库目录；目录不存在或不可枚举时返回 nil。
    public static func inspect(buildDir: URL, fileManager: FileManager = .default) -> PrebuiltDataInfo? {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: buildDir.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return nil
        }
        guard let enumerator = fileManager.enumerator(
            at: buildDir,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: []
        ) else {
            return nil
        }

        let defaultYamlPath = buildDir.appendingPathComponent("default.yaml").standardizedFileURL.path
        var fileCount = 0
        var totalBytes: Int64 = 0
        var hasDefaultYaml = false

        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            fileCount += 1
            totalBytes += Int64(values?.fileSize ?? 0)
            if url.standardizedFileURL.path == defaultYamlPath {
                hasDefaultYaml = true
            }
        }

        return PrebuiltDataInfo(fileCount: fileCount,
                                totalBytes: totalBytes,
                                hasDefaultYaml: hasDefaultYaml)
    }
}
