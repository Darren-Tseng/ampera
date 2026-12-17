import AppKit
import Combine

/// 選單列的原生 AppKit 實作。
///
/// `MenuBarExtra(.menu)` 的內容由 SwiftUI 管理；`AppModel` 每秒更新 snapshot 時，
/// SwiftUI 會重建整個 NSMenu，正在展開的子選單（設定充電上限、出發前充滿、定時充滿）
/// 就會被收掉。這裡改由 NSStatusItem + NSMenu 直接呈現，只在主選單開啟前重建一次內容，
/// 展開期間不再更動選單結構。
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var cancellables = Set<AnyCancellable>()
    private var isMenuOpen = false
    private var hasPendingButtonUpdate = false
    private var currentSymbol: String?
    private var currentTitle: String?

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        configureButton()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu

        // 只更新狀態列按鈕的圖示與電量文字；不觸碰正在展開的選單。
        model.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] snapshot in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if self.isMenuOpen {
                        // 選單展開期間先記下來，關閉後再套用，避免打斷原生選單的追蹤。
                        self.hasPendingButtonUpdate = true
                    } else {
                        self.updateButton(for: snapshot)
                    }
                }
            }
            .store(in: &cancellables)

        updateButton(for: model.snapshot)
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.imageScaling = .scaleProportionallyDown
    }

    private func updateButton(for snapshot: BatterySnapshot?) {
        guard let button = statusItem.button else { return }
        let percentage = snapshot?.percentage ?? 0
        let title = snapshot.map { "\($0.percentage)%" } ?? "--"
        let symbol = BatteryGlyph.symbol(for: percentage, charging: snapshot?.isCharging ?? false)

        if currentSymbol != symbol {
            let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "電池電量")?
                .withSymbolConfiguration(configuration)
            image?.isTemplate = true
            button.image = image
            currentSymbol = symbol
        }

        if currentTitle != title {
            button.title = title
            button.setAccessibilityLabel("Ampera 電池電量 \(title)")
            currentTitle = title
        }
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu, !isMenuOpen else { return }
        rebuildMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        isMenuOpen = true
    }

    func menuDidClose(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        isMenuOpen = false
        if hasPendingButtonUpdate {
            hasPendingButtonUpdate = false
            updateButton(for: model.snapshot)
        }
    }

    // MARK: - Menu construction

    private func rebuildMenu() {
        menu.removeAllItems()

        if let snapshot = model.snapshot {
            addStatusItems(for: snapshot, to: menu)
            menu.addItem(.separator())

            let chargeMenu = makeChargeLimitMenu(snapshot)
            menu.addItem(submenuItem(title: "設定充電上限",
                                     submenu: chargeMenu,
                                     enabled: snapshot.mclSupported))

            menu.addItem(makeTopUpMenu())
            menu.addItem(makeTimedChargeMenu())
            menu.addItem(.separator())
        } else {
            addInfo("正在讀取電池資料…", to: menu)
            menu.addItem(.separator())
        }

        menu.addItem(actionItem(title: "開啟儀表板", action: #selector(openDashboard)))
        menu.addItem(.separator())
        menu.addItem(actionItem(title: "結束 Ampera", action: #selector(terminate)))
    }

    private func addStatusItems(for snapshot: BatterySnapshot, to menu: NSMenu) {
        addInfo("\(snapshot.percentage)% · \(snapshot.stateText)", to: menu)
        addInfo("電池溫度 " + (snapshot.temperatureCelsius.map { String(format: "%.1f°C", $0) } ?? "—"), to: menu)
        addInfo("功率 " + String(format: "%.1f W", snapshot.powerWatts), to: menu)
        addInfo("充電上限 " + snapshot.limitSummary, to: menu)

        if model.isSystemOverrideActive, let configured = snapshot.chargeLimit {
            let effective = snapshot.effectiveChargeLimit
            let durationSuffix = CalibrationText.duration(since: model.calibrationStartedAt)
                .map { "，已持續 \($0)" } ?? ""
            if snapshot.percentage >= 100 {
                addInfo("⚠️ 電池校正中：已充滿 100%，等待系統完成\(durationSuffix)", to: menu)
            } else if let effective, effective > configured {
                addInfo("⚠️ macOS 電池校正中（有效上限 \(effective)%\(durationSuffix)）", to: menu)
            } else {
                addInfo("⚠️ macOS 電池校正中（暫時忽略 \(configured)% 上限\(durationSuffix)）", to: menu)
            }
        }

        if let session = model.timedCharge {
            let target = Self.timeFormatter.string(from: session.target)
            if session.releasedAt == nil {
                addInfo("定時充滿等待中 → 目標 \(target)", to: menu)
            } else {
                addInfo("定時充滿充電中 → 目標 \(target)", to: menu)
            }
        }
    }

    private func makeChargeLimitMenu(_ snapshot: BatterySnapshot) -> NSMenu {
        let submenu = makeSubmenu(title: "設定充電上限")
        let isApplying = model.isApplyingLimit

        if snapshot.availableLimits.isEmpty {
            addInfo("此系統不支援", to: submenu)
        } else {
            for level in snapshot.availableLimits {
                let item = actionItem(title: "\(level)%",
                                      action: #selector(selectChargeLimit(_:)),
                                      enabled: !isApplying)
                item.representedObject = NSNumber(value: level)
                if snapshot.chargeLimit == level && !snapshot.mclTemporarilyDisabled {
                    item.state = .on
                }
                submenu.addItem(item)
            }
        }

        submenu.addItem(.separator())

        let restoreDisabled = isApplying
            || ((snapshot.chargeLimit ?? 100) >= 100 && !snapshot.mclTemporarilyDisabled)
        submenu.addItem(actionItem(title: "回復 100%（解除上限）",
                                   action: #selector(restoreFullCharge),
                                   enabled: !restoreDisabled))

        if snapshot.mclTemporarilyDisabled {
            submenu.addItem(actionItem(title: "恢復上限 \(model.lastProtectionLimit)%",
                                       action: #selector(reapplyProtectionLimit),
                                       enabled: !isApplying))
        } else if model.canTemporarilyDisable {
            submenu.addItem(actionItem(title: "暫時解除上限",
                                       action: #selector(disableLimitTemporarily),
                                       enabled: !isApplying))
        }

        return submenu
    }

    private func makeTopUpMenu() -> NSMenuItem {
        let submenu = makeSubmenu(title: "出發前充滿")
        let enabled = model.canStartTopUp || model.topUp != nil

        if model.topUp != nil {
            submenu.addItem(actionItem(title: "取消並恢復上限",
                                       action: #selector(cancelTopUp),
                                       enabled: enabled))
        } else {
            for option in Self.topUpOptions {
                let item = actionItem(title: option.title,
                                      action: #selector(startTopUp(_:)),
                                      enabled: enabled)
                item.representedObject = NSNumber(value: option.minutes * 60)
                submenu.addItem(item)
            }
        }

        return submenuItem(title: "出發前充滿", submenu: submenu, enabled: enabled)
    }

    private func makeTimedChargeMenu() -> NSMenuItem {
        let submenu = makeSubmenu(title: "定時充滿（依歷史預估）")
        let enabled = model.canStartTimedCharge || model.timedCharge != nil

        if let session = model.timedCharge {
            addInfo("目標 \(Self.timeFormatter.string(from: session.target))", to: submenu)
            submenu.addItem(actionItem(title: "取消定時充滿",
                                       action: #selector(cancelTimedCharge),
                                       enabled: enabled))
        } else {
            for option in Self.timedChargeOptions {
                let item = actionItem(title: option.title,
                                      action: #selector(startTimedCharge(_:)),
                                      enabled: enabled)
                item.representedObject = NSNumber(value: option.hour)
                submenu.addItem(item)
            }
        }

        return submenuItem(title: "定時充滿（依歷史預估）", submenu: submenu, enabled: enabled)
    }

    private func makeSubmenu(title: String) -> NSMenu {
        let submenu = NSMenu(title: title)
        submenu.autoenablesItems = false
        return submenu
    }

    @discardableResult
    private func addInfo(_ title: String, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
        return item
    }

    private func actionItem(title: String, action: Selector, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
        return item
    }

    private func submenuItem(title: String, submenu: NSMenu, enabled: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        item.isEnabled = enabled
        return item
    }

    // MARK: - Actions

    @objc private func selectChargeLimit(_ sender: NSMenuItem) {
        guard let level = (sender.representedObject as? NSNumber)?.intValue else { return }
        Task { await model.applyLimit(level) }
    }

    @objc private func restoreFullCharge() {
        Task { await model.applyLimit(100) }
    }

    @objc private func reapplyProtectionLimit() {
        Task { await model.reapplyProtectionLimit() }
    }

    @objc private func disableLimitTemporarily() {
        Task { await model.temporarilyDisableLimit() }
    }

    @objc private func startTopUp(_ sender: NSMenuItem) {
        guard let seconds = (sender.representedObject as? NSNumber)?.doubleValue else { return }
        Task { await model.startTopUp(deadline: Date().addingTimeInterval(seconds)) }
    }

    @objc private func cancelTopUp() {
        Task { await model.cancelTopUp() }
    }

    @objc private func startTimedCharge(_ sender: NSMenuItem) {
        guard let hour = (sender.representedObject as? NSNumber)?.intValue else { return }
        let target = model.nextTimedChargeTarget(hour: hour, minute: 0)
        Task { await model.startTimedCharge(target: target) }
    }

    @objc private func cancelTimedCharge() {
        Task { await model.cancelTimedCharge() }
    }

    @objc private func openDashboard() {
        DashboardWindowOpener.shared.open()
    }

    @objc private func terminate() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Constants

    private struct TopUpOption {
        let title: String
        let minutes: Int
    }

    private struct TimedChargeOption {
        let title: String
        let hour: Int
    }

    private static let topUpOptions: [TopUpOption] = [
        TopUpOption(title: "30 分鐘後", minutes: 30),
        TopUpOption(title: "1 小時後", minutes: 60),
        TopUpOption(title: "2 小時後", minutes: 120),
    ]

    private static let timedChargeOptions: [TimedChargeOption] = [
        TimedChargeOption(title: "下一個 08:00", hour: 8),
        TimedChargeOption(title: "下一個 13:00", hour: 13),
    ]

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter
    }()
}
