// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import UIKit
import XCTest

/// 键盘预览页的端到端 UI 测试。
///
/// 为什么测预览页而不是系统键盘：键盘扩展要用户在系统设置里手动启用、还要跨
/// 进程驱动，CI 上不可靠；预览页嵌入的是**同一套** `KeyboardView` /
/// `CandidateBarView` / `InputController`（见 `ios/MyTrime/KeyboardPreviewView.swift`），
/// 因此这里验证的正是扩展里那份输入链路。
///
/// 前提：模拟器已部署（`deploy.status` 变成“已就绪”），最长等 600s。
/// XCUIApplication / XCUIElement 在 Xcode 16+ 是 `@MainActor`：测试方法与辅助
/// 函数显式标 `@MainActor`（与 Xcode 模板一致），`setUpWithError` 保持非隔离。
final class KeyboardPreviewUITests: XCTestCase {

    private static let deploymentTimeout: TimeInterval = 600

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - 用例

    /// 中文：点 n-i-h-a-o → 出现候选 → 空格上屏“你好”。
    @MainActor
    func testTypeNihaoProducesNihao() throws {
        let app = launchApp()
        waitForDeployment(app)
        openKeyboardPreview(app)
        attachScreenshot(app, name: "01-preview-light")

        for identifier in ["key.n", "key.i", "key.h", "key.a", "key.o"] {
            tapKey(app, identifier)
        }

        let firstCandidate = element(app, "candidate.0")
        XCTAssertTrue(firstCandidate.waitForExistence(timeout: 15),
                      "输入 nihao 后没有出现候选：\n\(app.debugDescription)")
        attachScreenshot(app, name: "02-nihao-candidates")

        tapKey(app, "key.space")

        let value = textFieldValue(app)
        XCTAssertTrue(value.contains("你好"), "空格应上屏“你好”，实际文本：\(value)")
        attachScreenshot(app, name: "03-nihao-committed")

        // 浅色模式读回：页面空白区应接近白色（与深色用例互为对照）。
        let light = try XCTUnwrap(luminance(of: app.screenshot(), x: 0.5, y: 0.5))
        XCTAssertGreaterThan(light, 0.8, "浅色模式下页面背景应为浅色，亮度 \(light)")
    }

    /// 英文（Shift 一次性大写）与数字布局。
    /// 深色模式：启动参数强制深色，输入 nihao 后截图，并对像素做亮度断言。
    @MainActor
    func testDarkModeRendersDarkPalette() throws {
        let app = launchApp(extraArguments: ["-MyTrimeUITestDarkMode"])
        waitForDeployment(app)
        openKeyboardPreview(app)

        for identifier in ["key.n", "key.i", "key.h", "key.a", "key.o"] {
            tapKey(app, identifier)
        }
        XCTAssertTrue(element(app, "candidate.0").waitForExistence(timeout: 15))

        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "04-preview-dark"
        attachment.lifetime = .keepAlways
        add(attachment)

        let page = try XCTUnwrap(luminance(of: screenshot, x: 0.5, y: 0.5))
        XCTAssertLessThan(page, 0.2, "深色模式下页面背景应为深色，亮度 \(page)")
    }

    @MainActor
    func testEnglishAndNumberLayouts() throws {
        let app = launchApp()
        waitForDeployment(app)
        openKeyboardPreview(app)

        tapKey(app, "key.layout.english")
        tapKey(app, "key.shift")
        tapKey(app, "key.h")
        tapKey(app, "key.i")
        attachScreenshot(app, name: "05-english-shift")

        var value = textFieldValue(app)
        XCTAssertTrue(value.contains("Hi"), "Shift + h + i 应输出“Hi”，实际：\(value)")

        tapKey(app, "key.layout.number")
        tapKey(app, "key.1")
        tapKey(app, "key.2")
        attachScreenshot(app, name: "06-number-layout")

        value = textFieldValue(app)
        XCTAssertTrue(value.contains("12"), "数字布局应输出“12”，实际：\(value)")
    }

    // MARK: - 辅助

    @MainActor
    private func launchApp(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchArguments += extraArguments
        app.launch()
        return app
    }

    /// 等部署就绪：`deploy.status` 的 label 含“已就绪”。
    @MainActor
    private func waitForDeployment(_ app: XCUIApplication) {
        let status = app.staticTexts["deploy.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 60), "主页找不到部署状态行")
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "已就绪"),
            object: status
        )
        let result = XCTWaiter().wait(for: [ready], timeout: Self.deploymentTimeout)
        XCTAssertEqual(result, .completed,
                       "部署未在 \(Int(Self.deploymentTimeout))s 内就绪，当前状态：\(status.label)")
    }

    @MainActor
    private func openKeyboardPreview(_ app: XCUIApplication) {
        let entry = element(app, "nav.keyboardPreview")
        XCTAssertTrue(entry.waitForExistence(timeout: 30), "主页找不到“键盘预览”入口")
        entry.tap()
        let field = app.textFields["preview.textField"]
        XCTAssertTrue(field.waitForExistence(timeout: 30), "预览页没有文本框")
    }

    /// 按标识符取元素。
    ///
    /// 用 `firstMatch`：SwiftUI / UIKit 都可能让容器和子视图同时带上同一个标识符，
    /// 直接下标取元素遇到多个匹配时 `tap()` 会报“Multiple matching elements”。
    @MainActor
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func tapKey(_ app: XCUIApplication, _ identifier: String) {
        let key = element(app, identifier)
        XCTAssertTrue(key.waitForExistence(timeout: 15),
                      "找不到按键 \(identifier)：\n\(app.debugDescription)")
        key.tap()
    }

    @MainActor
    private func textFieldValue(_ app: XCUIApplication) -> String {
        let field = app.textFields["preview.textField"]
        if let value = field.value as? String {
            return value
        }
        return ""
    }

    /// 截图上相对坐标 (x, y)（左上为原点，0…1）处像素的亮度（0 黑 … 1 白）。
    @MainActor
    private func luminance(of screenshot: XCUIScreenshot, x: CGFloat, y: CGFloat) -> CGFloat? {
        guard let image = screenshot.image.cgImage else { return nil }
        let px = min(image.width - 1, max(0, Int(CGFloat(image.width) * x)))
        let py = min(image.height - 1, max(0, Int(CGFloat(image.height) * y)))
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = pixel.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1,
                                          bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            // CoreGraphics 原点在左下：平移整张图，让目标像素落在 (0, 0)。
            context.draw(image, in: CGRect(x: -px, y: py - image.height + 1,
                                           width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        let r = CGFloat(pixel[0]), g = CGFloat(pixel[1]), b = CGFloat(pixel[2])
        return (0.299 * r + 0.587 * g + 0.114 * b) / 255
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
