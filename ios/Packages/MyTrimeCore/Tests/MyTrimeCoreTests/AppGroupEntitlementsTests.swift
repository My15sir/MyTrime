// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class AppGroupEntitlementsTests: XCTestCase {

    /// ad-hoc / codesign 写入可执行文件的 entitlements（真实格式，含 DOCTYPE 与制表符缩进）。
    private let codesignEntitlementsXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
    \t<key>application-identifier</key>
    \t<string>BXXASHN5CG.com.my15sir.mytrime.BXXASHN5CG</string>
    \t<key>com.apple.security.application-groups</key>
    \t<array>
    \t\t<string>group.com.my15sir.mytrime.BXXASHN5CG</string>
    \t</array>
    \t<key>get-task-allow</key>
    \t<true/>
    </dict>
    </plist>
    """

    /// Sideloadly 重签名后的 mobileprovision 内嵌 plist（Entitlements 子字典）。
    private let mobileProvisionXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
    \t<key>AppIDName</key>
    \t<string>MyTrime</string>
    \t<key>ApplicationIdentifierPrefix</key>
    \t<array>
    \t\t<string>BXXASHN5CG</string>
    \t</array>
    \t<key>Entitlements</key>
    \t<dict>
    \t\t<key>application-identifier</key>
    \t\t<string>BXXASHN5CG.com.my15sir.mytrime.BXXASHN5CG</string>
    \t\t<key>com.apple.security.application-groups</key>
    \t\t<array>
    \t\t\t<string>group.com.my15sir.mytrime.BXXASHN5CG</string>
    \t\t</array>
    \t\t<key>get-task-allow</key>
    \t\t<true/>
    \t</dict>
    \t<key>TeamIdentifier</key>
    \t<array>
    \t\t<string>BXXASHN5CG</string>
    \t</array>
    </dict>
    </plist>
    """

    /// 模拟 Mach-O / CMS 二进制垃圾（含 0x00、0xFF 等非法 XML 字节）。
    private let binaryGarbage = Data([
        0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00, 0x00, 0x01, 0xFF, 0xFF, 0x00, 0x7F,
        0xFA, 0xCE, 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00,
    ])

    // MARK: - applicationGroups(fromSignedData:)

    func testApplicationGroupsFromCodesignEntitlementsInBinary() {
        var data = Data()
        data.append(binaryGarbage)
        data.append(Data(codesignEntitlementsXML.utf8))
        data.append(binaryGarbage)

        XCTAssertEqual(
            AppGroupEntitlements.applicationGroups(fromSignedData: data),
            ["group.com.my15sir.mytrime.BXXASHN5CG"]
        )
    }

    func testApplicationGroupsFromMobileProvisionInCMSBinary() {
        var data = Data()
        data.append(Data(repeating: 0x30, count: 512))
        data.append(binaryGarbage)
        data.append(Data(mobileProvisionXML.utf8))
        data.append(Data(repeating: 0xA3, count: 256))

        XCTAssertEqual(
            AppGroupEntitlements.applicationGroups(fromSignedData: data),
            ["group.com.my15sir.mytrime.BXXASHN5CG"]
        )
    }

    func testApplicationGroupsAcceptsPlistWithoutXMLDeclaration() {
        let fragment = codesignEntitlementsXML
            .components(separatedBy: "\n")
            .dropFirst(2)
            .joined(separator: "\n")
        XCTAssertTrue(fragment.hasPrefix("<plist"))

        var data = Data()
        data.append(binaryGarbage)
        data.append(Data(fragment.utf8))
        data.append(binaryGarbage)

        XCTAssertEqual(
            AppGroupEntitlements.applicationGroups(fromSignedData: data),
            ["group.com.my15sir.mytrime.BXXASHN5CG"]
        )
    }

    func testApplicationGroupsRandomBytesReturnsEmpty() {
        XCTAssertEqual(AppGroupEntitlements.applicationGroups(fromSignedData: Data()), [])
        XCTAssertEqual(AppGroupEntitlements.applicationGroups(fromSignedData: binaryGarbage), [])
        // 随机字节里带一个孤立的 `<?xml` 也不能崩溃。
        var noisy = binaryGarbage
        noisy.append(Data("<?xml not a plist".utf8))
        noisy.append(binaryGarbage)
        XCTAssertEqual(AppGroupEntitlements.applicationGroups(fromSignedData: noisy), [])
        // 截断的 plist（没有 </plist>）与畸形 XML 都只返回空。
        var truncated = Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict>".utf8)
        truncated.append(binaryGarbage)
        XCTAssertEqual(AppGroupEntitlements.applicationGroups(fromSignedData: truncated), [])
        let malformed = Data("<plist version=\"1.0\"><dict><key>x</key></plist>".utf8)
        XCTAssertEqual(AppGroupEntitlements.applicationGroups(fromSignedData: malformed), [])
    }

    func testApplicationGroupsDeduplicatesPreservingOrder() {
        let second = mobileProvisionXML.replacingOccurrences(
            of: "group.com.my15sir.mytrime.BXXASHN5CG",
            with: "group.TEAM.second"
        )
        var data = Data()
        data.append(Data(mobileProvisionXML.utf8))
        data.append(binaryGarbage)
        data.append(Data(codesignEntitlementsXML.utf8))
        data.append(binaryGarbage)
        data.append(Data(second.utf8))

        XCTAssertEqual(
            AppGroupEntitlements.applicationGroups(fromSignedData: data),
            [
                "group.com.my15sir.mytrime.BXXASHN5CG",
                "group.TEAM.second",
            ]
        )
    }

    func testApplicationGroupsHandlesDataSlice() {
        // 运行时只取可执行文件末尾 1MB，传入的是 Data 切片（非零 startIndex）。
        var data = Data(repeating: 0x11, count: 4096)
        data.append(Data(codesignEntitlementsXML.utf8))
        let tail = data.suffix(1024)
        XCTAssertEqual(
            AppGroupEntitlements.applicationGroups(fromSignedData: tail),
            ["group.com.my15sir.mytrime.BXXASHN5CG"]
        )
    }

    // MARK: - derivedGroupCandidates(appBundleIdentifier:)

    func testDerivedGroupCandidatesFromAppBundleIdentifier() {
        XCTAssertEqual(
            AppGroupEntitlements.derivedGroupCandidates(
                appBundleIdentifier: "com.my15sir.mytrime.BXXASHN5CG"
            ),
            ["group.com.my15sir.mytrime.BXXASHN5CG"]
        )
    }

    func testDerivedGroupCandidatesStripsKeyboardSuffix() {
        XCTAssertEqual(
            AppGroupEntitlements.derivedGroupCandidates(
                appBundleIdentifier: "com.my15sir.mytrime.BXXASHN5CG.keyboard"
            ),
            ["group.com.my15sir.mytrime.BXXASHN5CG"]
        )
        XCTAssertEqual(
            AppGroupEntitlements.derivedGroupCandidates(appBundleIdentifier: "com.my15sir.mytrime.keyboard"),
            AppGroupEntitlements.derivedGroupCandidates(appBundleIdentifier: "com.my15sir.mytrime")
        )
    }

    func testDerivedGroupCandidatesEmptyInput() {
        XCTAssertEqual(AppGroupEntitlements.derivedGroupCandidates(appBundleIdentifier: ""), [])
        XCTAssertEqual(AppGroupEntitlements.derivedGroupCandidates(appBundleIdentifier: ".keyboard"), [])
    }
}
