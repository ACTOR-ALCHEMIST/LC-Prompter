#if os(macOS)
import ScreenCaptureKit
import ImageIO
import UniformTypeIdentifiers

nonisolated enum Screenshot {
    @concurrent
    static func jpeg(displayID: CGDirectDisplayID) async throws -> Data {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw PromptError("目标屏幕已断开，请把鼠标移到题目所在屏幕后重试。")
        }
        let ownApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
        filter.includeMenuBar = true
        let rect = filter.contentRect
        guard rect.width > 0, rect.height > 0 else { throw PromptError("无法读取屏幕尺寸，请重试。") }
        let scale = min(CGFloat(filter.pointPixelScale), 2560 / max(rect.width, rect.height))
        let config = SCStreamConfiguration()
        config.width = max(1, Int((rect.width * scale).rounded()))
        config.height = max(1, Int((rect.height * scale).rounded()))
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PromptError("截图编码失败，请重试。")
        }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw PromptError("截图编码失败，请重试。") }
        return data as Data
    }
}
#endif
