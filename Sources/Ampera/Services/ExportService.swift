import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// 匯出用的資料快照（與 UI 解耦，方便測試與重用）。
struct ExportDataset {
    let generatedAt: Date
    let rangeDays: Int
    let snapshot: BatterySnapshot?
    let dailyStats: [DailyBatteryStat]
    let events: [ChargeEvent]
    let samples: [HistoryPoint]
    let schedule: ChargeSchedule
    let topUp: TopUpSession?
    let timedCharge: TimedChargeSession?
    let chargeEstimate: ChargeTimeEstimate
    let calibration: CalibrationPlan
}

enum ExportService {
    // MARK: - 對外（儲存面板）

    @MainActor
    static func saveSamplesCSV(_ data: ExportDataset) {
        save(data: Data(makeSamplesCSV(data).utf8),
             suggestedName: "Ampera-歷史-\(stamp()).csv",
             extension: "csv")
    }

    @MainActor
    static func saveEventsCSV(_ data: ExportDataset) {
        save(data: Data(makeEventsCSV(data).utf8),
             suggestedName: "Ampera-事件-\(stamp()).csv",
             extension: "csv")
    }

    @MainActor
    static func saveJSON(_ data: ExportDataset) {
        save(data: makeJSON(data),
             suggestedName: "Ampera-摘要-\(stamp()).json",
             extension: "json")
    }

    @MainActor
    static func saveReportPDF(_ data: ExportDataset) {
        guard let pdf = makeReportPDF(data) else { return }
        save(data: pdf, suggestedName: "Ampera-健檢報告-\(stamp()).pdf", extension: "pdf")
    }

    // MARK: - 產生內容

    static func makeSamplesCSV(_ data: ExportDataset) -> String {
        var lines = ["timestamp,percentage,temperature_c,power_w"]
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        for point in data.samples {
            let temperature = point.temperature.map { String(format: "%.2f", $0) } ?? ""
            lines.append("\(formatter.string(from: point.timestamp)),\(point.percentage),\(temperature),\(String(format: "%.2f", point.powerWatts))")
        }
        return lines.joined(separator: "\n")
    }

    static func makeEventsCSV(_ data: ExportDataset) -> String {
        var lines = ["timestamp,kind,from_limit,to_limit,success,message"]
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        for event in data.events {
            let from = event.fromLimit.map(String.init) ?? ""
            let to = event.toLimit.map(String.init) ?? ""
            lines.append("\(formatter.string(from: event.timestamp)),\(csvEscape(event.kind)),\(from),\(to),\(event.success ? 1 : 0),\(csvEscape(event.message))")
        }
        return lines.joined(separator: "\n")
    }

