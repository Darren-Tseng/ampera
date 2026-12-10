import SwiftUI
import AppKit
import Darwin

@main
struct AmperaApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var glass = SystemGlassAppearance()

    init() {
        if CLITool.runIfRequested() {
            exit(0)
        }
    }

    var body: some Scene {
        WindowGroup("Ampera", id: "dashboard") {
            DashboardView()
                .environmentObject(model)
                .environmentObject(glass)
                .sheet(isPresented: $model.showOnboarding) {
                    OnboardingView()
                        .environmentObject(model)
                        .environmentObject(glass)
                }
        }
        .defaultSize(width: 1000, height: 680)

        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(glass)
                .frame(minWidth: 680, minHeight: 620)
        }

        MenuBarExtra {
            MenuBarPanel()
                .environmentObject(model)
        } label: {
            MenuBarLabel(snapshot: model.snapshot)
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuBarLabel: View {
    let snapshot: BatterySnapshot?

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: BatteryGlyph.symbol(for: snapshot?.percentage ?? 0,
                                                  charging: snapshot?.isCharging ?? false))
            Text(snapshot.map { "\($0.percentage)%" } ?? "--")
        }
    }
}

struct MenuBarPanel: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let snapshot = model.snapshot {
            Text("\(snapshot.percentage)% · \(snapshot.stateText)")
            Text("電池溫度 " + (snapshot.temperatureCelsius.map { String(format: "%.1f°C", $0) } ?? "—"))
            Text("功率 " + String(format: "%.1f W", snapshot.powerWatts))
            Text("充電上限 " + snapshot.limitSummary)
            if snapshot.isChargeLimitOverridden, let effective = snapshot.effectiveChargeLimit {
                Text("⚠️ macOS 電池校正中（有效上限 \(effective)%）")
            }
            Divider()
            chargeLimitMenu(snapshot)
            topUpMenu()
            Divider()
        } else {
            Text("正在讀取電池資料…")
            Divider()
        }

        Button("開啟儀表板") {
            openWindow(id: "dashboard")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        Button("結束 Ampera") {
            NSApplication.shared.terminate(nil)
        }
    }

    private func topUpMenu() -> some View {
        Menu("出發前充滿") {
            if model.topUp != nil {
                Button("取消並恢復上限") {
                    Task { await model.cancelTopUp() }
                }
            } else {
                Button("30 分鐘後") {
                    Task { await model.startTopUp(deadline: Date().addingTimeInterval(1_800)) }
                }
                Button("1 小時後") {
                    Task { await model.startTopUp(deadline: Date().addingTimeInterval(3_600)) }
                }
                Button("2 小時後") {
                    Task { await model.startTopUp(deadline: Date().addingTimeInterval(7_200)) }
                }
            }
        }
        .disabled(!model.canStartTopUp && model.topUp == nil)
    }

    @ViewBuilder
    private func chargeLimitMenu(_ snapshot: BatterySnapshot) -> some View {
        Menu("設定充電上限") {
            if snapshot.availableLimits.isEmpty {
                Text("此系統不支援")
            } else {
                ForEach(snapshot.availableLimits, id: \.self) { level in
                    Button {
                        Task { await model.applyLimit(level) }
                    } label: {
                        if snapshot.chargeLimit == level && !snapshot.mclTemporarilyDisabled {
                            Label("\(level)%", systemImage: "checkmark")
                        } else {
                            Text("\(level)%")
                        }
                    }
                    .disabled(model.isApplyingLimit)
                }
            }

            Divider()

            Button("回復 100%（解除上限）") {
                Task { await model.applyLimit(100) }
            }
            .disabled(model.isApplyingLimit || ((snapshot.chargeLimit ?? 100) >= 100 && !snapshot.mclTemporarilyDisabled))

            if snapshot.mclTemporarilyDisabled {
                Button("恢復上限 \(model.lastProtectionLimit)%") {
                    Task { await model.reapplyProtectionLimit() }
                }
                .disabled(model.isApplyingLimit)
            } else if model.canTemporarilyDisable {
                Button("暫時解除上限") {
                    Task { await model.temporarilyDisableLimit() }
                }
                .disabled(model.isApplyingLimit)
            }
        }
        .disabled(!snapshot.mclSupported)
    }
}
