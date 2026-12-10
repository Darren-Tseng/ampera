import SwiftUI
import Charts

// MARK: - Root

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: String? = "overview"

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Label("總覽", systemImage: "gauge").tag("overview")
                Label("健康", systemImage: "heart").tag("health")
                Label("充電", systemImage: "bolt").tag("charging")
                Label("關於", systemImage: "info.circle").tag("about")
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 150, ideal: 170, max: 200)
        } detail: {
            Group {
                switch selection ?? "overview" {
                case "health": HealthView()
                case "charging": ChargingView()
                case "about": AboutView()
                default: OverviewView()
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }
}

// MARK: - Overview

struct OverviewView: View {
    @EnvironmentObject private var model: AppModel
    private let columns = [GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let snapshot = model.snapshot {
                    HStack(alignment: .top, spacing: 16) {
                        ChargeGauge(snapshot: snapshot)
                            .frame(width: 220)
                        LazyVGrid(columns: columns, spacing: 12) {
                            StatCard(title: "電池溫度",
                                     value: snapshot.temperatureCelsius.map { String(format: "%.1f", $0) } ?? "—",
                                     unit: "°C",
                                     detail: "SMC TB0T")
                            StatCard(title: "即時功率",
                                     value: String(format: "%.1f", snapshot.powerWatts),
                                     unit: "W",
                                     detail: snapshot.amperageMilliamps < 0 ? "放電" : "充電")
                            StatCard(title: "電壓",
                                     value: String(format: "%.2f", Double(snapshot.voltageMillivolts) / 1000.0),
                                     unit: "V",
                                     detail: "B0AV")
                            StatCard(title: "電流",
                                     value: String(format: "%.2f", Double(snapshot.amperageMilliamps) / 1000.0),
                                     unit: "A",
                                     detail: "B0AC")
                            StatCard(title: "循環次數",
                                     value: "\(snapshot.cycleCount)",
                                     unit: "次",
                                     detail: "設計上限 1000")
                            StatCard(title: "健康度",
                                     value: String(format: "%.1f", snapshot.healthPercent),
                                     unit: "%",
                                     detail: "最大容量 / 設計容量")
                        }
                    }
                    HStack(alignment: .top, spacing: 16) {
                        LimitCard(snapshot: snapshot)
                        AdapterCard(snapshot: snapshot)
                    }
                    HStack {
                        Text("最後更新 " + (model.lastUpdated.map { Self.timeFormatter.string(from: $0) } ?? "—"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在讀取電池資料…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 320)
                }
            }
            .padding(20)
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}

struct ChargeGauge: View {
    let snapshot: BatterySnapshot

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 16)
                Circle()
                    .trim(from: 0, to: max(0.001, min(1, Double(snapshot.percentage) / 100.0)))
                    .stroke(gaugeColor, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    Text("\(snapshot.percentage)")
                        .font(.system(size: 46, weight: .semibold, design: .rounded))
                    Text("%").font(.title3).foregroundStyle(.secondary)
                }
            }
            .frame(width: 170, height: 170)
            Text(snapshot.stateText)
                .font(.headline)
            Text("剩餘 " + snapshot.remainingText)
                .font(.caption)
                .foregroundStyle(.secondary)
            if snapshot.mclSupported {
                Text("系統上限 " + (snapshot.chargeLimit.map { "\($0)%" } ?? "—"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
    }

    private var gaugeColor: Color {
        if snapshot.percentage <= 20 { return .red }
        if snapshot.isCharging { return .green }
        return .accentColor
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let unit: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 24, weight: .semibold, design: .rounded))
                Text(unit).font(.caption).foregroundStyle(.secondary)
            }
            Text(detail).font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
    }
}

