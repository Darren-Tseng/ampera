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
        if args.contains("--charge-estimate") {
            printChargeEstimate()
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
                                        timedCharge: nil,
                                        chargeEstimate: .fallback,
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
        let chargeLearningPassed = chargeLearningCheck()
        let timedChargePassed = timedChargeCheck()
        let overrideDetectionPassed = overrideDetectionCheck()
        let chargeReminderPassed = chargeReminderCheck()

        printJSON([
            "sqlite_check": sqlitePassed ? "passed" : "failed",
            "schedule_check": schedulePassed ? "passed" : "failed",
            "calibration_check": calibrationPassed ? "passed" : "failed",
            "charge_learning_check": chargeLearningPassed ? "passed" : "failed",
            "timed_charge_check": timedChargePassed ? "passed" : "failed",
            "override_detection_check": overrideDetectionPassed ? "passed" : "failed",
            "charge_reminder_check": chargeReminderPassed ? "passed" : "failed",
            "event_count": events.count,
            "event_kind": event?.kind ?? NSNull(),
            "event_from": event?.fromLimit ?? NSNull(),
            "event_to": event?.toLimit ?? NSNull()
        ])
        exit(sqlitePassed && schedulePassed && calibrationPassed && chargeLearningPassed && timedChargePassed && overrideDetectionPassed && chargeReminderPassed ? 0 : 1)
    }

    /// 充電到 80% 提醒的狀態機檢查：只在跨越門檻且接著電源時觸發一次。
    private static func chargeReminderCheck() -> Bool {
        var detector = ChargeReminderDetector()
        // 1) 啟動時已在門檻以上（即使接著電源）不補發。
        guard detector.evaluate(percentage: 82, externalConnected: true) == false else { return false }
        // 2) 仍在門檻以上時不觸發。
        guard detector.evaluate(percentage: 83, externalConnected: true) == false else { return false }
        // 3) 掉回門檻以下重新武裝，但低於門檻本身不觸發。
        guard detector.evaluate(percentage: 79, externalConnected: true) == false else { return false }
        // 4) 接著電源充到 80% → 觸發。
        guard detector.evaluate(percentage: 80, externalConnected: true) else { return false }
        // 5) 同一輪充電不重複觸發。
        guard detector.evaluate(percentage: 81, externalConnected: true) == false else { return false }
        // 6) 掉回 79% 後再次充到 80% → 下一個充電週期可再提醒。
        guard detector.evaluate(percentage: 79, externalConnected: false) == false else { return false }
        guard detector.evaluate(percentage: 80, externalConnected: true) else { return false }
        // 7) 新啟動且已在 80%、或未接電源時不觸發。
        var fresh = ChargeReminderDetector()
        guard fresh.evaluate(percentage: 80, externalConnected: true) == false else { return false }
        var unplugged = ChargeReminderDetector()
        guard unplugged.evaluate(percentage: 79, externalConnected: false) == false else { return false }
        guard unplugged.evaluate(percentage: 80, externalConnected: false) == false else { return false }
        return true
    }

    /// 系統上限暫停／校正偵測（欄位型 + 行為型）的純邏輯檢查。
    private static func overrideDetectionCheck() -> Bool {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var detector = ChargeOverrideDetector()

        func snap(_ percentage: Int,
                  charging: Bool = true,
                  external: Bool = true,
                  power: Double = 12,
                  limit: Int? = 80,
                  effective: Int? = 80,
                  state: UInt64 = 1) -> BatterySnapshot {
            BatterySnapshot(timestamp: t0, percentage: percentage, isCharging: charging,
                            externalConnected: external, fullyCharged: false,
                            voltageMillivolts: 12_000, amperageMilliamps: 0, powerWatts: power,
                            temperatureCelsius: 30, cycleCount: 100, designCapacity: 5_000,
                            maxCapacity: 4_500, currentCapacity: 3_000, healthPercent: 90,
                            timeRemainingMinutes: nil, adapterWatts: 35,
                            adapterVoltageMillivolts: 20_000, adapterAmperageMilliamps: 1_500,
                            systemLoadMilliwatts: 7_000, chargeLimit: limit, mclSupported: true,
                            mclEnabled: true, mclEnabledState: state,
                            mclSupportsTemporaryDisable: true, effectiveChargeLimit: effective,
                            availableLimits: [80, 85, 90, 95, 100])
        }

        // 1) PowerUI 欄位型覆寫（有效上限 > 設定上限）立即判定。
        guard detector.evaluate(snapshot: snap(85, effective: 100), now: t0) == .active else { return false }
        // 2) 使用者自己「暫時解除上限」不算系統校正。
        guard detector.evaluate(snapshot: snap(85, effective: 100, state: 3), now: t0) == .inactive else { return false }
        // 3) 行為型覆寫：電量高於上限且仍在充電，需持續 60 秒才判定。
        guard detector.evaluate(snapshot: snap(81), now: t0) == .pending else { return false }
        guard detector.evaluate(snapshot: snap(81), now: t0.addingTimeInterval(59)) == .pending else { return false }
        guard detector.evaluate(snapshot: snap(81), now: t0.addingTimeInterval(60)) == .active else { return false }
        // 4) 停止充電（拔電或放電）後結束判定。
        guard detector.evaluate(snapshot: snap(81, charging: false, external: false, power: -7),
                                now: t0.addingTimeInterval(61)) == .inactive else { return false }
        // 5) 電量等於上限或在限內不觸發。
        guard detector.evaluate(snapshot: snap(80, power: 20), now: t0.addingTimeInterval(70)) == .inactive else { return false }
        guard detector.evaluate(snapshot: snap(79), now: t0.addingTimeInterval(71)) == .inactive else { return false }
        // 6) 100% 接電但不再充電（功率 <= 0.5W）不算覆寫。
        guard detector.evaluate(snapshot: snap(100, charging: false, external: true, power: 0),
                                now: t0.addingTimeInterval(72)) == .inactive else { return false }
        // 7) 100% 接電仍有微量充電（trickle）持續 60 秒 → 系統上限被暫停。
        guard detector.evaluate(snapshot: snap(100, charging: false, external: true, power: 2.4),
                                now: t0.addingTimeInterval(80)) == .pending else { return false }
        guard detector.evaluate(snapshot: snap(100, charging: false, external: true, power: 2.4),
                                now: t0.addingTimeInterval(140)) == .active else { return false }
        // 8) 使用者把上限設為 100% 或暫時解除 → 不觸發。
        guard detector.evaluate(snapshot: snap(100, power: 2.4, limit: 100, effective: 100),
                                now: t0.addingTimeInterval(200)) == .inactive else { return false }
        guard detector.evaluate(snapshot: snap(100, charging: false, power: 2.4, state: 3),
                                now: t0.addingTimeInterval(201)) == .inactive else { return false }
        return true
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

    // MARK: - Charge estimate / timed charge checks

    /// 用預設歷史資料庫輸出學到的兩段充電時間（唯讀，不更動系統設定）。
    private static func printChargeEstimate() {
        let now = Date()
        let lookbackDays = ChargeTimeLearner.lookbackDays
        let since = now.addingTimeInterval(-Double(lookbackDays) * 86_400)
        let store = HistoryStore()
        // 與 HistoryStore.chargeTimeEstimate 相同的查詢與樣本上限。
        let sourceSamples = store.samples(since: since, limit: 1_000_000).count
        let estimate = store.chargeTimeEstimate(lookbackDays: lookbackDays, now: now)
        printJSON([
            "below80_minutes_per_percent": rounded(estimate.below80MinutesPerPercent, places: 2),
            "below80_samples": estimate.below80SampleCount,
            "from80to100_minutes": rounded(estimate.minutes80To100, places: 2),
            "from80to100_samples": estimate.from80To100SampleCount,
            "lookback_days": lookbackDays,
            "source_samples": sourceSamples,
            "uses_fallback_below80": !estimate.hasBelow80Data,
            "uses_fallback_80to100": !estimate.has80To100Data
        ])
        exit(0)
    }

    /// 以十進位四捨五入成 NSDecimalNumber，避免 JSONSerialization 把 66.99 印成 66.989999999999995。
    private static func rounded(_ value: Double, places: Int) -> NSDecimalNumber {
        var input = Decimal(value)
        var result = Decimal()
        NSDecimalRound(&result, &input, places, .plain)
        return NSDecimalNumber(decimal: result)
    }

    /// 充電時間學習的純邏輯檢查（合成樣本，不依賴真實 DB）。
    private static func chargeLearningCheck() -> Bool {
        let base = Date(timeIntervalSince1970: 1_800_000_000)

        func point(_ offset: TimeInterval, _ percentage: Int, _ power: Double) -> HistoryPoint {
            HistoryPoint(timestamp: base.addingTimeInterval(offset),
                         percentage: percentage,
                         temperature: nil,
                         powerWatts: power)
        }

        // 1) 60% → 80% 花 30 分鐘（1.5 分/%、span 20）、power 20W、每 30 秒一筆；
        //    80% 停 10 分鐘 power 0；再由 80% → 100% 花 60 分鐘。
        var samples: [HistoryPoint] = []
        for step in 0...60 {
            let t = Double(step * 30)
            samples.append(point(t, Int(floor(60 + 20 * t / 1_800)), 20))
        }
        for step in 1...20 {
            samples.append(point(1_800 + Double(step * 30), 80, 0))
        }
        let secondStart: TimeInterval = 2_430
        for step in 0...120 {
            let t = Double(step * 30)
            samples.append(point(secondStart + t, Int(floor(80 + 20 * t / 3_600)), 20))
        }

        let learned = ChargeTimeLearner.learn(samples: samples)
        let mainPassed = abs(learned.below80MinutesPerPercent - 1.5) <= 0.01
            && learned.below80SampleCount == 1
            && abs(learned.minutes80To100 - 60) <= 0.2
            && learned.from80To100SampleCount == 1
            && learned.hasBelow80Data
            && learned.has80To100Data

        // 2) 空樣本 → fallback（1.5 分/%、70 分、count 0）。
        let empty = ChargeTimeLearner.learn(samples: [])
        let emptyPassed = empty == .fallback
            && abs(empty.below80MinutesPerPercent - 1.5) <= 0.0001
            && abs(empty.minutes80To100 - 70) <= 0.0001
            && empty.below80SampleCount == 0
            && empty.from80To100SampleCount == 0
            && !empty.hasBelow80Data
            && !empty.has80To100Data

        // 3) 太短的 episode（78% → 80% 只花 2 分鐘，span < 3）不採用 → fallback。
        var shortSamples: [HistoryPoint] = []
        for step in 0...4 {
            shortSamples.append(point(Double(step * 30), step == 4 ? 80 : 78, 20))
        }
        let short = ChargeTimeLearner.learn(samples: shortSamples)
        let shortPassed = short.below80SampleCount == 0
            && short.from80To100SampleCount == 0
            && abs(short.below80MinutesPerPercent - 1.5) <= 0.0001
            && abs(short.minutes80To100 - 70) <= 0.0001

        // 4) 短暫掉功率（60 秒 power 0、電量不變）必須被橋接，不中斷 episode：
        //    60→70 花 10 分鐘、70 停 60 秒、70→80 花 10 分鐘 → 21.5 分鐘 / span 20 = 1.075 分/%。
        var bridgedSamples: [HistoryPoint] = []
        for step in 0...20 {
            let t = Double(step * 30)
            bridgedSamples.append(point(t, Int(floor(60 + 10 * t / 600)), 20))
        }
        bridgedSamples.append(point(630, 70, 0))
        bridgedSamples.append(point(660, 70, 0))
        for step in 0...20 {
            let t = Double(step * 30)
            bridgedSamples.append(point(690 + t, Int(floor(70 + 10 * t / 600)), 20))
        }
        let bridged = ChargeTimeLearner.learn(samples: bridgedSamples)
        let bridgePassed = bridged.below80SampleCount == 1
            && abs(bridged.below80MinutesPerPercent - 1.075) <= 0.01

        // 5) 估計時間輔助函式。
        let helperPassed = abs(learned.minutesTo80(from: 60) - 30) <= 0.001
            && abs(learned.minutesTo80(from: 80)) <= 0.001
            && abs(learned.minutesTo80(from: 95)) <= 0.001
            && abs(learned.minutes80To100(from: 60) - 60) <= 0.001
            && abs(learned.minutes80To100(from: 70) - 60) <= 0.001
            && abs(learned.minutes80To100(from: 90) - 30) <= 0.001
            && abs(learned.minutes80To100(from: 100)) <= 0.001
            && abs(learned.minutesToFull(from: 60) - 90) <= 0.001
            && abs(learned.minutesToFull(from: 90) - 30) <= 0.001

        return mainPassed && emptyPassed && shortPassed && bridgePassed && helperPassed
    }

    /// 定時充滿規劃的純邏輯檢查（固定 Asia/Taipei 日期與 estimate 1.5 分/%、80→100 60 分）。
    private static func timedChargeCheck() -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        guard let timeZone = TimeZone(identifier: "Asia/Taipei") else { return false }
        calendar.timeZone = timeZone

        func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date? {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day,
                                               hour: hour, minute: minute, second: 0))
        }
        func same(_ lhs: Date, _ rhs: Date) -> Bool {
            abs(lhs.timeIntervalSince(rhs)) < 0.5
        }
        func approx(_ lhs: Double, _ rhs: Double) -> Bool {
            abs(lhs - rhs) < 0.001
        }

        let estimate = ChargeTimeEstimate(below80MinutesPerPercent: 1.5,
                                          below80SampleCount: 1,
                                          minutes80To100: 60,
                                          from80To100SampleCount: 1)

        guard let target = date(16, 13),
              let ten = date(16, 10),
              let eleven = date(16, 11),
              let elevenTwentyFive = date(16, 11, 25),
              let elevenThirty = date(16, 11, 30),
              let elevenFiftyFive = date(16, 11, 55),
              let twelve = date(16, 12),
              let twelveTen = date(16, 12, 10),
              let twelveThirty = date(16, 12, 30),
              let twelveFiftyFive = date(16, 12, 55),
              let thirteenThirty = date(16, 13, 30),
              let thirteenForty = date(16, 13, 40),
              let two = date(16, 14),
              let tomorrowTarget = date(17, 13) else { return false }

        // 1) target 13:00、now 10:00、pct 60、limit 80、buffer 0。
        let plan1 = TimedChargePlanner.plan(target: target,
                                            bufferMinutes: 0,
                                            protectionLimit: 80,
                                            currentPercentage: 60,
                                            externalConnected: false,
                                            estimate: estimate,
                                            now: ten)
        let check1 = same(plan1.planningDeadline, target)
            && approx(plan1.minutesBelow80, 30)
            && approx(plan1.minutes80To100, 60)
            && approx(plan1.totalMinutesFromNow, 90)
            && same(plan1.latestStartAt, elevenThirty)
            && same(plan1.releaseLimitAt, twelve)
            && same(plan1.expectedFullAt, target)
            && plan1.isOnTime
            && plan1.isBufferFeasible
            && plan1.currentPercentage == 60
            && plan1.protectionLimit == 80
            && approx(plan1.latenessMinutes, 0)

        // 2) 同上但 now 12:00（已超過最晚開始時間）：預估 13:30 充滿、晚 30 分。
        let plan2 = TimedChargePlanner.plan(target: target,
                                            bufferMinutes: 0,
                                            protectionLimit: 80,
                                            currentPercentage: 60,
                                            externalConnected: false,
                                            estimate: estimate,
                                            now: twelve)
        let check2 = same(plan2.latestStartAt, elevenThirty)
            && same(plan2.releaseLimitAt, twelve)
            && same(plan2.expectedFullAt, thirteenThirty)
            && !plan2.isOnTime
            && approx(plan2.latenessMinutes, 30)
            && !plan2.isBufferFeasible
            && approx(plan2.totalMinutesFromNow, 90)

        // 3) pct 80、limit 80、buffer 0。
        let plan3 = TimedChargePlanner.plan(target: target,
                                            bufferMinutes: 0,
                                            protectionLimit: 80,
                                            currentPercentage: 80,
                                            externalConnected: true,
                                            estimate: estimate,
                                            now: ten)
        let check3 = approx(plan3.minutesBelow80, 0)
            && approx(plan3.minutes80To100, 60)
            && approx(plan3.totalMinutesFromNow, 60)
            && same(plan3.latestStartAt, twelve)
            && same(plan3.releaseLimitAt, twelve)
            && same(plan3.expectedFullAt, target)
            && plan3.isOnTime
            && plan3.isBufferFeasible

        // 4) pct 90、limit 80、buffer 0：電量已高於保護上限，解除時間為最晚開始時間 12:30。
        let plan4 = TimedChargePlanner.plan(target: target,
                                            bufferMinutes: 0,
                                            protectionLimit: 80,
                                            currentPercentage: 90,
                                            externalConnected: true,
                                            estimate: estimate,
                                            now: ten)
        let check4 = approx(plan4.minutesBelow80, 0)
            && approx(plan4.minutes80To100, 30)
            && approx(plan4.totalMinutesFromNow, 30)
            && same(plan4.latestStartAt, twelveThirty)
            && same(plan4.releaseLimitAt, twelveThirty)
            && same(plan4.expectedFullAt, target)
            && plan4.isOnTime
            && plan4.isBufferFeasible

        // 5) buffer 5、pct 60、limit 80：planning 12:55、最晚開始 11:25、解除上限 11:55、預估充滿 12:55。
        let plan5 = TimedChargePlanner.plan(target: target,
                                            bufferMinutes: 5,
                                            protectionLimit: 80,
                                            currentPercentage: 60,
                                            externalConnected: false,
                                            estimate: estimate,
                                            now: ten)
        let check5 = same(plan5.planningDeadline, twelveFiftyFive)
            && approx(plan5.minutesBelow80, 30)
            && approx(plan5.minutes80To100, 60)
            && approx(plan5.totalMinutesFromNow, 90)
            && same(plan5.latestStartAt, elevenTwentyFive)
            && same(plan5.releaseLimitAt, elevenFiftyFive)
            && same(plan5.expectedFullAt, twelveFiftyFive)
            && plan5.bufferMinutes == 5
            && plan5.isOnTime
            && plan5.isBufferFeasible

        // 6) nextTarget：今天已過則明天。
        let sameDay = TimedChargePlanner.nextTarget(hour: 13, minute: 0, after: eleven, calendar: calendar)
        let nextDay = TimedChargePlanner.nextTarget(hour: 13, minute: 0, after: two, calendar: calendar)
        let check6 = same(sameDay, target) && same(nextDay, tomorrowTarget)

        // 7) 已解除上限（releasedAt != nil）：expectedFullAt = now + totalSeconds。
        let plan7 = TimedChargePlanner.plan(target: target,
                                            bufferMinutes: 0,
                                            protectionLimit: 80,
                                            currentPercentage: 60,
                                            externalConnected: true,
                                            estimate: estimate,
                                            now: ten,
                                            releasedAt: ten)
        let check7 = same(plan7.expectedFullAt, elevenThirty)
            && plan7.isBufferFeasible
            && plan7.isOnTime
            && approx(plan7.latenessMinutes, 0)
            && approx(plan7.totalMinutesFromNow, 90)

        // 8) 已解除上限但 now 12:10：預估 13:40 充滿（晚 40 分）、已無緩衝。
        let plan8 = TimedChargePlanner.plan(target: target,
                                            bufferMinutes: 0,
                                            protectionLimit: 80,
                                            currentPercentage: 60,
                                            externalConnected: true,
                                            estimate: estimate,
                                            now: twelveTen,
                                            releasedAt: twelve)
        let check8 = same(plan8.expectedFullAt, thirteenForty)
            && !plan8.isBufferFeasible
            && !plan8.isOnTime
            && approx(plan8.latenessMinutes, 40)
            && same(plan8.planningDeadline, target)

        return check1 && check2 && check3 && check4 && check5 && check6 && check7 && check8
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
            "target_limit": status.targetLimit ?? NSNull(),
            "current_charge_limit": status.currentChargeLimit ?? NSNull(),
            "effective_limit": status.effectiveLimit ?? NSNull(),
            "limit_overridden": {
                if let limit = status.limit, let effective = status.effectiveLimit {
                    return effective > limit
                }
                return false
            }(),
            "calibration_active": status.isCalibrationActive,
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
            "calibration_active": snapshot.isSystemCalibrationActive || snapshot.isChargingAboveConfiguredLimit,
            "charging_above_limit": snapshot.isChargingAboveConfiguredLimit,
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
