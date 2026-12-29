#if DEBUG
import AppKit
import ScreenCaptureKit
import SwiftUI

/// Debug-only canvas for comparing plate materials over stable artwork.
/// The artwork contains no user data.
@MainActor
struct HubGlassPlatePreviewRoot: View {
    let colorScheme: ColorScheme

    @State private var workbench = WorkbenchModel()
    @State private var chrome = HubChromeModel()

    private let size = CGSize(width: 1_120, height: 760)

    private var geometry: ScreenGeometry {
        ScreenGeometry(
            frame: CGRect(origin: .zero, size: size),
            visibleFrame: CGRect(origin: .zero, size: size),
            safeAreaTop: 0,
            notch: nil
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            backdrop
            HubView(
                geometry: geometry,
                isExpanded: true,
                reduceMotion: true,
                hubState: .open,
                outputState: .ready,
                workbench: workbench,
                chrome: chrome,
                runtime: nil,
                previewLanguage: .simplifiedChinese
            )
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, colorScheme)
    }

    private var backdrop: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.05, green: 0.10, blue: 0.20), Color(red: 0.20, green: 0.08, blue: 0.19)]
                    : [Color(red: 0.82, green: 0.91, blue: 0.98), Color(red: 0.98, green: 0.91, blue: 0.82)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(colorScheme == .dark ? Color.cyan.opacity(0.38) : Color.teal.opacity(0.28))
                .frame(width: 420, height: 420)
                .blur(radius: 40)
                .offset(x: -360, y: -180)
            Circle()
                .fill(colorScheme == .dark ? Color.pink.opacity(0.28) : Color.orange.opacity(0.24))
                .frame(width: 500, height: 500)
                .blur(radius: 50)
                .offset(x: 340, y: 210)
        }
        .ignoresSafeArea()
    }
}

/// Workbench 顶部遮罩的稳定预览场景。
///
/// 使用实际 `HubView` 和 Monitor 页，把外层滚动视图定位到卡片进入顶栏背后的位置；
/// 亮色、深色都走同一条渲染路径，便于观察导航层与内容的重叠关系。
@MainActor
struct HubNavigationPreviewRoot: View {
    let colorScheme: ColorScheme

    @State private var workbench: WorkbenchModel
    @State private var chrome = HubChromeModel()

    private let size = CGSize(width: 1_120, height: 760)

    init(colorScheme: ColorScheme) {
        self.colorScheme = colorScheme

        var config = WorkbenchConfig()
        config.panes = [
            PaneInstance(
                id: PaneKind.devices.defaultId,
                kind: .devices,
                title: "Monitor"
            ),
        ]
        config.selectedPaneId = PaneKind.devices.defaultId

        let configURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("covio-workbench-nav-preview-\(UUID().uuidString).json")
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: configURL)
        }
        let model = WorkbenchModel(store: WorkbenchStore(path: configURL.path))
        try? FileManager.default.removeItem(at: configURL)
        model.destination = .pane(id: PaneKind.devices.defaultId)
        _workbench = State(initialValue: model)
    }

    private var geometry: ScreenGeometry {
        ScreenGeometry(
            frame: CGRect(origin: .zero, size: size),
            visibleFrame: CGRect(origin: .zero, size: size),
            safeAreaTop: 0,
            notch: nil
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            backdrop
            HubView(
                geometry: geometry,
                isExpanded: true,
                reduceMotion: true,
                hubState: .open,
                outputState: .ready,
                workbench: workbench,
                chrome: chrome,
                runtime: nil,
                previewLanguage: .english
            )
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, colorScheme)
        .environment(\.workbenchNavigationForceMaterial, true)
    }

    private var backdrop: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.05, green: 0.10, blue: 0.20), Color(red: 0.20, green: 0.08, blue: 0.19)]
                    : [Color(red: 0.82, green: 0.91, blue: 0.98), Color(red: 0.98, green: 0.91, blue: 0.82)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(colorScheme == .dark ? Color.cyan.opacity(0.38) : Color.teal.opacity(0.28))
                .frame(width: 420, height: 420)
                .blur(radius: 40)
                .offset(x: -360, y: -180)
            Circle()
                .fill(colorScheme == .dark ? Color.pink.opacity(0.28) : Color.orange.opacity(0.24))
                .frame(width: 500, height: 500)
                .blur(radius: 50)
                .offset(x: 340, y: 210)
        }
        .ignoresSafeArea()
    }
}

/// 生成 Workbench 顶栏遮罩的亮色/深色预览图。
@MainActor
enum HubNavigationPreviewRenderer {
    private static let size = CGSize(width: 1_120, height: 760)

    static func render(to path: String) async -> Bool {
        let appearance = ProcessInfo.processInfo.environment["COVIO_FORCE_APPEARANCE"]?
            .lowercased()
        let dark = appearance == "dark" ||
            ProcessInfo.processInfo.environment["AppleInterfaceStyle"]?.lowercased() == "dark"
        let colorScheme: ColorScheme = dark ? .dark : .light
        let previousMode = GlassSurfaceMode.current
        GlassSurfaceMode.current = .material
        defer { GlassSurfaceMode.current = previousMode }

        let host = NSHostingView(
            rootView: HubNavigationPreviewRoot(colorScheme: colorScheme)
                .environment(\.colorScheme, colorScheme)
        )
        host.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.title = "Covio Workbench Navigation Preview"
        window.contentView = host
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        defer { window.orderOut(nil) }

        try? await Task.sleep(for: .milliseconds(1_800))
        host.layoutSubtreeIfNeeded()
        guard let scroll = outerScrollView(in: host) else { return false }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 150))
        scroll.reflectScrolledClipView(scroll.contentView)
        try? await Task.sleep(for: .milliseconds(500))
        host.needsLayout = true
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()

        let bitmap: NSBitmapImageRep
        if let image = await screenCapture(window: window) {
            bitmap = NSBitmapImageRep(cgImage: image)
        } else if let cached = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: cached)
            bitmap = cached
        } else {
            return false
        }
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            return false
        }
        do {
            try png.write(to: URL(fileURLWithPath: path), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private static func outerScrollView(in view: NSView) -> NSScrollView? {
        var scrolls: [NSScrollView] = []
        func walk(_ current: NSView) {
            if let scroll = current as? NSScrollView { scrolls.append(scroll) }
            for child in current.subviews { walk(child) }
        }
        walk(view)
        return scrolls.max { lhs, rhs in
            if lhs.frame.width == rhs.frame.width {
                return lhs.frame.height < rhs.frame.height
            }
            return lhs.frame.width < rhs.frame.width
        }
    }

    private static func screenCapture(window: NSWindow) async -> CGImage? {
        for _ in 0..<4 {
            if let content = try? await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            ), let capturedWindow = content.windows.first(where: {
                $0.windowID == CGWindowID(window.windowNumber)
            }) {
                let configuration = SCStreamConfiguration()
                configuration.width = Int(size.width * 2)
                configuration.height = Int(size.height * 2)
                configuration.showsCursor = false
                let filter = SCContentFilter(desktopIndependentWindow: capturedWindow)
                return try? await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: configuration
                )
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }
}

#endif