struct LimitCard: View {
    let snapshot: BatterySnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("充電上限", systemImage: "lock.batteryblock")
                    .font(.headline)
                Spacer()
                Text(snapshot.mclSupported ? "系統原生 (MCL)" : "不支援")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(snapshot.chargeLimit.map { "\($0)" } ?? "—")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                Text("%").font(.title3).foregroundStyle(.secondary)
            }
            if !snapshot.availableLimits.isEmpty {
                HStack(spacing: 6) {
                    ForEach(snapshot.availableLimits, id: \.self) { value in
                        Text("\(value)%")
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(value == snapshot.chargeLimit ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.12)))
                    }
                }
            }
            Text("由 macOS 原生充電上限控制；Ampera 目前為唯讀顯示。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
    }
}

struct AdapterCard: View {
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
    }
}

struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption).monospacedDigit()
        }
    }
}

// MARK: - Health

struct HealthView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let snapshot = model.snapshot {
                    GroupBox("電池健康") {
                        HStack(spacing: 24) {
                            ZStack {
                                Circle()
                                    .stroke(Color.secondary.opacity(0.15), lineWidth: 14)
                                Circle()
                                    .trim(from: 0, to: max(0.001, min(1, snapshot.healthPercent / 100.0)))
                                    .stroke(healthColor(snapshot.healthPercent), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                VStack(spacing: 2) {
                                    Text(String(format: "%.1f", snapshot.healthPercent))
                                        .font(.system(size: 32, weight: .semibold, design: .rounded))
                                    Text("%").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 130, height: 130)

                            VStack(alignment: .leading, spacing: 8) {
                                InfoRow(label: "設計容量", value: "\(snapshot.designCapacity) mAh")
                                InfoRow(label: "目前滿充容量", value: "\(snapshot.maxCapacity) mAh")
                                InfoRow(label: "目前電量容量", value: "\(snapshot.currentCapacity) mAh")
                                InfoRow(label: "循環次數", value: "\(snapshot.cycleCount) 次")
                            }
                            Spacer()
                        }
                        .padding(8)
                    }
                    GroupBox("判讀說明") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("• 健康度 = 目前滿充容量 ÷ 設計容量。")
                            Text("• 循環次數 1000 次或健康度低於 80% 時，可考慮預約電池服務。")
                            Text("• 長時間維持 100% 與高溫會加速老化，建議日常維持 80%。")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                    }
                } else {
                    ProgressView().padding(40)
                }
            }
            .padding(20)
        }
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
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("近一小時電量") {
                    if model.history.count >= 2 {
                        Chart(model.history) { point in
                            LineMark(
                                x: .value("時間", point.timestamp),
                                y: .value("電量", point.percentage)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(Color.green)
                        }
                        .chartYScale(domain: 0...100)
                        .frame(height: 170)
                        .padding(6)
                    } else {
                        Text("正在收集資料（每 10 秒一筆）…")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 170)
                    }
                }
                if let snapshot = model.snapshot {
                    LimitCard(snapshot: snapshot)
                    GroupBox("充電狀態") {
                        VStack(alignment: .leading, spacing: 8) {
                            InfoRow(label: "狀態", value: snapshot.stateText)
                            InfoRow(label: "外接電源", value: snapshot.externalConnected ? "是" : "否")
                            InfoRow(label: "預估時間", value: snapshot.remainingText)
                            InfoRow(label: "系統負載", value: snapshot.systemLoadMilliwatts.map { String(format: "%.1f W", Double($0) / 1000.0) } ?? "—")
                        }
                        .padding(6)
                    }
                }
            }
            .padding(20)
        }
    }
}

// MARK: - About

struct AboutView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Ampera").font(.largeTitle.weight(.semibold))
                Text("macOS 充電保護與電池診斷儀表板").foregroundStyle(.secondary)
                Divider().padding(.vertical, 4)
                InfoRow(label: "版本", value: "0.1.0 (M1 唯讀儀表板)")
                InfoRow(label: "狀態", value: "充電控制尚未啟用（唯讀）")
                Divider().padding(.vertical, 4)
                Text("資料來源：IOKit AppleSmartBattery、IOKit AppleSMC（唯讀）、PowerUI 原生充電上限（唯讀）。所有資料僅留在本機。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
