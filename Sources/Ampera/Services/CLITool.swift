import Foundation
import AppKit
import Darwin

/// 開發 / 驗收用的命令列入口。只在行程啟動時執行，不影響 App 正常啟動。
enum CLITool {
    /// 回傳 true 表示命令已處理，呼叫端應立即結束行程。
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard args.count > 1 else { return false }

        if args.contains("--dump") {
            DumpTool.run()
            return true
        }
        if args.contains("--mcl-status") {
            printMCLStatus()
            return true
        }
        if args.contains("--self-check") {
            selfCheck()
            return true
        }
        if args.contains("--login-item-status") {
            printLoginItemStatus()
            return true
        }
        if args.contains("--login-item-test") {
            loginItemTest()
            return true
        }
        if args.contains("--login-item-enable") {
            setLoginItem(true)
            return true
        }
        if args.contains("--login-item-disable") {
            setLoginItem(false)
            return true
        }
        if let index = args.firstIndex(of: "--set-limit"), index + 1 < args.count {
            applyLimit(args[index + 1])
            return true
        }
        if args.contains("--restore-limit") {
            applyLimit("100")
            return true
        }
        if args.contains("--temporarily-disable") {
            temporarilyDisable()
            return true
        }
        if let index = args.firstIndex(of: "--export-demo"), index + 1 < args.count {
            exportDemo(directory: args[index + 1])
            return true
        }
        if let index = args.firstIndex(of: "--render-preview"), index + 1 < args.count {
            _ = NSApplication.shared
            NSApplication.shared.setActivationPolicy(.prohibited)
            PreviewRenderer.run(outputDirectory: args[index + 1])
            return true
        }
        return false
    }

    // MARK: - Login item

    private static func printLoginItemStatus() {
        MainActor.assumeIsolated {
            let service = LoginItemService()
            printJSON([
                "launch_at_login": service.state.isEnabled,
                "status": service.state.description,
                "bundle": Bundle.main.bundlePath
            ])
            exit(0)
        }
    }

    /// 設定登入項目（供安裝 / 自動化使用；需從 /Applications 的 App bundle 執行）。
    private static func setLoginItem(_ enabled: Bool) {
        MainActor.assumeIsolated {
            let service = LoginItemService()
            let before = service.state
            let error = service.setEnabled(enabled)
            let after = service.state
            printJSON([
                "before": before.description,
                "requested": enabled,
                "error": error ?? NSNull(),
                "after": after.description,
                "launch_at_login": after.isEnabled
            ])
            exit(after.isEnabled == enabled ? 0 : 1)
        }
    }

    /// 測試註冊 / 取消註冊（會立即還原；若系統拒絕會回報原因）。
    private static func loginItemTest() {
        MainActor.assumeIsolated {
            let service = LoginItemService()
            let before = service.state
            let registerError = service.setEnabled(true)
            let afterRegister = service.state
            let unregisterError = service.setEnabled(false)
            let afterUnregister = service.state
            printJSON([
                "before": before.description,
                "register_error": registerError ?? NSNull(),
                "after_register": afterRegister.description,
                "unregister_error": unregisterError ?? NSNull(),
                "after_unregister": afterUnregister.description
            ])
            exit(0)
        }
    }

    // MARK: - Export demo

    /// 用預覽資料輸出 CSV / JSON / PDF，驗證匯出格式（不讀取系統資料）。
    private static func exportDemo(directory: String) {
        MainActor.assumeIsolated {
            let url = URL(fileURLWithPath: directory, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let dataset = ExportDataset(generatedAt: Date(),
                                        rangeDays: 7,
                                        snapshot: BatterySnapshot.preview,
                                        dailyStats: DailyBatteryStat.previewWeek,
                                        events: ChargeEvent.preview,
                                        samples: HistoryPoint.preview,
                                        schedule: ChargeSchedule(enabled: true,
                                                                 fallbackLimit: 100,
                                                                 rules: [ScheduleRule()]),
                                        topUp: TopUpSession(deadline: Date().addingTimeInterval(7_200),
                                                            previousLimit: 80,
                                                            startedAt: Date()),
                                        calibration: CalibrationPlan(mode: .automatic,
                                                                     weekday: 1,
                                                                     minutes: 21 * 60,
                                                                     durationMinutes: 180))
            try? Data(ExportService.makeSamplesCSV(dataset).utf8)
                .write(to: url.appendingPathComponent("samples.csv"))
            try? Data(ExportService.makeEventsCSV(dataset).utf8)
                .write(to: url.appendingPathComponent("events.csv"))
            try? ExportService.makeJSON(dataset)
                .write(to: url.appendingPathComponent("summary.json"))
            if let pdf = ExportService.makeReportPDF(dataset) {
                try? pdf.write(to: url.appendingPathComponent("report.pdf"))
            }
            print("已輸出匯出範例到 \(url.path)")
            exit(0)
        }
    }

    // MARK: - Self check

    /// 不碰系統設定的自我檢查：SQLite 事件表寫入 / 讀回。
    private static func selfCheck() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ampera-selfcheck-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = HistoryStore(databaseURL: directory.appendingPathComponent("check.sqlite"))
        store.insertChargeEvent(kind: "set_limit", fromLimit: 100, toLimit: 85, success: true, message: "self-check")
        let events = store.recentChargeEvents()
        let event = events.first
        let sqlitePassed = event != nil
            && event?.kind == "set_limit"
            && event?.fromLimit == 100
            && event?.toLimit == 85
            && event?.success == true
            && event?.message == "self-check"

        let schedulePassed = scheduleEngineCheck()
        let calibrationPassed = calibrationPlanCheck()

        printJSON([
            "sqlite_check": sqlitePassed ? "passed" : "failed",
            "schedule_check": schedulePassed ? "passed" : "failed",
            "calibration_check": calibrationPassed ? "passed" : "failed",
            "event_count": events.count,
            "event_kind": event?.kind ?? NSNull(),
            "event_from": event?.fromLimit ?? NSNull(),
            "event_to": event?.toLimit ?? NSNull()
        ])
        exit(sqlitePassed && schedulePassed && calibrationPassed ? 0 : 1)
    }

    /// 排程引擎的純邏輯檢查（固定日期，不受執行時間影響）。
    private static func scheduleEngineCheck() -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        guard let timeZone = TimeZone(identifier: "Asia/Taipei") else { return false }
        calendar.timeZone = timeZone

        func date(_ month: Int, _ day: Int, _ hour: Int) -> Date? {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))
        }

        let weekdayRule = ScheduleRule(days: [2, 3, 4, 5, 6],
                                       startMinutes: 8 * 60,
                                       endMinutes: 19 * 60,
                                       limit: 80)
        let weekdaySchedule = ChargeSchedule(enabled: true, fallbackLimit: 100, rules: [weekdayRule])

        // 週五（Calendar weekday 6）22:00–週六 07:00。
        let overnightRule = ScheduleRule(days: [6],
                                         startMinutes: 22 * 60,
                                         endMinutes: 7 * 60,
                                         limit: 85)
        let overnightSchedule = ChargeSchedule(enabled: true, fallbackLimit: 100, rules: [overnightRule])

        // 2026-12-10 是週四、2026-12-12 是週六。
        guard let thursday10 = date(12, 10, 10),
              let thursday21 = date(12, 10, 21),
              let saturday10 = date(12, 12, 10),
              let saturday2 = date(12, 12, 2),
              let friday23 = date(12, 11, 23) else { return false }

        var disabled = weekdaySchedule
        disabled.enabled = false

        return ScheduleEngine.desiredLimit(for: thursday10, schedule: weekdaySchedule, calendar: calendar) == 80
            && ScheduleEngine.desiredLimit(for: thursday21, schedule: weekdaySchedule, calendar: calendar) == 100
            && ScheduleEngine.desiredLimit(for: saturday10, schedule: weekdaySchedule, calendar: calendar) == 100
            && ScheduleEngine.desiredLimit(for: saturday2, schedule: overnightSchedule, calendar: calendar) == 85
            && ScheduleEngine.desiredLimit(for: friday23, schedule: overnightSchedule, calendar: calendar) == 85
            && ScheduleEngine.desiredLimit(for: thursday10, schedule: disabled, calendar: calendar) == nil
    }

    /// 每週校準充滿的純邏輯檢查（固定日期、Asia/Taipei）。
    private static func calibrationPlanCheck() -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        guard let timeZone = TimeZone(identifier: "Asia/Taipei") else { return false }
        calendar.timeZone = timeZone

        var plan = CalibrationPlan(mode: .automatic,
                                   weekday: 1, // 週日
                                   minutes: 21 * 60,
                                   durationMinutes: 180)

        func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date? {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day,
                                               hour: hour, minute: minute))
        }

        // 2026-12-13 是週日。
        guard let sundayMorning = date(12, 13, 20),
              let sundayDue = date(12, 13, 21, 30),
              let sundayLate = date(12, 13, 23, 30),
              let mondayEarly = date(12, 14, 4),
              let nextWeekProbe = date(12, 20, 10),
              let nextSunday = date(12, 20, 21) else { return false }

        let next = plan.nextOccurrence(after: sundayMorning, calendar: calendar)
        let nextMatches = next == date(12, 13, 21)

        // 21:30 已到時間、尚未處理 → 應觸發；標記後不再重複。
        let dueBefore = plan.dueOccurrence(now: sundayDue, calendar: calendar) != nil
        plan.lastTriggeredAt = date(12, 13, 21)
        let dueAfter = plan.dueOccurrence(now: sundayDue, calendar: calendar) == nil

        // 23:30 仍在 6 小時寬限內；隔天 04:00 已超過寬限，不補做。
        var untouched = plan
        untouched.lastTriggeredAt = nil
        let withinGrace = untouched.dueOccurrence(now: sundayLate, calendar: calendar) != nil
        let beyondGrace = untouched.dueOccurrence(now: mondayEarly, calendar: calendar) == nil
        let nextWeek = plan.nextOccurrence(after: nextWeekProbe, calendar: calendar) == nextSunday

        // 關閉模式不應觸發。
        var offPlan = plan
        offPlan.mode = .off
        let offSilent = offPlan.dueOccurrence(now: sundayDue, calendar: calendar) == nil

        return nextMatches && dueBefore && dueAfter && withinGrace && beyondGrace
            && nextWeek && offSilent
    }

    // MARK: - MCL commands

    private static func printMCLStatus() {
        guard let status = MCLReader.read() else {
            printJSON(["error": "讀取不到 MCL 狀態"])
            exit(1)
        }
        printJSON([
            "supported": status.supported,
            "enabled": status.enabled,
            "enabled_state": status.enabledState,
            "temporarily_disabled": status.temporarilyDisabled,
            "supports_temporary_disable": status.supportsTemporaryDisable,
            "limit": status.limit ?? NSNull(),
            "effective_limit": status.effectiveLimit ?? NSNull(),
            "limit_overridden": {
                if let limit = status.limit, let effective = status.effectiveLimit {
                    return effective > limit
                }
                return false
            }(),
            "available_limits": status.availableLimits
        ])
        exit(0)
    }

    private static func applyLimit(_ rawValue: String) {
        guard let target = Int(rawValue) else {
            printJSON(["error": "上限必須是整數：\(rawValue)"])
            exit(2)
        }
        guard let status = MCLReader.read() else {
            printJSON(["error": "讀取不到 MCL 狀態"])
            exit(1)
        }
        guard status.supported else {
            printJSON(["error": "此系統不支援原生充電上限"])
            exit(1)
        }
        guard target == 100 || status.availableLimits.contains(target) else {
            printJSON(["error": "系統不支援 \(target)% 的上限", "available_limits": status.availableLimits])
            exit(2)
        }
        let kind: ChargeChangeKind = target >= 100 ? .restoreDefault : .setLimit
        let outcome = ChargingController.setLimitSynchronously(target, from: status.limit, kind: kind)
        printOutcome(outcome)
        exit(outcome.success ? 0 : 1)
    }

    private static func temporarilyDisable() {
        guard let status = MCLReader.read() else {
            printJSON(["error": "讀取不到 MCL 狀態"])
            exit(1)
        }
        guard status.supported, status.supportsTemporaryDisable else {
            printJSON(["error": "此系統不支援暫時解除充電上限"])
            exit(1)
        }
        guard let limit = status.limit, limit < 100 else {
            printJSON(["error": "目前沒有限制中的上限", "limit": status.limit ?? NSNull()])
            exit(1)
        }
        let outcome = ChargingController.temporarilyDisableSynchronously(from: limit)
        printOutcome(outcome)
        exit(outcome.success ? 0 : 1)
    }

    private static func printOutcome(_ outcome: ChargeControlOutcome) {
        printJSON([
            "success": outcome.success,
            "kind": outcome.kind.rawValue,
            "from_limit": outcome.fromLimit ?? NSNull(),
            "target_limit": outcome.targetLimit ?? NSNull(),
            "verified_limit": outcome.verifiedLimit ?? NSNull(),
            "message": outcome.message,
            "detail": outcome.detail ?? NSNull()
        ])
    }

    static func printJSON(_ object: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object,
                                                     options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            print("{\"error\": \"無法輸出 JSON\"}")
            return
        }
        print(text)
    }
}

