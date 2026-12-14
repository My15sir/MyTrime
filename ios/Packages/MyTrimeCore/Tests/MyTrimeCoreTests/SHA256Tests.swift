// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

/// SHA-256 的 NIST 测试向量（FIPS 180-4 / NIST CAVP 示例）。
final class SHA256Tests: XCTestCase {

    func testEmptyMessage() {
        XCTAssertEqual(
            SHA256.hexDigest(Data()),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
    }

    func testABCMessage() {
        XCTAssertEqual(
            SHA256.hexDigest(Data("abc".utf8)),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    /// 448 位（56 字节）消息：正好落在“需要额外补一整块”的边界上。
    func test448BitMessage() {
        let message = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
        XCTAssertEqual(message.utf8.count, 56)
        XCTAssertEqual(
            SHA256.hexDigest(Data(message.utf8)),
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        )
    }

    /// 分块喂入（含跨 64 字节边界的不规则切片）必须与一次性哈希一致。
    func testStreamingMatchesOneShot() {
        let payload = Data((0..<1000).map { UInt8($0 % 251) })
        let expected = SHA256.hexDigest(payload)

        var hasher = SHA256()
        var offset = 0
        var chunkSize = 1
        while offset < payload.count {
            let end = Swift.min(offset + chunkSize, payload.count)
            hasher.update(payload.subdata(in: offset..<end))
            offset = end
            chunkSize = chunkSize % 97 + 1
        }
        XCTAssertEqual(SHA256.hexString(hasher.finalize()), expected)
    }

    /// 一百万个 'a' 的官方向量，顺带覆盖多块路径。
    func testMillionA() {
        let payload = Data(repeating: UInt8(ascii: "a"), count: 1_000_000)
        XCTAssertEqual(
            SHA256.hexDigest(payload),
            "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"
        )
    }
}
