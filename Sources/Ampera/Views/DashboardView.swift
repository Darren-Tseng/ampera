import SwiftUI
import Charts

// MARK: - Root

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var glass: SystemGlassAppearance
    @Environment(\.openWindow) private var openWindow
    @State private var selection: String? = "overview"

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            ZStack {
                AmperaBackdrop()
                page
            }
            .toolbar { toolbarContent }
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 900, minHeight: 620)
        .onAppear {
            // 視窗建立時把 openWindow 動作註冊給 AppDelegate，供 Dock 圖示 reopen 使用。
            DashboardWindowOpener.shared.register { openWindow(id: "dashboard") }
        }
    }

    private var sidebar: some View {
        List(selection: $selection) {
            Section("電池") {
                Label("總覽", systemImage: "gauge").tag("overview")
                Label("健康", systemImage: "heart").tag("health")
                Label("充電", systemImage: "bolt").tag("charging")
                Label("歷史", systemImage: "chart.line.uptrend.xyaxis").tag("history")
            }
            Section("保護") {
                Label("充電保護", systemImage: "bolt.batteryblock.fill").tag("protection")
                Label("排程", systemImage: "calendar.badge.clock").tag("schedule")
            }
            Section {
                Label("設定", systemImage: "gearshape").tag("settings")
                Label("關於", systemImage: "info.circle").tag("about")
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 168, ideal: 188, max: 224)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            sidebarFooter
        }
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 5) {
            Divider().opacity(0.5)
            HStack(spacing: 6) {
                Circle()
                    .fill(model.snapshot?.isCharging == true ? Color.green : Color.secondary)
                    .frame(width: 6, height: 6)
                Text(model.snapshot?.stateText ?? "等待資料")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text("上限 " + (model.snapshot?.limitSummary ?? "—"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var page: some View {
        switch selection ?? "overview" {
        case "health":
            HealthView()
        case "charging":
            ChargingView()
        case "history":
            HistoryView()
        case "protection":
            ChargeProtectionView()
        case "schedule":
            ScheduleView()
        case "about":
            AboutView()
        case "settings":
            SettingsView()
        default:
            OverviewView(selection: $selection)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            HStack(spacing: 7) {
                if let snapshot = model.snapshot {
                    Image(systemName: BatteryGlyph.symbol(for: snapshot.percentage, charging: snapshot.isCharging))
                        .foregroundStyle(snapshot.isCharging ? Color.green : Color.secondary)
                    Text(snapshot.limitSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Overview

struct OverviewView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var selection: String?

    private let columns = [GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let snapshot = model.snapshot {
                    HeroPanel(snapshot: snapshot) {
                        selection = "protection"
                    }

                    if model.isSystemOverrideActive,
                       let configured = snapshot.chargeLimit {
                        ChargeOverrideBanner(configuredLimit: configured,
                                             effectiveLimit: snapshot.effectiveChargeLimit,
                                             percentage: snapshot.percentage,
                                             externalConnected: snapshot.externalConnected,
                                             startedAt: model.calibrationStartedAt)
                    }

                    AmperaSectionHeader(title: "即時資料", subtitle: "IOKit · SMC · PowerUI")

                    LazyVGrid(columns: columns, spacing: 12) {
                        MetricCard(systemImage: "thermometer.medium",
                                   title: "電池溫度",
                                   value: snapshot.temperatureCelsius.map { String(format: "%.1f", $0) } ?? "—",
                                   unit: "°C",
                                   detail: "SMC TB0T",
                                   tint: .orange)
                        MetricCard(systemImage: "bolt.fill",
                                   title: "即時功率",
                                   value: String(format: "%.1f", snapshot.powerWatts),
                                   unit: "W",
                                   detail: snapshot.amperageMilliamps < 0 ? "放電" : "充電",
                                   tint: .yellow)
                        MetricCard(systemImage: "bolt.horizontal",
                                   title: "電壓",
                                   value: String(format: "%.2f", Double(snapshot.voltageMillivolts) / 1000.0),
                                   unit: "V",
                                   detail: "B0AV",
                                   tint: .blue)
                        MetricCard(systemImage: "waveform.path.ecg",
                                   title: "電流",
                                   value: String(format: "%.2f", Double(snapshot.amperageMilliamps) / 1000.0),
                                   unit: "A",
                                   detail: "B0AC",
                                   tint: .teal)
                        MetricCard(systemImage: "arrow.triangle.2.circlepath",
                                   title: "循環次數",
                                   value: "\(snapshot.cycleCount)",
                                   unit: "次",
                                   detail: "設計上限 1000",
                                   tint: .purple)
                        MetricCard(systemImage: "heart.text.square",
                                   title: "健康度",
                                   value: String(format: "%.1f", snapshot.healthPercent),
                                   unit: "%",
                                   detail: "滿充容量 / 設計容量",
                                   tint: .pink)
                    }

                    HStack(alignment: .top, spacing: 14) {
                        LimitSummaryCard(snapshot: snapshot) {
                            selection = "protection"
                        }
                        AdapterCard(snapshot: snapshot)
                    }

                    HStack {
                        Text("最後更新 " + (model.lastUpdated.map { Self.timeFormatter.string(from: $0) } ?? "—"))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                        Spacer()
                    }
                } else {
                    ProgressView("正在讀取電池資料…")
                        .frame(maxWidth: .infinity, minHeight: 360)
                }
            }
            .padding(24)
            .frame(maxWidth: AmperaDesign.contentWidth)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct HeroPanel: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var glass: SystemGlassAppearance
    let snapshot: BatterySnapshot
    let openProtection: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 26) {
            ChargeRing(percentage: snapshot.percentage, isCharging: snapshot.isCharging)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    StatusPill(text: snapshot.stateText,
                               color: snapshot.isCharging ? .green : .accentColor)
                    StatusPill(text: "上限 " + snapshot.limitSummary,
                               color: snapshot.isLimitActive ? .orange : .secondary,
                               systemImage: "lock.batteryblock")
                }

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(snapshot.percentage)")
                        .font(.system(size: 42, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("%")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("目前電量")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 6)
                }

                Text("剩餘 \(snapshot.remainingText) · 電池溫度 \(temperatureText) · 功率 \(powerText)")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Button {
                        openProtection()
                    } label: {
                        Label("管理充電上限", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(.bordered)

                    if snapshot.isLimitActive {
                        Button {
                            Task { await model.applyLimit(100) }
                        } label: {
                            Label("回復 100%", systemImage: "battery.100")
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.isApplyingLimit)
                    }
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .amperaGlassPanel(cornerRadius: 30,
                          tint: snapshot.isLimitActive ? Color.accentColor.opacity(0.26) : nil)
    }

    private var temperatureText: String {
        snapshot.temperatureCelsius.map { String(format: "%.1f°C", $0) } ?? "—"
    }

    private var powerText: String {
        String(format: "%.1f W", snapshot.powerWatts)
    }
}

private struct LimitSummaryCard: View {
    let snapshot: BatterySnapshot
    var openProtection: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("充電上限", systemImage: "bolt.batteryblock.fill")
                    .font(.headline)
                Spacer()
                Text(snapshot.mclSupported ? "原生 MCL" : "不支援")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(snapshot.mclSupported ? (snapshot.chargeLimit.map { "\($0)" } ?? "—") : "—")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("%")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Spacer()
                if snapshot.mclTemporarilyDisabled {
                    StatusPill(text: "暫時解除", color: .orange)
                }
            }

            if !snapshot.availableLimits.isEmpty {
                HStack(spacing: 6) {
                    ForEach(snapshot.availableLimits, id: \.self) { level in
                        Capsule()
                            .fill(level == snapshot.chargeLimit
                                  ? Color.accentColor
                                  : Color.primary.opacity(0.10))
                            .frame(height: 5)
                    }
                }
            }

            Text("由 macOS 原生充電上限控制，可在「充電保護」調整。")
                .font(.caption2)
                .foregroundStyle(.tertiary)

            if let openProtection {
                Button(action: openProtection) {
                    Label("管理充電上限", systemImage: "chevron.right")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .amperaCard()
    }
}

private struct AdapterCard: View {
    let snapshot: BatterySnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("電源轉接器", systemImage: "powerplug")
                    .font(.headline)
                Spacer()
                Text(snapshot.externalConnected ? "已連接" : "未連接")
                    .font(.caption)
                    .foregroundStyle(snapshot.externalConnected ? Color.green : Color.secondary)
            }
            InfoRow(label: "額定瓦數", value: snapshot.adapterWatts.map { "\($0) W" } ?? "—")
            InfoRow(label: "電壓", value: snapshot.adapterVoltageMillivolts.map { String(format: "%.1f V", Double($0) / 1000.0) } ?? "—")
            InfoRow(label: "電流", value: snapshot.adapterAmperageMilliamps.map { String(format: "%.2f A", Double($0) / 1000.0) } ?? "—")
            InfoRow(label: "系統負載", value: snapshot.systemLoadMilliwatts.map { String(format: "%.1f W", Double($0) / 1000.0) } ?? "—")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .amperaCard()
    }
}

// MARK: - Health

struct HealthView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let snapshot = model.snapshot {
                    AmperaSectionHeader(title: "電池健康", subtitle: "設計容量 / 滿充容量 / 循環")

                    HStack(alignment: .top, spacing: 16) {
                        healthRingCard(snapshot)
                        capacityCard(snapshot)
                    }

                    interpretationCard
                } else {
                    ProgressView().padding(40)
                }
            }
            .padding(24)
            .frame(maxWidth: AmperaDesign.contentWidth)
            .frame(maxWidth: .infinity)
        }
    }

    private func healthRingCard(_ snapshot: BatterySnapshot) -> some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.10), lineWidth: 13)
                Circle()
                    .trim(from: 0, to: max(0.001, min(1.0, snapshot.healthPercent / 100.0)))
                    .stroke(healthColor(snapshot.healthPercent),
                            style: StrokeStyle(lineWidth: 13, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: healthColor(snapshot.healthPercent).opacity(0.4), radius: 8)
                VStack(spacing: 2) {
                    Text(String(format: "%.1f", snapshot.healthPercent))
                        .font(.system(size: 32, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 154, height: 154)
            Text("目前健康度")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: 220)
        .amperaCard(cornerRadius: 22)
    }

    private func capacityCard(_ snapshot: BatterySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("容量與循環", systemImage: "internaldrive")
                .font(.headline)
            InfoRow(label: "設計容量", value: "\(snapshot.designCapacity) mAh")
            InfoRow(label: "目前滿充容量", value: "\(snapshot.maxCapacity) mAh")
            InfoRow(label: "目前電量容量", value: "\(snapshot.currentCapacity) mAh")
            InfoRow(label: "循環次數", value: "\(snapshot.cycleCount) 次")
            InfoRow(label: "系統回報狀態", value: snapshot.stateText)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .amperaCard(cornerRadius: 22)
    }

    private var interpretationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("判讀說明", systemImage: "text.book.closed")
                .font(.headline)
            Text("• 健康度 = 目前滿充容量 ÷ 設計容量。")
            Text("• 循環次數 1000 次或健康度低於 80% 時，可考慮預約電池服務。")
            Text("• 長時間維持 100% 與高溫會加速老化；日常使用可把上限設在 80%。")
            Text("• 電池資料每 10 秒寫入本機 SQLite，可作為長期趨勢依據。")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .amperaCard(cornerRadius: 20)
    }

    private func healthColor(_ health: Double) -> Color {
        if health >= 85 { return .green }
        if health >= 80 { return .orange }
        return .red
    }
}

