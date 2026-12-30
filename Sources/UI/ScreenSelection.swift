import AppKit
import ScreenCaptureKit

@MainActor
struct ScreenSelection {
    let alert = NSAlert()
    let menu = NSPopUpButton(frame: CGRect(x: 0, y: 38, width: 340, height: 28))
    let region = NSTextField(frame: CGRect(x: 0, y: 0, width: 340, height: 26))

    init(labels: [String]) {
        alert.messageText = "Share one screenshot with Compass?"
        alert.informativeText = "Choose a target. For a display, optionally enter a region in points from its top left."
        alert.addButton(withTitle: "Capture")
        alert.addButton(withTitle: "Cancel")
        menu.addItem(withTitle: "Select a target…")
        for (index, label) in labels.enumerated() {
            menu.addItem(withTitle: "\(index + 1). \(label)")
        }
        region.placeholderString = "Optional display region: x, y, width, height"
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 340, height: 70))
        view.addSubview(menu)
        view.addSubview(region)
        alert.accessoryView = view
    }

    func selection(displays: [CGSize]) throws -> (Int, CGRect?) {
        let index = menu.indexOfSelectedItem - 1
        guard index >= 0 else { throw ToolError.cancelled }
        if region.stringValue.isEmpty { return (index, nil) }
        guard displays.indices.contains(index),
              let rect = ScreenshotTool.region(region.stringValue, within: CGRect(origin: .zero, size: displays[index]))
        else { throw ToolError.invalidArguments("Invalid display region.") }
        return (index, rect)
    }

    static func capture() async throws -> VisualInput {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        let displays = content.displays
        let windows = content.windows.filter { $0.windowLayer == 0 && $0.owningApplication?.processID != getpid() }
        let labels = displays.map { "Display \($0.displayID) · \($0.width) × \($0.height)" }
            + windows.map { "\($0.owningApplication?.applicationName ?? "Window") · \($0.title ?? "")" }
        let picker = ScreenSelection(labels: labels)
        guard picker.alert.runModal() == .alertFirstButtonReturn else { throw ToolError.cancelled }
        let (index, rect) = try picker.selection(displays: displays.map(\.frame.size))
        let filter = index < displays.count
            ? SCContentFilter(display: displays[index], excludingWindows: [])
            : SCContentFilter(desktopIndependentWindow: windows[index - displays.count])
        let config = configuration(bounds: filter.contentRect, rect: rect)
        try Task.checkCancellation()
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return try VisualInput(image)
    }

    static func configuration(bounds: CGRect, rect: CGRect?) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let source = rect ?? bounds
        if let rect { config.sourceRect = rect }
        let scale = min(2, 1280 / max(source.width, source.height))
        config.width = max(1, Int(source.width * scale))
        config.height = max(1, Int(source.height * scale))
        config.showsCursor = false
        return config
    }
}
