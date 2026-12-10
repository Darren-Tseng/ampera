import Foundation
import Combine

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snapshot: BatterySnapshot?
    @Published private(set) var history: [HistoryPoint] = []
    @Published private(set) var events: [ChargeEvent] = []
    @Published private(set) var dailyStats: [DailyBatteryStat] = []
    @Published private(set) var dataSampleCount = 0
    @Published private(set) var lastFullChargeAt: Date?
    @Published private(set) var schedule: ChargeSchedule
    @Published private(set) var topUp: TopUpSession?
    @Published private(set) var calibrationPlan: CalibrationPlan
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isApplyingLimit = false
    @Published private(set) var controlMessage: String?
    @Published private(set) var controlMessageIsError = false
    @Published private(set) var lastProtectionLimit: Int
    @Published var notificationsEnabled: Bool {
        didSet {
            notifications.isEnabled = notificationsEnabled
            if notificationsEnabled {
                Task { await notifications.requestAuthorizationIfNeeded() }
            }
        }
    }

    let notifications = NotificationService()
    let loginItem: LoginItemService
    @Published var showOnboarding: Bool
    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var loginItemState: LoginItemService.State
    private let controller = ChargingController()
    private lazy var store = HistoryStore()
    private var timer: Timer?
    private var tickCount = 0
    private var messageTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard
    private static let lastProtectionLimitKey = "lastProtectionLimit"
    private static let onboardingKey = "hasCompletedOnboarding"
    private static let lastFullChargeKey = "lastFullChargeAt"

    private var lastManualLimitChangeAt: Date?
    private var lastScheduleStateKey: String?
    private var previousExternalConnected: Bool?
    private var previousChargeOverride: Bool?
    private var isEvaluatingAutomation = false

    init() {
        let defaults = UserDefaults.standard
        let service = LoginItemService()
        loginItem = service
        lastProtectionLimit = (defaults.object(forKey: Self.lastProtectionLimitKey) as? Int) ?? 80
        notificationsEnabled = (defaults.object(forKey: NotificationService.enabledDefaultsKey) as? Bool) ?? true
        showOnboarding = !defaults.bool(forKey: Self.onboardingKey)
        launchAtLogin = service.isEnabled
        loginItemState = service.state
        if let fullCharge = defaults.object(forKey: Self.lastFullChargeKey) as? Double {
            lastFullChargeAt = Date(timeIntervalSince1970: fullCharge)
        }
        schedule = ChargeSchedule.load()
        topUp = TopUpSession.load()
        calibrationPlan = CalibrationPlan.load()
        events = store.recentChargeEvents()
        dailyStats = store.dailyStats(since: Date().addingTimeInterval(-30 * 86_400))
        dataSampleCount = store.sampleCount(since: Date().addingTimeInterval(-30 * 86_400))
        refresh()
        startTimer()
        Task { await evaluateAutomation(forceSchedule: true) }
    }

    /// 離屏預覽（開發用）：不讀 IOKit、不啟動計時器、不寫資料庫。
    init(previewSnapshot: BatterySnapshot,
         previewHistory: [HistoryPoint] = [],
         previewEvents: [ChargeEvent] = [],
         previewDailyStats: [DailyBatteryStat] = [],
         previewSchedule: ChargeSchedule = ChargeSchedule(),
         previewTopUp: TopUpSession? = nil,
         previewCalibrationPlan: CalibrationPlan = CalibrationPlan()) {
        loginItem = LoginItemService()
        lastProtectionLimit = 80
        notificationsEnabled = false
        showOnboarding = false
        launchAtLogin = false
        loginItemState = .unknown
        lastFullChargeAt = nil
        schedule = previewSchedule
        topUp = previewTopUp
        calibrationPlan = previewCalibrationPlan
        snapshot = previewSnapshot
        history = previewHistory
        events = previewEvents
        dailyStats = previewDailyStats
        dataSampleCount = previewDailyStats.reduce(0) { $0 + $1.sampleCount }
        lastUpdated = previewSnapshot.timestamp
    }

    // MARK: - MCL 控制

    var availableLimits: [Int] { snapshot?.availableLimits ?? [] }
    var currentLimit: Int? { snapshot?.chargeLimit }

    var canTemporarilyDisable: Bool {
        guard let snapshot, snapshot.mclSupported, snapshot.mclSupportsTemporaryDisable else { return false }
        guard let limit = snapshot.chargeLimit else { return false }
        return limit < 100
    }

    var canStartTopUp: Bool {
        guard let snapshot, snapshot.mclSupported, topUp == nil else { return false }
        guard let limit = snapshot.chargeLimit else { return false }
        return limit < 100
    }

    var activeScheduleRule: ScheduleRule? {
        ScheduleEngine.activeRule(for: Date(), schedule: schedule)
    }

    var daysSinceFullCharge: Int? {
        guard let lastFullChargeAt else { return nil }
        return Calendar.current.dateComponents([.day], from: lastFullChargeAt, to: Date()).day
    }

    var calibrationNextDate: Date? {
        calibrationPlan.nextOccurrence(after: Date())
    }

    @discardableResult
    func applyLimit(_ limit: Int, kind requestedKind: ChargeChangeKind = .setLimit) async -> ChargeControlOutcome? {
        guard !isApplyingLimit else { return nil }
        let kind: ChargeChangeKind
        switch requestedKind {
        case .setLimit:
            kind = limit >= 100 ? .restoreDefault : .setLimit
        default:
            kind = requestedKind
        }

        if isManualKind(kind) {
            lastManualLimitChangeAt = Date()
            lastScheduleStateKey = nil
            if topUp != nil {
                topUp = nil
                TopUpSession.clear()
            }
        }

        isApplyingLimit = true
        let outcome = await controller.applyLimit(limit, kind: kind)
        isApplyingLimit = false
        finish(outcome)
        return outcome
    }

    func temporarilyDisableLimit() async {
        guard !isApplyingLimit else { return }
        lastManualLimitChangeAt = Date()
        lastScheduleStateKey = nil
        isApplyingLimit = true
        let outcome = await controller.temporarilyDisable()
        isApplyingLimit = false
        finish(outcome)
    }

    func reapplyProtectionLimit() async {
        await applyLimit(lastProtectionLimit, kind: .reapplyLimit)
    }

    func dismissControlMessage() {
        messageTask?.cancel()
        controlMessage = nil
    }

    // MARK: - 排程

    // MARK: - 每週校準充滿

    func setCalibrationMode(_ mode: CalibrationPlan.Mode) {
        updateCalibrationPlan { plan in
            if plan.mode == .off && mode != .off {
                // 從下一次排定時間開始，避免剛開啟就補做本週已過的時段。
                plan.lastTriggeredAt = Date()
            }
            plan.mode = mode
        }
    }

    func updateCalibrationPlan(_ transform: (inout CalibrationPlan) -> Void) {
        var updated = calibrationPlan
        transform(&updated)
        calibrationPlan = updated
        updated.save()
    }

    func updateSchedule(_ newSchedule: ChargeSchedule) {
        schedule = newSchedule
        newSchedule.save()
        lastScheduleStateKey = nil
        Task { await evaluateAutomation(forceSchedule: true) }
    }

    func setScheduleEnabled(_ enabled: Bool) {
        var updated = schedule
        updated.enabled = enabled
        updateSchedule(updated)
    }

    // MARK: - 出發前充滿

    func startTopUp(deadline: Date) async {
        guard let snapshot, snapshot.mclSupported else {
            showMessage("此系統不支援原生充電上限，無法使用出發前充滿。", isError: true)
            return
        }
        guard topUp == nil else { return }
        let current = snapshot.chargeLimit ?? 100
        guard current < 100 else {
            showMessage("目前沒有限制中的上限，插電即可充到 100%。", isError: false)
            return
        }
        let session = TopUpSession(deadline: deadline, previousLimit: current, startedAt: Date())
        topUp = session
        session.save()

        let outcome = await controller.applyLimit(100, kind: .topUp)
        finish(outcome)
        if outcome.success {
            let time = Self.timeFormatter.string(from: deadline)
            showMessage("已為出發前充滿解除上限，\(time) 前充電可至 100%；到期或充滿後自動恢復 \(current)%。",
                        isError: false)
        } else {
            topUp = nil
            TopUpSession.clear()
        }
    }

    func cancelTopUp() async {
        guard let session = topUp else { return }
        topUp = nil
        TopUpSession.clear()
        let outcome = await controller.applyLimit(session.previousLimit, kind: .topUpExpired)
        finish(outcome)
    }

    // MARK: - 登入項目 / 導覽

    func setLaunchAtLogin(_ enabled: Bool) {
        if let error = loginItem.setEnabled(enabled) {
            loginItemState = loginItem.state
            launchAtLogin = loginItem.isEnabled
            showMessage("登入時啟動設定失敗：\(error)", isError: true)
            return
        }
        loginItemState = loginItem.state
        launchAtLogin = loginItem.isEnabled
        showMessage(enabled ? "已設定登入時自動啟動。" : "已取消登入時自動啟動。", isError: false)
    }

    func openLoginItemSettings() {
        loginItem.openSystemSettings()
    }

    func finishOnboarding() {
        showOnboarding = false
        UserDefaults.standard.set(true, forKey: Self.onboardingKey)
    }

    func showOnboardingAgain() {
        showOnboarding = true
    }

    func applyOnboardingChoices(limit: Int?, enableLaunchAtLogin: Bool) async {
        if enableLaunchAtLogin && !launchAtLogin {
            setLaunchAtLogin(true)
        }
        if let limit, (snapshot?.chargeLimit ?? 100) != limit {
            await applyLimit(limit)
        }
        finishOnboarding()
    }

    // MARK: - 一鍵解除

    @discardableResult
    func releaseAllControls() async -> ChargeControlOutcome? {
        if topUp != nil {
            topUp = nil
            TopUpSession.clear()
        }
        if schedule.enabled {
            var updated = schedule
            updated.enabled = false
            updateSchedule(updated)
        }
        if calibrationPlan.mode == .automatic {
            setCalibrationMode(.off)
        }
        let outcome = await applyLimit(100, kind: .restoreDefault)
        if outcome?.success == true {
            showMessage("已解除所有充電控制：上限 100%、排程停用、出發前充滿與每週自動充滿已取消。", isError: false)
        }
        return outcome
    }

    // MARK: - 匯出

    func makeExportDataset(days: Int) -> ExportDataset {
        let since = Date().addingTimeInterval(-Double(days) * 86_400)
        return ExportDataset(generatedAt: Date(),
                             rangeDays: days,
                             snapshot: snapshot,
                             dailyStats: store.dailyStats(since: since),
                             events: store.recentChargeEvents(limit: 200),
                             samples: store.samples(since: since, limit: 500_000),
                             schedule: schedule,
                             topUp: topUp,
                             calibration: calibrationPlan)
    }

    // MARK: - 旁路狀態

    func refreshNow() {
        refresh()
        Task { await evaluateAutomation() }
    }

    // MARK: - Private

    private func isManualKind(_ kind: ChargeChangeKind) -> Bool {
        switch kind {
        case .setLimit, .restoreDefault, .reapplyLimit, .temporarilyDisable:
            return true
        case .schedule, .topUp, .topUpExpired:
            return false
        }
    }

    private func startTimer() {
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        tickCount += 1
        refresh()
        recordChargeOverrideIfNeeded()
        recordPowerTransitionIfNeeded()

        if tickCount % 10 == 0 {
            if let snapshot { store.insert(snapshot) }
            history = store.samples(since: Date().addingTimeInterval(-3600))
        }
        if tickCount % 60 == 0 {
            refreshHistorySummary()
        }
        if tickCount % 30 == 0 {
            Task { await evaluateAutomation() }
        }
    }

    private func refresh() {
        let next = BatteryReader.read()
        snapshot = next
        lastUpdated = Date()
        if let next, let limit = next.chargeLimit, limit < 100, !next.mclTemporarilyDisabled {
            lastProtectionLimit = limit
            defaults.set(limit, forKey: Self.lastProtectionLimitKey)
        }
        recordFullChargeIfNeeded(next)
    }

    private func recordFullChargeIfNeeded(_ snapshot: BatterySnapshot?) {
        guard let snapshot, snapshot.percentage >= 100 else { return }
        let now = Date()
        if let last = lastFullChargeAt, now.timeIntervalSince(last) < 3_600 { return }
        lastFullChargeAt = now
        defaults.set(now.timeIntervalSince1970, forKey: Self.lastFullChargeKey)
    }

    private func refreshHistorySummary() {
        let since = Date().addingTimeInterval(-30 * 86_400)
        dailyStats = store.dailyStats(since: since)
        dataSampleCount = store.sampleCount(since: since)
    }

    private func recordChargeOverrideIfNeeded() {
        guard let snapshot else { return }
        let overridden = snapshot.isChargeLimitOverridden
        if previousChargeOverride == nil {
            // 啟動時只記錄狀態，不重複寫事件 / 通知；後續的變化才記錄。
            previousChargeOverride = overridden
            return
        }
        guard previousChargeOverride != overridden else { return }
        previousChargeOverride = overridden
        if overridden {
            logSystemOverride(snapshot)
        } else {
            logSystemOverrideEnded(snapshot)
        }
    }

    private func logSystemOverride(_ snapshot: BatterySnapshot) {
        let configured = snapshot.chargeLimit ?? 0
        let effective = snapshot.effectiveChargeLimit ?? 100
        store.insertChargeEvent(kind: "system_override",
                                fromLimit: configured,
                                toLimit: effective,
                                success: true,
                                message: "macOS 電池校正中，暫時忽略 \(configured)% 上限（有效上限 \(effective)%）。")
        events = store.recentChargeEvents()
        notifications.notify(title: "Ampera｜macOS 電池校正中",
                             body: "系統暫時忽略 \(configured)% 上限，完成校正後會恢復；若要立刻停止充電，請拔掉電源。")
    }

    private func logSystemOverrideEnded(_ snapshot: BatterySnapshot) {
        let limitText = snapshot.chargeLimit.map { "\($0)%" } ?? "—"
        store.insertChargeEvent(kind: "system_override_ended",
                                fromLimit: nil,
                                toLimit: snapshot.chargeLimit,
                                success: true,
                                message: "macOS 電池校正結束，充電上限恢復為 \(limitText)。")
        events = store.recentChargeEvents()
        notifications.notify(title: "Ampera｜電池校正結束", body: "充電上限已恢復為 \(limitText)。")
    }

    private func recordPowerTransitionIfNeeded() {
        guard let snapshot else { return }
        defer { previousExternalConnected = snapshot.externalConnected }
        guard let previous = previousExternalConnected, previous != snapshot.externalConnected else { return }
        store.insertChargeEvent(kind: snapshot.externalConnected ? "power_connected" : "power_disconnected",
                                fromLimit: nil,
                                toLimit: nil,
                                success: true,
                                message: snapshot.externalConnected ? "已接上電源" : "已拔除電源")
        events = store.recentChargeEvents()
    }

    private func evaluateAutomation(forceSchedule: Bool = false) async {
        guard !isEvaluatingAutomation, !isApplyingLimit else { return }
        isEvaluatingAutomation = true
        defer { isEvaluatingAutomation = false }

        // 1) 出發前充滿到期 / 已充滿 → 恢復原上限
        if let session = topUp {
            let deadlineReached = Date() >= session.deadline
            let fullyCharged = (snapshot?.percentage ?? 0) >= 100
            if deadlineReached || fullyCharged {
                topUp = nil
                TopUpSession.clear()
                let outcome = await controller.applyLimit(session.previousLimit, kind: .topUpExpired)
                finish(outcome)
                return
            }
        }

        // 出發前充滿進行中時，不讓排程把上限改回去。
        if topUp != nil { return }

        // 2) 每週校準充滿（提醒或自動）
        await evaluateCalibrationPlan()
        if topUp != nil { return }

        // 3) 排程切換
        guard schedule.enabled, let snapshot, snapshot.mclSupported else { return }
        let now = Date()
        let key = ScheduleEngine.stateKey(for: now, schedule: schedule)
        guard forceSchedule || key != lastScheduleStateKey else { return }
        guard let desired = ScheduleEngine.desiredLimit(for: now, schedule: schedule) else { return }

        if let manualChange = lastManualLimitChangeAt,
           now.timeIntervalSince(manualChange) < 600 {
            return
        }
        guard desired == 100 || snapshot.availableLimits.contains(desired) else {
            lastScheduleStateKey = key
            return
        }
        if snapshot.chargeLimit == desired {
            lastScheduleStateKey = key
            return
        }

        let outcome = await controller.applyLimit(desired, kind: .schedule)
        lastScheduleStateKey = key
        finish(outcome)
    }

    /// macOS 校正時機不可控；這裡只在使用者設定的時間主動安排一次充滿（或提醒）。
    private func evaluateCalibrationPlan() async {
        let plan = calibrationPlan
        guard plan.isEnabled, topUp == nil, let snapshot else { return }
        let now = Date()
        guard let occurrence = plan.dueOccurrence(now: now) else { return }

        // 先標記已處理，避免 30 秒後重複觸發。
        var updated = calibrationPlan
        updated.lastTriggeredAt = occurrence
        calibrationPlan = updated
        updated.save()

        switch plan.mode {
        case .off:
            return
        case .remind:
            let message = "已到每週充滿時間（\(plan.timeText)）。建議在方便時安排一次充滿，降低 macOS 校正突然發生的機率。"
            store.insertChargeEvent(kind: "calibration_reminder",
                                    fromLimit: snapshot.chargeLimit,
                                    toLimit: nil,
                                    success: true,
                                    message: message)
            events = store.recentChargeEvents()
            notifications.notify(title: "Ampera｜本週電池充滿提醒",
                                 body: "已到每週充滿時間；可在「充電保護」頁按「安排充滿」。")
            showMessage(message, isError: false)
        case .automatic:
            guard snapshot.mclSupported else {
                let message = "已到每週充滿時間；此系統不支援原生上限，請手動充到 100% 以滿足校正條件。"
                store.insertChargeEvent(kind: "calibration_reminder",
                                        fromLimit: snapshot.chargeLimit,
                                        toLimit: nil,
                                        success: true,
                                        message: message)
                events = store.recentChargeEvents()
                notifications.notify(title: "Ampera｜本週電池充滿提醒", body: message)
                return
            }
            guard snapshot.externalConnected else {
                let message = "已到每週充滿時間，但目前未接電源，改為提醒；接上電源後可手動安排充滿。"
                store.insertChargeEvent(kind: "calibration_reminder",
                                        fromLimit: snapshot.chargeLimit,
                                        toLimit: nil,
                                        success: true,
                                        message: message)
                events = store.recentChargeEvents()
                notifications.notify(title: "Ampera｜本週電池充滿提醒",
                                     body: "目前未接電源；接上電源後可在「充電保護」頁安排充滿。")
                return
            }
            guard let previousLimit = snapshot.chargeLimit, previousLimit < 100 else {
                let message = "已到每週充滿時間，但目前沒有限制中的上限，略過本次安排。"
                store.insertChargeEvent(kind: "calibration_reminder",
                                        fromLimit: snapshot.chargeLimit,
                                        toLimit: nil,
                                        success: true,
                                        message: message)
                events = store.recentChargeEvents()
                return
            }
            let deadline = now.addingTimeInterval(Double(plan.durationMinutes) * 60)
            await startTopUp(deadline: deadline)
            if topUp != nil {
                let message = "每週校準充滿開始：上限暫時解除至 100%，\(Self.timeFormatter.string(from: deadline)) 前或充滿後恢復 \(previousLimit)%。"
                store.insertChargeEvent(kind: "calibration_auto",
                                        fromLimit: previousLimit,
                                        toLimit: 100,
                                        success: true,
                                        message: message)
                events = store.recentChargeEvents()
            }
        }
    }

    private func finish(_ outcome: ChargeControlOutcome) {
        store.insertChargeEvent(kind: outcome.kind.rawValue,
                                fromLimit: outcome.fromLimit,
                                toLimit: outcome.targetLimit,
                                success: outcome.success,
                                message: outcome.message)
        events = store.recentChargeEvents()
        showMessage(outcome.message, isError: !outcome.success)
        notifications.notify(title: outcome.success ? "Ampera｜充電上限已更新" : "Ampera｜設定失敗",
                             body: outcome.message)
        if outcome.success {
            if let target = outcome.targetLimit, target < 100 {
                lastProtectionLimit = target
                defaults.set(target, forKey: Self.lastProtectionLimitKey)
            }
            refresh()
        }
    }

    private func showMessage(_ text: String, isError: Bool) {
        controlMessage = text
        controlMessageIsError = isError
        messageTask?.cancel()
        messageTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            guard !Task.isCancelled else { return }
            self?.controlMessage = nil
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter
    }()
}
