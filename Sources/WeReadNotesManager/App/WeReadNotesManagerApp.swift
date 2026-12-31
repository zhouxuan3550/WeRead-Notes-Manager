import AppKit
import SwiftUI
import SwiftData

@main
struct WeReadNotesManagerApp: App {
    let container: ModelContainer

    @State private var quickCaptureWindow: NSWindow?
    @State private var globalHotKeyRef: Any?

    init() {
        // 安装包自检必须先于正式数据库、菜单栏和网络服务初始化。
        if CommandLine.arguments.contains("--verify-install") {
            do {
                let testStore = try ModelContainer(for: LibraryStore.schema, configurations: [
                    ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
                ])
                let books = SampleData.createSampleBooks()
                for book in books { testStore.mainContext.insert(book) }
                try testStore.mainContext.save()
                let count = try testStore.mainContext.fetchCount(FetchDescriptor<ReadingNote>())
                guard count > 0, let logo = Bundle.main.url(forResource: "SidebarLogo", withExtension: "png"),
                      NSImage(contentsOf: logo)?.isValid == true else { exit(EXIT_FAILURE) }
                print("Installation OK: \(count) sample notes, logo OK")
                exit(EXIT_SUCCESS)
            } catch {
                print(error.localizedDescription)
                exit(EXIT_FAILURE)
            }
        }
        do {
            let url = ModelConfiguration(schema: LibraryStore.schema).url
            container = try LibraryStore.start(at: url, recoveryFolder: url.deletingLastPathComponent()
                .appendingPathComponent("WeReadNotesManager/Recovery")) { message in
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = "书摘库恢复"
                    alert.informativeText = message
                    alert.runModal()
                }
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "暂时无法打开书摘库"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "退出")
            alert.runModal()
            exit(EXIT_FAILURE)
        }
    }

    var body: some Scene {
        WindowGroup {
            MainView()
                .frame(minWidth: 900, minHeight: 600)
                .preferredColorScheme(preferredColorScheme)
                .background(WindowChromeApplier())
                .environment(ThemeStore.shared)
                .themePalette(ThemeStore.shared.palette)
        }
        .modelContainer(container)
        .windowStyle(.titleBar)
        .defaultSize(width: 1160, height: 780)
        .commands {
            // 用 ⌘N 触发 Quick Capture（macOS 上 NSDocument 一般占用 ⌘N，新建文档场景不合适）
            CommandGroup(after: .newItem) {
                Button("快速记录...") {
                    showQuickCapture()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }
        }

        // 菜单栏常驻图标（Feature 7 + 升级）
        MenuBarExtra {
            MenuBarContent(
                showQuickCapture: showQuickCapture,
                showMainWindow: showMainWindow
            )
            .modelContainer(container)
            .environment(ThemeStore.shared)
            .themePalette(ThemeStore.shared.palette)
        } label: {
            // 智能图标：今日有 due 则显示数字角标
            MenuBarLabel()
                .modelContainer(container)
                .environment(ThemeStore.shared)
                .themePalette(ThemeStore.shared.palette)
        }
        .menuBarExtraStyle(.menu)
    }

    private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where window.canBecomeMain {
            window.makeKeyAndOrderFront(nil)
        }
    }

    /// 把主题色映射到 SwiftUI 的 light/dark scheme。
    /// Paper 主题用 light，其余用 dark。
    private var preferredColorScheme: ColorScheme? {
        ThemeStore.shared.current == .paper ? .light : .dark
    }

    /// 弹出 Quick Capture 窗口。
    private func showQuickCapture() {
        // 已有窗口则前置
        if let existing = quickCaptureWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 360),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "快速记录"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: QuickCaptureView()
                .themePalette(ThemeStore.shared.palette)
                .preferredColorScheme(preferredColorScheme)
                .modelContainer(container)
        )
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        quickCaptureWindow = window
    }
}

/// 把窗口标题栏配置下放到 AppKit 一次性完成。
private struct WindowChromeApplier: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            applyChrome(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        // 不再每次 update 都重新派发。
    }

    private func applyChrome(to window: NSWindow?) {
        guard let window else { return }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.styleMask.insert(.fullSizeContentView)
        window.toolbar?.isVisible = false
        window.toolbar = nil
        window.standardWindowButton(.closeButton)?.isHidden = false
        window.standardWindowButton(.miniaturizeButton)?.isHidden = false
        window.standardWindowButton(.zoomButton)?.isHidden = false
    }
}
