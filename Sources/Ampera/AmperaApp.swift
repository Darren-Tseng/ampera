import SwiftUI
import AppKit
import Darwin

@main
struct AmperaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var glass = SystemGlassAppearance()

    init() {
        if CLITool.runIfRequested() {
            exit(0)
        }
    }

    var body: some Scene {
        WindowGroup("Ampera", id: "dashboard") {
            RootContentView()
                .environmentObject(appDelegate.model)
                .environmentObject(glass)
        }
        .defaultSize(width: 1000, height: 680)

        Settings {
            SettingsView()
                .environmentObject(appDelegate.model)
                .environmentObject(glass)
                .frame(minWidth: 680, minHeight: 620)
        }
    }
}

/// 根視圖觀察 model，讓設定頁重新開啟導覽等功能仍能驅動 onboarding sheet。
private struct RootContentView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var glass: SystemGlassAppearance

    var body: some View {
        DashboardView()
            .sheet(isPresented: $model.showOnboarding) {
                OnboardingView()
                    .environmentObject(model)
                    .environmentObject(glass)
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var modelStorage: AppModel?
    private var menuBarController: MenuBarController?

    /// 延後建立：--dump 等 CLI 指令會在 AmperaApp.init() 就結束，不需要啟動輪詢與選單列。
    var model: AppModel {
        if let modelStorage { return modelStorage }
        let model = AppModel()
        modelStorage = model
        return model
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 不走 SwiftUI MenuBarExtra(.menu)：AppModel 每秒更新 snapshot 會讓它重建 NSMenu，
        // 正在展開的子選單（設定充電上限等）就會被收走。改用只建立一次的原生狀態列圖示與選單。
        menuBarController = MenuBarController(model: model)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // 按紅色關閉鈕後 App 仍在執行但沒有視窗；點 Dock 圖示時要把儀表板叫回來。
        if !flag {
            DashboardWindowOpener.shared.open()
        }
        return true
    }
}

/// 把 SwiftUI 的 `openWindow` 動作借給 AppDelegate，讓 Dock 圖示的 reopen 事件也能開回儀表板。
@MainActor
final class DashboardWindowOpener {
    static let shared = DashboardWindowOpener()

    private var openWindowAction: (() -> Void)?

    func register(_ action: @escaping () -> Void) {
        openWindowAction = action
    }

    func open() {
        NSApp.activate(ignoringOtherApps: true)

        // 視窗被縮到 Dock / 被隱藏時，直接把既有視窗叫回前景。
        if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }

        // 沒有視窗（例如按了紅色關閉鈕）時，透過 SwiftUI 建立新的儀表板視窗。
        openWindowAction?()
    }
}