// MARK: - Charging

struct ChargingView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                AmperaSectionHeader(title: "充電", subtitle: "近一小時電量曲線 · 充電狀態")

                chartCard

                if let snapshot = model.snapshot {
                    HStack(alignment: .top, spacing: 14) {
                        chargingStateCard(snapshot)
                        LimitSummaryCard(snapshot: snapshot)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: AmperaDesign.contentWidth)
            .frame(maxWidth: .infinity)
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("近一小時電量", systemImage: "chart.xyaxis.line")
                    .font(.headline)
                Spacer()
                Text("每 10 秒取樣")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if model.history.count >= 2 {
                Chart(model.history) { point in
                    AreaMark(
                        x: .value("時間", point.timestamp),
                        y: .value("電量", point.percentage)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(colors: [Color.green.opacity(0.28), .clear],
                                       startPoint: .top,
                                       endPoint: .bottom)
                    )

                    LineMark(
                        x: .value("時間", point.timestamp),
                        y: .value("電量", point.percentage)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Color.green)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 25, 50, 75, 100])
                }
                .frame(height: 190)
                .padding(.top, 4)
            } else {
                Text("正在收集資料（每 10 秒一筆）…")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 190)
            }
        }
        .padding(18)
        .amperaCard(cornerRadius: 22)
    }

    private func chargingStateCard(_ snapshot: BatterySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("充電狀態", systemImage: "bolt.badge.clock")
                .font(.headline)
            InfoRow(label: "狀態", value: snapshot.stateText)
            InfoRow(label: "外接電源", value: snapshot.externalConnected ? "是" : "否")
            InfoRow(label: "預估時間", value: snapshot.remainingText)
            InfoRow(label: "目前上限", value: snapshot.limitSummary)
            InfoRow(label: "系統負載", value: snapshot.systemLoadMilliwatts.map { String(format: "%.1f W", Double($0) / 1000.0) } ?? "—")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .amperaCard(cornerRadius: 22)
    }
}