    static func makeJSON(_ data: ExportDataset) -> Data {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        var root: [String: Any] = [
            "generated_at": formatter.string(from: data.generatedAt),
            "range_days": data.rangeDays,
            "schedule_enabled": data.schedule.enabled,
            "schedule_rules": data.schedule.rules.map { rule in
                [
                    "days": rule.days.sorted(),
                    "start_minutes": rule.startMinutes,
                    "end_minutes": rule.endMinutes,
                    "limit": rule.limit,
                    "enabled": rule.enabled
                ] as [String: Any]
            },
            "daily_stats": data.dailyStats.map { stat in
                [
                    "day": stat.id,
                    "min_percentage": stat.minPercentage,
                    "max_percentage": stat.maxPercentage,
                    "avg_percentage": stat.avgPercentage,
                    "avg_temperature_c": stat.avgTemperature ?? NSNull(),
                    "max_temperature_c": stat.maxTemperature ?? NSNull(),
                    "avg_power_w": stat.avgPowerWatts,
                    "sample_count": stat.sampleCount
                ] as [String: Any]
            },
            "events": data.events.map { event in
                [
                    "timestamp": formatter.string(from: event.timestamp),
                    "kind": event.kind,
                    "from_limit": event.fromLimit ?? NSNull(),
                    "to_limit": event.toLimit ?? NSNull(),
                    "success": event.success,
                    "message": event.message
                ] as [String: Any]
            }
        ]

        if let snapshot = data.snapshot {
            root["battery"] = [
                "percentage": snapshot.percentage,
                "state": snapshot.stateText,
                "health_percent": snapshot.healthPercent,
                "cycle_count": snapshot.cycleCount,
                "design_capacity_mah": snapshot.designCapacity,
                "max_capacity_mah": snapshot.maxCapacity,
                "current_capacity_mah": snapshot.currentCapacity,
                "temperature_c": snapshot.temperatureCelsius ?? NSNull(),
                "voltage_mv": snapshot.voltageMillivolts,
                "amperage_ma": snapshot.amperageMilliamps,
                "power_w": snapshot.powerWatts,
                "charge_limit": snapshot.chargeLimit ?? NSNull(),
                "external_connected": snapshot.externalConnected
            ] as [String: Any]
        }

        if let topUp = data.topUp {
            root["top_up"] = [
                "deadline": formatter.string(from: topUp.deadline),
                "previous_limit": topUp.previousLimit,
                "started_at": formatter.string(from: topUp.startedAt)
            ] as [String: Any]
        }

        if let timedCharge = data.timedCharge {
            root["timed_charge"] = [
                "target": formatter.string(from: timedCharge.target),
                "previous_limit": timedCharge.previousLimit,
                "buffer_minutes": timedCharge.bufferMinutes,
                "created_at": formatter.string(from: timedCharge.createdAt),
                "released_at": timedCharge.releasedAt.map { formatter.string(from: $0) } ?? NSNull()
            ] as [String: Any]
        }

        root["charge_time_estimate"] = [
            "below80_minutes_per_percent": data.chargeEstimate.below80MinutesPerPercent,
            "below80_samples": data.chargeEstimate.below80SampleCount,
            "from80to100_minutes": data.chargeEstimate.minutes80To100,
            "from80to100_samples": data.chargeEstimate.from80To100SampleCount,
            "uses_fallback_below80": !data.chargeEstimate.hasBelow80Data,
            "uses_fallback_80to100": !data.chargeEstimate.has80To100Data
        ] as [String: Any]

        root["calibration_plan"] = [
            "enabled": data.calibration.isEnabled,
            "mode": data.calibration.mode.rawValue,
            "weekday": data.calibration.weekday,
            "time": data.calibration.timeText,
            "duration_minutes": data.calibration.durationMinutes,
            "last_triggered_at": data.calibration.lastTriggeredAt.map { formatter.string(from: $0) } ?? NSNull()
        ] as [String: Any]

        return (try? JSONSerialization.data(withJSONObject: root,
                                            options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    @MainActor
    static func makeReportPDF(_ data: ExportDataset) -> Data? {
        let size = CGSize(width: 595, height: 842) // A4 @ 72 dpi
        let report = ReportDocument(data: data).frame(width: size.width, height: size.height)
        let hosting = NSHostingView(rootView: report)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()
        return hosting.dataWithPDF(inside: hosting.bounds)
    }

    // MARK: - Private

    private static func save(data: Data, suggestedName: String, extension ext: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        if let type = UTType(filenameExtension: ext) {
            panel.allowedContentTypes = [type]
        }
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? data.write(to: url)
    }

    private static func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return formatter.string(from: Date())
    }
}

// MARK: - PDF 報告版面

struct ReportDocument: View {
    let data: ExportDataset

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd HH:mm"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            batterySection
            capacitySection
            trendSection
            eventSection
            Spacer(minLength: 0)
            footer
        }
        .padding(34)
        .frame(width: 595, height: 842, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(Color.black)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Ampera 電池健檢報告")
                    .font(.system(size: 22, weight: .semibold))
                Text("Ampera（安培拉）· macOS 充電保護與電池診斷")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.black.opacity(0.6))
            }
            Spacer()
            Text(Self.dateFormatter.string(from: data.generatedAt))
                .font(.system(size: 10))
                .foregroundStyle(Color.black.opacity(0.6))
        }
    }

    private var batterySection: some View {
        sectionBox("電池現況") {
            if let snapshot = data.snapshot {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                    metric("電量", "\(snapshot.percentage)%")
                    metric("狀態", snapshot.stateText)
                    metric("健康度", String(format: "%.1f%%", snapshot.healthPercent))
                    metric("循環次數", "\(snapshot.cycleCount) 次")
                    metric("電池溫度", snapshot.temperatureCelsius.map { String(format: "%.1f°C", $0) } ?? "—")
                    metric("充電上限", snapshot.limitSummary)
                    metric("電壓", String(format: "%.2f V", Double(snapshot.voltageMillivolts) / 1000))
                    metric("電流", String(format: "%.2f A", Double(snapshot.amperageMilliamps) / 1000))
                    metric("即時功率", String(format: "%.1f W", snapshot.powerWatts))
                }
            } else {
                Text("無即時資料").font(.system(size: 10))
            }
        }
    }

    private var capacitySection: some View {
        sectionBox("容量") {
            if let snapshot = data.snapshot {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                    metric("設計容量", "\(snapshot.designCapacity) mAh")
                    metric("滿充容量", "\(snapshot.maxCapacity) mAh")
                    metric("目前容量", "\(snapshot.currentCapacity) mAh")
                }
            }
        }
    }

    private var trendSection: some View {
        sectionBox("每日趨勢（最近 7 天）") {
            let rows = Array(data.dailyStats.suffix(7))
            if rows.isEmpty {
                Text("資料累積中").font(.system(size: 10))
            } else {
                VStack(spacing: 6) {
                    HStack {
                        Text("日期").frame(width: 70, alignment: .leading)
                        Text("電量區間").frame(width: 110, alignment: .leading)
                        Text("平均溫度").frame(width: 90, alignment: .leading)
                        Text("樣本數").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.55))
                    ForEach(rows) { stat in
                        HStack {
                            Text(Self.dayFormatter.string(from: stat.day)).frame(width: 70, alignment: .leading)
                            Text("\(stat.minPercentage)–\(stat.maxPercentage)%").frame(width: 110, alignment: .leading)
                            Text(stat.avgTemperature.map { String(format: "%.1f°C", $0) } ?? "—").frame(width: 90, alignment: .leading)
                            Text("\(stat.sampleCount)").frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.system(size: 10))
                    }
                }
            }
        }
    }

    private var eventSection: some View {
        sectionBox("最近事件") {
            let rows = Array(data.events.prefix(6))
            if rows.isEmpty {
                Text("尚無事件").font(.system(size: 10))
            } else {
                VStack(spacing: 5) {
                    ForEach(rows) { event in
                        HStack(alignment: .top) {
                            Text(Self.dateFormatter.string(from: event.timestamp))
                                .frame(width: 110, alignment: .leading)
                            Text(event.kindTitle)
                                .frame(width: 80, alignment: .leading)
                            Text(event.message)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(1)
                        }
                        .font(.system(size: 10))
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Text("由 Ampera 於本機產生 · 資料未上傳")
                .font(.system(size: 8))
                .foregroundStyle(Color.black.opacity(0.5))
            Spacer()
            Text("Ampera 0.5.2")
                .font(.system(size: 8))
                .foregroundStyle(Color.black.opacity(0.5))
        }
    }

    private func sectionBox<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.black.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 8)).foregroundStyle(Color.black.opacity(0.55))
            Text(value).font(.system(size: 11, weight: .medium))
        }
    }
}