enum DumpTool {
    static func run() {
        guard let snapshot = BatteryReader.read() else {
            print("{\"error\": \"no battery data\"}")
            return
        }
        let dictionary: [String: Any] = [
            "percentage": snapshot.percentage,
            "is_charging": snapshot.isCharging,
            "external_connected": snapshot.externalConnected,
            "fully_charged": snapshot.fullyCharged,
            "voltage_mv": snapshot.voltageMillivolts,
            "amperage_ma": snapshot.amperageMilliamps,
            "power_w": snapshot.powerWatts,
            "temperature_c": snapshot.temperatureCelsius ?? NSNull(),
            "cycle_count": snapshot.cycleCount,
            "design_capacity_mah": snapshot.designCapacity,
            "max_capacity_mah": snapshot.maxCapacity,
            "current_capacity_mah": snapshot.currentCapacity,
            "health_percent": snapshot.healthPercent,
            "time_remaining_min": snapshot.timeRemainingMinutes ?? NSNull(),
            "adapter_watts": snapshot.adapterWatts ?? NSNull(),
            "adapter_voltage_mv": snapshot.adapterVoltageMillivolts ?? NSNull(),
            "adapter_current_ma": snapshot.adapterAmperageMilliamps ?? NSNull(),
            "system_load_mw": snapshot.systemLoadMilliwatts ?? NSNull(),
            "charge_limit": snapshot.chargeLimit ?? NSNull(),
            "effective_charge_limit": snapshot.effectiveChargeLimit ?? NSNull(),
            "charge_limit_overridden": snapshot.isChargeLimitOverridden,
            "mcl_supported": snapshot.mclSupported,
            "mcl_enabled": snapshot.mclEnabled,
            "mcl_enabled_state": snapshot.mclEnabledState,
            "mcl_temporarily_disabled": snapshot.mclTemporarilyDisabled,
            "available_limits": snapshot.availableLimits,
            "state": snapshot.stateText
        ]
        CLITool.printJSON(dictionary)
    }
}