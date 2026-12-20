// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@testable import MyTrimeCore

final class DiagnosticsReportTests: XCTestCase {

    private let app = "com.my15sir.mytrime"
    private let keyboard = KeyboardExtensionDescriptor(
        bundleIdentifier: "com.my15sir.mytrime.keyboard",
        extensionPointIdentifier: "com.apple.keyboard-service"
    )

    // MARK: - 前缀校验

    func testExtensionMatchesApp() {
        XCTAssertTrue(DiagnosticsReport.extensionMatchesApp(
            appBundleIdentifier: app,
            extensionBundleIdentifier: "com.my15sir.mytrime.keyboard"))
        XCTAssertFalse(DiagnosticsReport.extensionMatchesApp(
            appBundleIdentifier: app,
            extensionBundleIdentifier: "com.other.mytrime.keyboard"))
        XCTAssertFalse(DiagnosticsReport.extensionMatchesApp(
            appBundleIdentifier: app,
            extensionBundleIdentifier: app),
            "扩展 ID 不能与主 App 完全相同")
        XCTAssertFalse(DiagnosticsReport.extensionMatchesApp(
            appBundleIdentifier: app,
            extensionBundleIdentifier: "com.my15sir.mytrimekeyboard"),
            "必须按 `.<suffix>` 挂在主 App 之下")
        XCTAssertFalse(DiagnosticsReport.extensionMatchesApp(
            appBundleIdentifier: "", extensionBundleIdentifier: "a.b"))
    }

    func testMismatchedExtensionsAreReported() {
        let mismatched = KeyboardExtensionDescriptor(
            bundleIdentifier: "com.repacked.keyboard",
            extensionPointIdentifier: "com.apple.keyboard-service"
        )
        let report = DiagnosticsReport(appBundleIdentifier: app,
                                       keyboardExtensions: [keyboard, mismatched])
        XCTAssertEqual(report.mismatchedExtensionIdentifiers, ["com.repacked.keyboard"])
        XCTAssertTrue(report.hasKeyboardExtension)
    }

    func testMissingExtensionIsNotAKeyboard() {
        let report = DiagnosticsReport(appBundleIdentifier: app, keyboardExtensions: [])
        XCTAssertFalse(report.hasKeyboardExtension)
        XCTAssertTrue(report.mismatchedExtensionIdentifiers.isEmpty)
    }

    // MARK: - 文本格式化

    func testFormattedTextHealthyCase() {
        let report = DiagnosticsReport(
            appBundleIdentifier: app,
            keyboardExtensions: [keyboard],
            appGroupIdentifier: "group.com.my15sir.mytrime",
            appGroupWritable: true,
            altAppGroups: []
        )
        let text = report.formattedText()
        XCTAssertTrue(text.contains("主 App Bundle ID：\(app)"))
        XCTAssertTrue(text.contains("com.my15sir.mytrime.keyboard（com.apple.keyboard-service）"))
        XCTAssertTrue(text.contains("扩展 ID 校验：通过"))
        XCTAssertTrue(text.contains("group.com.my15sir.mytrime（容器可写）"))
        XCTAssertTrue(text.contains("ALTAppGroups：无"))
        XCTAssertFalse(text.contains(DiagnosticsReport.missingExtensionMessage))
        XCTAssertFalse(text.contains(DiagnosticsReport.bundleIdentifierMismatchMessage))
    }

    func testFormattedTextMissingExtension() {
        let report = DiagnosticsReport(appBundleIdentifier: app, keyboardExtensions: [])
        let text = report.formattedText()
        XCTAssertTrue(text.contains(DiagnosticsReport.missingExtensionMessage))
        XCTAssertTrue(text.contains("扩展 ID 校验：无扩展可校验"))
        XCTAssertTrue(text.contains("App Group：未解析到可用容器"))
    }

    func testFormattedTextMismatchedAndUnwritable() {
        let mismatched = KeyboardExtensionDescriptor(
            bundleIdentifier: "com.repacked.keyboard",
            extensionPointIdentifier: "com.apple.keyboard-service"
        )
        let report = DiagnosticsReport(
            appBundleIdentifier: app,
            keyboardExtensions: [mismatched],
            appGroupIdentifier: "group.com.other.mytrime",
            appGroupWritable: false,
            altAppGroups: ["group.com.other.mytrime"]
        )
        let text = report.formattedText()
        XCTAssertTrue(text.contains(DiagnosticsReport.bundleIdentifierMismatchMessage))
        XCTAssertTrue(text.contains("com.repacked.keyboard"))
        XCTAssertTrue(text.contains("容器不可写"))
        XCTAssertTrue(text.contains("ALTAppGroups：group.com.other.mytrime"))
    }

    func testFormattedTextUnknownWritability() {
        let report = DiagnosticsReport(appBundleIdentifier: app,
                                       keyboardExtensions: [keyboard],
                                       appGroupIdentifier: "group.com.my15sir.mytrime",
                                       appGroupWritable: nil)
        XCTAssertTrue(report.formattedText().contains("容器未探测"))
    }

    // MARK: - P7：签名中的 App Group 与尝试过的候选

    func testFormattedTextShowsEntitlementGroupsAndTriedCandidates() {
        let report = DiagnosticsReport(
            appBundleIdentifier: "com.my15sir.mytrime.BXXASHN5CG",
            keyboardExtensions: [keyboard],
            appGroupIdentifier: nil,
            appGroupWritable: nil,
            altAppGroups: [],
            entitlementGroups: ["group.com.my15sir.mytrime.BXXASHN5CG"],
            triedCandidates: [
                "group.com.my15sir.mytrime.BXXASHN5CG",
                "group.com.my15sir.mytrime",
            ]
        )
        let text = report.formattedText()
        XCTAssertTrue(text.contains("签名中的 App Group：group.com.my15sir.mytrime.BXXASHN5CG"))
        XCTAssertTrue(text.contains(
            "尝试过的候选：group.com.my15sir.mytrime.BXXASHN5CG, group.com.my15sir.mytrime"
        ))
    }

    func testFormattedTextShowsNoneForEmptyEntitlementGroupsAndCandidates() {
        let report = DiagnosticsReport(appBundleIdentifier: app, keyboardExtensions: [keyboard])
        let text = report.formattedText()
        XCTAssertTrue(text.contains("签名中的 App Group：无"))
        XCTAssertTrue(text.contains("尝试过的候选：无"))
    }

    // MARK: - P8：预编译词库

    func testFormattedTextShowsPrebuiltFileCount() {
        let report = DiagnosticsReport(appBundleIdentifier: app,
                                       keyboardExtensions: [keyboard],
                                       prebuiltDataFileCount: 12)
        XCTAssertTrue(report.formattedText().contains("预编译词库：12 个文件"))
    }

    func testFormattedTextShowsPrebuiltMissing() {
        let report = DiagnosticsReport(appBundleIdentifier: app, keyboardExtensions: [keyboard])
        XCTAssertTrue(report.formattedText().contains("预编译词库：缺失"))
    }
}