// MARK: - About

struct AboutView: View {
    @EnvironmentObject private var glass: SystemGlassAppearance

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header

                aboutCard(title: "這個版本", systemImage: "sparkles") {
                    InfoRow(label: "版本", value: "0.5.3（M5：充電到 80% 提醒、定時充滿 / 充電時間學習；校正偵測與選單列修正）")
                    InfoRow(label: "狀態", value: "自動化、定時充滿、歷史趨勢與每週充滿已啟用")
                    InfoRow(label: "建置", value: "SwiftPM · 原生 SwiftUI")
                }

                aboutCard(title: "Liquid Glass", systemImage: "circle.hexagongrid.fill") {
                    Text("介面在 macOS 26 以上使用原生 Liquid Glass；浮動控制與主要面板套用玻璃效果，內容卡片維持材質，避免玻璃疊玻璃。")
                    Text("會跟隨系統設定調整：減少透明度、提高對比、減少動態、Liquid Glass 著色量（目前：\(glass.glassTintDescription)）、深色 / 淺色外觀。舊系統自動退回材質。")
                }

                aboutCard(title: "自動化", systemImage: "gearshape") {
                    Text("排程：依星期與時間自動切換上限；手動調整後 10 分鐘內不覆寫。")
                    Text("出發前充滿：暫時解除上限，到期或充滿後自動恢復原本的保護上限。")
                    Text("每週校準充滿：在設定的時間提醒或自動充滿一次，降低 macOS 電池校正突然忽略上限的機率。")
                    Text("系統校正偵測：即使 macOS 的 mitigation 讓 PowerUI 仍回報原上限，也會從「電量高於上限仍充電」偵測出來；校正結束後自動重新套用保護上限，接電時放電回上限。")
                    Text("定時充滿：依歷史學習的兩段充電時間，在指定目標時間前解除上限，充滿 100% 後立刻恢復。")
                    Text("所有自動變更都會回讀驗證、寫入本機事件紀錄，並可選擇通知。")
                }

                aboutCard(title: "資料來源與隱私", systemImage: "lock.doc") {
                    Text("IOKit AppleSmartBattery、IOKit AppleSMC（唯讀）、PowerUI 原生充電上限（私有 API）。所有資料與紀錄只留在本機，不連網。")
                    Text("若系統更新使私有 API 失效，App 會自動降級為唯讀儀表板，不影響系統設定。")
                }

                HStack {
                    Spacer()
                    Text("Ampera（安培拉）· 本機自用")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
            }
            .padding(24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
    }

    private var header: some View {
        HStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [Color.accentColor, Color.teal],
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                Image(systemName: "bolt.batteryblock.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 76, height: 76)
            .shadow(color: Color.accentColor.opacity(0.35), radius: 14, y: 6)

            VStack(alignment: .leading, spacing: 4) {
                Text("Ampera")
                    .font(.largeTitle.weight(.semibold))
                Text("macOS 充電保護與電池診斷儀表板")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(22)
        .amperaGlassPanel(cornerRadius: 28, tint: Color.accentColor.opacity(0.22))
    }

    private func aboutCard(title: String, systemImage: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            VStack(alignment: .leading, spacing: 7) {
                content()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .amperaCard(cornerRadius: 20)
    }
}
