import SwiftUI
import AppKit

/// 觀察 macOS 對 Liquid Glass 與輔助使用的設定，讓自訂玻璃元素跟隨系統調整：
/// - 減少透明度 / 提高對比 / 減少動態（輔助使用）
/// - Liquid Glass 著色量（NSGlassTintAmount，控制中心「清澈 ↔ 著色」）
/// - 深色 / 淺色外觀與強調色
@MainActor
final class SystemGlassAppearance: ObservableObject {
    @Published private(set) var reduceTransparency = false
    @Published private(set) var increaseContrast = false
    @Published private(set) var reduceMotion = false
    @Published private(set) var isDark = false
    @Published private(set) var glassTintAmount: Double = 0.5
    @Published private(set) var supportsLiquidGlass = false

    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init() {
        if #available(macOS 26.0, *) {
            supportsLiquidGlass = true
        }
        refresh()

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        })
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        })

        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 開發預覽用：離屏渲染無法合成玻璃時，強制走材質版以檢查版面。
    var forceOpaquePreview = false

    /// 只有在系統支援 Liquid Glass 且未開啟「減少透明度」時才使用原生玻璃。
    var effectiveGlassEnabled: Bool {
        supportsLiquidGlass && !reduceTransparency && !forceOpaquePreview
    }

    /// 系統玻璃著色越重，自訂玻璃上的額外 tint 就越淡，避免疊色。
    var adaptiveTintStrength: Double {
        max(0.0, min(1.0, 1.0 - glassTintAmount * 1.35))
    }

    /// 供介面說明的著色描述（0 = 清澈、1 = 著色）。
    var glassTintDescription: String {
        if glassTintAmount >= 0.72 { return "著色" }
        if glassTintAmount <= 0.28 { return "清澈" }
        return "標準"
    }

    func refresh() {
        let workspace = NSWorkspace.shared
        let nextReduceTransparency = workspace.accessibilityDisplayShouldReduceTransparency
        let nextIncreaseContrast = workspace.accessibilityDisplayShouldIncreaseContrast
        let nextReduceMotion = workspace.accessibilityDisplayShouldReduceMotion

        let appearance = NSApp?.effectiveAppearance ?? NSAppearance(named: .aqua)!
        let nextDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua

        let rawTint = UserDefaults.standard.object(forKey: "NSGlassTintAmount") as? Double ?? 0.5
        let nextTint = min(1.0, max(0.0, rawTint))

        if reduceTransparency != nextReduceTransparency { reduceTransparency = nextReduceTransparency }
        if increaseContrast != nextIncreaseContrast { increaseContrast = nextIncreaseContrast }
        if reduceMotion != nextReduceMotion { reduceMotion = nextReduceMotion }
        if isDark != nextDark { isDark = nextDark }
        if abs(glassTintAmount - nextTint) > 0.0001 { glassTintAmount = nextTint }
    }
}
