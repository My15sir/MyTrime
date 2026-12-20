// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 纯 Swift 的 SHA-256（FIPS 180-4）。
///
/// 不依赖 CryptoKit / CommonCrypto：`MyTrimeCore` 必须能在 Linux 上用
/// `swift test` 跑通（CryptoKit 只有 Apple 平台实现，Linux 上需要
/// swift-crypto 包），而数据指纹只用于判断“共享数据有没有变”，
/// 不涉及任何安全边界，自带实现足够且零依赖。
///
/// 用法：
/// ```swift
/// var hasher = SHA256()
/// hasher.update(chunk)          // 可分块多次调用
/// let digest = hasher.finalize() // 32 字节
/// ```
///
/// 分块读取大文件（本仓库 `tigress.extended.dict.yaml` 有 22MB）时不会一次性读入内存：
/// 内部只在跨块边界上缓存不足 64 字节的尾巴。
public struct SHA256 {

    /// 摘要长度（字节）。
    public static let digestLength = 32

    /// 每块字节数。
    private static let blockLength = 64

    /// FIPS 180-4 的 64 个轮常量。
    private static let roundConstants: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5,
        0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
        0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
        0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
        0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
        0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
        0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
        0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
        0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    private var state: [UInt32] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ]

    /// 尚未凑满一块的尾部字节（0...63）。
    private var pending: [UInt8] = []
    private var totalBytes: UInt64 = 0
    /// 消息调度表，作为存储属性复用，避免每块都分配一次。
    private var schedule = [UInt32](repeating: 0, count: 64)

    public init() {}

    // MARK: - 输入

    public mutating func update(_ data: Data) {
        data.withUnsafeBytes { raw in
            update(raw)
        }
    }

    public mutating func update(_ bytes: [UInt8]) {
        bytes.withUnsafeBytes { raw in
            update(raw)
        }
    }

    public mutating func update(_ raw: UnsafeRawBufferPointer) {
        guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self),
              raw.count > 0
        else {
            return
        }
        totalBytes &+= UInt64(raw.count)

        var offset = 0
        if !pending.isEmpty {
            let take = Swift.min(SHA256.blockLength - pending.count, raw.count)
            pending.append(contentsOf: UnsafeRawBufferPointer(start: base, count: take))
            offset = take
            if pending.count == SHA256.blockLength {
                pending.withUnsafeBufferPointer { buffer in
                    if let start = buffer.baseAddress {
                        processBlock(start)
                    }
                }
                pending.removeAll(keepingCapacity: true)
            }
        }
        while raw.count - offset >= SHA256.blockLength {
            processBlock(base + offset)
            offset += SHA256.blockLength
        }
        if offset < raw.count {
            pending.append(contentsOf: UnsafeRawBufferPointer(start: base + offset,
                                                              count: raw.count - offset))
        }
    }

    // MARK: - 输出

    /// 追加填充并返回 32 字节摘要。调用后该实例不应再被使用。
    public mutating func finalize() -> [UInt8] {
        let bitLength = totalBytes &* 8
        // 剩余字节数决定补几个零：rem + 1 + zeros ≡ 56 (mod 64)
        let remainder = Int(totalBytes % UInt64(SHA256.blockLength))
        let zeros = remainder < 56 ? 55 - remainder : 119 - remainder

        var padding: [UInt8] = []
        padding.reserveCapacity(zeros + 9)
        padding.append(0x80)
        padding.append(contentsOf: [UInt8](repeating: 0, count: zeros))
        for shift in stride(from: 56, through: 0, by: -8) {
            padding.append(UInt8(truncatingIfNeeded: bitLength >> UInt64(shift)))
        }
        update(padding)

        var digest: [UInt8] = []
        digest.reserveCapacity(SHA256.digestLength)
        for word in state {
            digest.append(UInt8(truncatingIfNeeded: word >> 24))
            digest.append(UInt8(truncatingIfNeeded: word >> 16))
            digest.append(UInt8(truncatingIfNeeded: word >> 8))
            digest.append(UInt8(truncatingIfNeeded: word))
        }
        return digest
    }

    // MARK: - 便捷入口

    public static func hash(_ data: Data) -> [UInt8] {
        var hasher = SHA256()
        hasher.update(data)
        return hasher.finalize()
    }

    public static func hexDigest(_ data: Data) -> String {
        hexString(hash(data))
    }

    public static func hexString(_ digest: [UInt8]) -> String {
        let digits: [Character] = Array("0123456789abcdef")
        var result = ""
        result.reserveCapacity(digest.count * 2)
        for byte in digest {
            result.append(digits[Int(byte >> 4)])
            result.append(digits[Int(byte & 0x0f)])
        }
        return result
    }

    // MARK: - 压缩函数

    private static func rotateRight(_ value: UInt32, _ count: UInt32) -> UInt32 {
        (value >> count) | (value << (32 - count))
    }

    /// 处理恰好 64 字节的一块。
    private mutating func processBlock(_ block: UnsafePointer<UInt8>) {
        for index in 0..<16 {
            let offset = index * 4
            schedule[index] = UInt32(block[offset]) << 24
                | UInt32(block[offset + 1]) << 16
                | UInt32(block[offset + 2]) << 8
                | UInt32(block[offset + 3])
        }
        for index in 16..<64 {
            let s0 = SHA256.rotateRight(schedule[index - 15], 7)
                ^ SHA256.rotateRight(schedule[index - 15], 18)
                ^ (schedule[index - 15] >> 3)
            let s1 = SHA256.rotateRight(schedule[index - 2], 17)
                ^ SHA256.rotateRight(schedule[index - 2], 19)
                ^ (schedule[index - 2] >> 10)
            schedule[index] = schedule[index - 16] &+ s0 &+ schedule[index - 7] &+ s1
        }

        var a = state[0], b = state[1], c = state[2], d = state[3]
        var e = state[4], f = state[5], g = state[6], h = state[7]

        for index in 0..<64 {
            let s1 = SHA256.rotateRight(e, 6) ^ SHA256.rotateRight(e, 11) ^ SHA256.rotateRight(e, 25)
            let choice = (e & f) ^ (~e & g)
            let temp1 = h &+ s1 &+ choice &+ SHA256.roundConstants[index] &+ schedule[index]
            let s0 = SHA256.rotateRight(a, 2) ^ SHA256.rotateRight(a, 13) ^ SHA256.rotateRight(a, 22)
            let majority = (a & b) ^ (a & c) ^ (b & c)
            let temp2 = s0 &+ majority

            h = g
            g = f
            f = e
            e = d &+ temp1
            d = c
            c = b
            b = a
            a = temp1 &+ temp2
        }

        state[0] = state[0] &+ a
        state[1] = state[1] &+ b
        state[2] = state[2] &+ c
        state[3] = state[3] &+ d
        state[4] = state[4] &+ e
        state[5] = state[5] &+ f
        state[6] = state[6] &+ g
        state[7] = state[7] &+ h
    }
}
