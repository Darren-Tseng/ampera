import SwiftUI
import Charts

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var glass: SystemGlassAppearance
    @State private var rangeDays = 7

    private var stats: [DailyBatteryStat] {
        Array(model.dailyStats.suffix(rangeDays))
    }

    private var averageTemperature: Double? {
        let values = stats.compactMap(\.avgTemperature)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private var maxTemperature: Double? {
        stats.compactMap(\.maxTemperature).max()
    }

    private var averagePower: Double? {
        guard !stats.isEmpty else { return nil }
        return stats.map(\.avgPowerWatts).reduce(0, +) / Double(stats.count)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                metricGrid
                percentageChartCard
                temperatureChartCard
                timelineCard
                exportCard
            }
            .padding(24)
            .frame(maxWidth: AmperaDesign.contentWidth)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("歷史與趨勢")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(rangeDays) 天電池趨勢")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                Text("資料每 10 秒取樣一次，統計以本機 SQLite 計算。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Picker("", selection: $rangeDays) {
                    Text("7 天").tag(7)
                    Text("30 天").tag(30)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 190)
            }
            Spacer(minLength: 12)
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 46))
                .foregroundStyle(Color.accentColor)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .amperaGlassPanel(cornerRadius: 30, tint: Color.accentColor.opacity(0.24))
    }

    // MARK: - Metrics

    private var metricGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12)],
                  spacing: 12) {
            MetricCard(systemImage: "internaldrive",
                       title: "累積樣本",
                       value: "\(model.dataSampleCount)",
                       unit: "筆",
                       detail: "最近 30 天",
                       tint: .blue)
            MetricCard(systemImage: "thermometer.medium",
                       title: "平均溫度",
                       value: averageTemperature.map { String(format: "%.1f", $0) } ?? "—",
                       unit: "°C",
                       detail: "\(rangeDays) 天平均",
                       tint: .orange)
            MetricCard(systemImage: "flame",
                       title: "最高溫度",
                       value: maxTemperature.map { String(format: "%.1f", $0) } ?? "—",
                       unit: "°C",
                       detail: "\(rangeDays) 天最高",
                       tint: .red)
            MetricCard(systemImage: "bolt.fill",
                       title: "平均功率",
                       value: averagePower.map { String(format: "%.1f", $0) } ?? "—",
                       unit: "W",
                       detail: "日平均再平均",
                       tint: .yellow)
        }
    }

    // MARK: - Charts

    private var percentageChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("每日電量區間", systemImage: "chart.bar.xaxis")
                    .font(.headline)
                Spacer()
                Text("範圍 + 平均")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if stats.count >= 2 {
                Chart(stats) { stat in
                    AreaMark(
                        x: .value("日期", stat.day, unit: .day),
                        yStart: .value("最低", stat.minPercentage),
                        yEnd: .value("最高", stat.maxPercentage)
                    )
                    .foregroundStyle(
                        LinearGradient(colors: [Color.accentColor.opacity(0.35), Color.accentColor.opacity(0.06)],
                                       startPoint: .top,
                                       endPoint: .bottom)
                    )
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("日期", stat.day, unit: .day),
                        y: .value("平均", stat.avgPercentage)
                    )
                    .foregroundStyle(Color.accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.catmullRom)
                }
                .chartYScale(domain: 0...100)
                .frame(height: 200)
            } else {
                Text("資料累積中（至少需要 2 天）…")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .padding(18)
        .amperaCard(cornerRadius: 22)
    }

    private var temperatureChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("每日電池溫度", systemImage: "thermometer.medium")
                    .font(.headline)
                Spacer()
                Text("平均 / 最高")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if stats.count >= 2 {
                Chart(stats) { stat in
                    if let average = stat.avgTemperature {
                        LineMark(
                            x: .value("日期", stat.day, unit: .day),
                            y: .value("平均", average)
                        )
                        .foregroundStyle(Color.orange)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.catmullRom)
                    }
                    if let maxValue = stat.maxTemperature {
                        LineMark(
                            x: .value("日期", stat.day, unit: .day),
                            y: .value("最高", maxValue)
                        )
                        .foregroundStyle(Color.orange.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .interpolationMethod(.catmullRom)
                    }
                }
                .chartYScale(domain: 20...50)
                .frame(height: 170)
            } else {
                Text("資料累積中…")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 170)
            }
        }
        .padding(18)
        .amperaCard(cornerRadius: 22)
    }

    // MARK: - Timeline

    private var timelineCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("事件時間軸", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                Spacer()
                Text("最近 \(min(model.events.count, 20)) 筆")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if model.events.isEmpty {
                Text("尚無事件。插拔電源、排程切換、上限變更都會記錄在這裡。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.events.prefix(20).enumerated()), id: \.element.id) { index, event in
                        eventRow(event)
                        if index < min(model.events.count, 20) - 1 {
                            Divider().opacity(0.3)
                        }
                    }
                }
            }
        }
        .padding(18)
        .amperaCard(cornerRadius: 22)
    }

    private func eventRow(_ event: ChargeEvent) -> some View {
        let style = style(for: event)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: style.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(style.color)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(event.kindTitle)
                        .font(.caption.weight(.medium))
                    if event.fromLimit != nil || event.toLimit != nil {
                        Text("\(event.fromLimit.map { "\($0)%" } ?? "—") → \(event.toLimit.map { "\($0)%" } ?? "—")")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    if !event.success {
                        StatusPill(text: "失敗", color: .red)
                    }
                }
                Text(event.message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(Self.timeFormatter.string(from: event.timestamp))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 7)
    }

    private func style(for event: ChargeEvent) -> (icon: String, color: Color) {
        switch event.kind {
        case "power_connected": return ("bolt.fill", .green)
        case "power_disconnected": return ("bolt.slash", .secondary)
        case "schedule": return ("calendar.badge.clock", .blue)
        case "top_up": return ("airplane.departure", .orange)
        case "top_up_expired": return ("arrow.uturn.backward.circle", .green)
        case "timed_charge_hold": return ("hourglass", .blue)
        case "timed_charge": return ("clock.badge.checkmark", .orange)
        case "timed_charge_complete": return ("checkmark.circle.fill", .green)
        case "timed_charge_expired": return ("arrow.uturn.backward.circle", .blue)
        case "temporarily_disable": return ("bolt.slash.circle", .orange)
        case "restore_100": return ("battery.100", .green)
        case "reapply_limit": return ("arrow.uturn.backward.circle", .blue)
        case "set_limit": return ("slider.horizontal.3", .blue)
        case "system_override": return ("exclamationmark.triangle.fill", .orange)
        case "system_override_ended": return ("checkmark.shield", .green)
        case "charge_reminder": return ("bell.badge.fill", .green)
        default: return ("circle.fill", .secondary)
        }
    }

    // MARK: - Export

    private var exportCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("匯出", systemImage: "square.and.arrow.up")
                .font(.headline)
            Text("匯出最近 \(rangeDays) 天的資料；匯出內容只包含本機紀錄。")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button {
                    ExportService.saveSamplesCSV(model.makeExportDataset(days: rangeDays))
                } label: {
                    Label("歷史 CSV", systemImage: "tablecells")
                }
                .buttonStyle(.bordered)

                Button {
                    ExportService.saveEventsCSV(model.makeExportDataset(days: rangeDays))
                } label: {
                    Label("事件 CSV", systemImage: "list.bullet")
                }
                .buttonStyle(.bordered)

                Button {
                    ExportService.saveJSON(model.makeExportDataset(days: rangeDays))
                } label: {
                    Label("摘要 JSON", systemImage: "curlybraces")
                }
                .buttonStyle(.bordered)

                Button {
                    ExportService.saveReportPDF(model.makeExportDataset(days: rangeDays))
                } label: {
                    Label("健檢報告 PDF", systemImage: "doc.richtext")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .amperaCard(cornerRadius: 22)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter
    }()
}
