import AppKit
import SwiftUI

/// A separate nonactivating panel. Only System Settings can change the permission.
@MainActor
final class ScreenPermissionGuide {
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
    private let appURL: URL
    private let check: () -> Bool
    private var panel: NSPanel?
    private var tracking: Task<Void, Never>?
    private var completion: ((Bool) -> Void)?

    init(appURL: URL = Bundle.main.bundleURL, check: @escaping () -> Bool = { CGPreflightScreenCaptureAccess() }) {
        self.appURL = appURL
        self.check = check
    }

    func show(completion: @escaping (Bool) -> Void) {
        dismiss()
        self.completion = completion
        let opened = NSWorkspace.shared.open(Self.settingsURL)
        let view = PermissionStrip(appURL: appURL, opened: opened,
                                   close: { [weak self] in self?.finish(false) },
                                   recheck: { [weak self] in
            guard let self, self.check() else { return false }
            self.finish(true)
            return true
        })
        let content = NSHostingView(rootView: view)
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        window.contentView = content
        window.title = "ScreenRecall 录屏授权指引"
        panel = window

        // Only follow the settings window while the user is on this step. There is
        // no permission polling in ordinary use and no Accessibility requirement.
        tracking = Task { [weak self, weak window] in
            var foundSettings = false
            for tick in 0..<240 {
                guard let self, let window, !Task.isCancelled else { return }
                if tick % 4 == 0 && self.check() { self.finish(true); return }
                let app = NSWorkspace.shared.frontmostApplication
                let isSettings = app?.bundleIdentifier == "com.apple.systempreferences"
                let anchor = isSettings ? app.flatMap { Self.settingsFrame(pid: $0.processIdentifier) } : nil
                if foundSettings && !isSettings && app?.processIdentifier != ProcessInfo.processInfo.processIdentifier &&
                    app?.bundleIdentifier != "com.apple.SecurityAgent" && app?.bundleIdentifier != "com.apple.LocalAuthentication.UIAgent" {
                    self.finish(self.check())
                    return
                }
                if anchor != nil { foundSettings = true }
                if anchor != nil || !opened || tick >= 6 {
                    let screen = anchor.flatMap { rect in NSScreen.screens.first { $0.frame.contains(NSPoint(x: rect.midX, y: rect.midY)) } } ?? NSScreen.main
                    if let visible = screen?.visibleFrame {
                        let origin = Self.origin(size: window.frame.size, anchor: anchor, visible: visible)
                        if window.frame.origin != origin { window.setFrameOrigin(origin) }
                        if !window.isVisible { window.orderFrontRegardless() }
                    }
                }
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            }
            self?.finish(false)
        }
    }

    func dismiss() {
        tracking?.cancel()
        tracking = nil
        panel?.orderOut(nil)
        panel = nil
        completion = nil
    }

    private func finish(_ granted: Bool) {
        let callback = completion
        dismiss()
        callback?(granted)
    }

    private static func settingsFrame(pid: pid_t) -> NSRect? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]], let desktopTop = NSScreen.screens.first?.frame.maxY else { return nil }
        for item in windows where item[kCGWindowOwnerPID as String] as? pid_t == pid &&
                                  item[kCGWindowLayer as String] as? Int == 0 {
            guard let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 400, rect.height > 300 else { continue }
            return NSRect(x: rect.minX, y: desktopTop - rect.maxY, width: rect.width, height: rect.height)
        }
        return nil
    }

    static func origin(size: NSSize, anchor: NSRect?, visible: NSRect) -> NSPoint {
        let area = visible.insetBy(dx: 10, dy: 10)
        var x = (anchor ?? area).midX - size.width / 2
        var y = area.minY
        if let anchor {
            let below = anchor.minY - size.height - 10
            if below >= area.minY { y = below }
            else if anchor.maxX + 10 + size.width <= area.maxX {
                x = anchor.maxX + 10
                y = anchor.minY
            } else if anchor.minX - 10 - size.width >= area.minX {
                x = anchor.minX - 10 - size.width
                y = anchor.minY
            } else if anchor.maxY + 10 + size.height <= area.maxY {
                y = anchor.maxY + 10
            } else {
                // Leave the lower part of the list and its add button accessible.
                x = anchor.minX - size.width / 2
                y = area.minY
            }
        }
        return NSPoint(x: max(area.minX, min(x, area.maxX - size.width)).rounded(),
                       y: max(area.minY, min(y, area.maxY - size.height)).rounded())
    }
}

private struct PermissionStrip: View {
    let appURL: URL
    let opened: Bool
    let close: () -> Void
    let recheck: () -> Bool
    @State private var needsRestart = false

    var body: some View {
        HStack(spacing: 15) {
            VStack(spacing: 5) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                    .resizable().frame(width: 48, height: 48)
                Text("ScreenRecall").font(.caption.weight(.semibold))
            }
            .frame(width: 94, height: 80)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor.opacity(0.65),
                                                                      style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
            .overlay(DragApplication(url: appURL))
            .help("拖动此图标，将 ScreenRecall 添加到录屏权限列表")

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("允许 ScreenRecall 录屏").font(.headline)
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel("稍后设置")
                }
                Text(!opened ? "请打开「系统设置 → 隐私与安全 → 录屏与系统录音」。" :
                     needsRestart ? "尚未检测到权限。请确认开关已打开，按系统提示退出并重新打开应用。" :
                     "把左侧图标拖入录屏列表，再打开开关。若列表中已有 ScreenRecall，直接开启即可。")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                Text("首次授权后，点「启用记录」才会开始截图。截图仅保存在本机。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([appURL]) }
                        .buttonStyle(.link).help("也可点权限列表下方的“+”，选择此应用")
                    Spacer()
                    Button("稍后", action: close)
                    Button("检查授权") { needsRestart = !recheck() }.buttonStyle(.borderedProminent)
                }.controlSize(.small)
            }
        }
        .padding(15)
        .frame(width: 528)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.quaternary))
    }
}

private struct DragApplication: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> DragView { DragView(url: url) }
    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSView, NSDraggingSource {
        let url: URL
        init(url: URL) {
            self.url = url
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) {}
        override func mouseDragged(with event: NSEvent) {
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let point = convert(event.locationInWindow, from: nil)
            item.setDraggingFrame(NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48),
                                  contents: NSWorkspace.shared.icon(forFile: url.path))
            beginDraggingSession(with: [item], event: event, source: self)
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            [.copy, .link, .generic]
        }
    }
}
