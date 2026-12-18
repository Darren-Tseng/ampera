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
    /// 定時充滿：依歷史學習的兩段充電時間，把 100% 對準指定目標時間。
    @Published private(set) var timedCharge: TimedChargeSession?
    /// 由 SQLite 歷史樣本學到的兩段充電時間模型（低於 80% → 80%、80% → 100%）。
    @Published private(set) var chargeEstimate: ChargeTimeEstimate = .fallback
    @Published private(set) var calibrationPlan: CalibrationPlan
    /// macOS 系統校正（battery gauging）的開始時間；僅在 `snapshot.isSystemCalibrationActive` 時有效。
    @Published private(set) var calibrationStartedAt: Date?
    /// macOS 系統校正/上限暫停目前是否生效（含 PowerUI 欄位看不出來、但實際充電高於上限的 mitigation 情況）。
    @Published private(set) var isSystemOverrideActive = false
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
    /// 充電到 80% 時彈出系統提醒（需同時開啟系統通知）。預設開啟，可在設定頁關閉。
    @Published var charge80ReminderEnabled: Bool {
        didSet {
            defaults.set(charge80ReminderEnabled, forKey: Self.charge80ReminderKey)
            if charge80ReminderEnabled {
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
    private static let charge80ReminderKey = "charge80ReminderEnabled"

    private var lastManualLimitChangeAt: Date?
    private var lastScheduleStateKey: String?
    private var previousExternalConnected: Bool?
    private var previousChargeOverride: Bool?
    private var chargeReminderDetector = ChargeReminderDetector()
    private var isEvaluatingAutomation = false
    private var overrideDetector = ChargeOverrideDetector()
    private var lastOverrideDetectorState: ChargeOverrideDetector.State = .inactive
    /// 已在「電量高於上限」時自動重新套用過上限的門檻值，避免重複寫入；回到上限以下就重設。
    private var aboveLimitReapplyHandledForLimit: Int?
    private var lastAutoReapplyAt: Date?

    init() {
        let defaults = UserDefaults.standard
        let service = LoginItemService()
        loginItem = service
        lastProtectionLimit = (defaults.object(forKey: Self.lastProtectionLimitKey) as? Int) ?? 80
        notificationsEnabled = (defaults.object(forKey: NotificationService.enabledDefaultsKey) as? Bool) ?? true
        charge80ReminderEnabled = (defaults.object(forKey: Self.charge80ReminderKey) as? Bool) ?? true
        showOnboarding = !defaults.bool(forKey: Self.onboardingKey)
        launchAtLogin = service.isEnabled
        loginItemState = service.state
        if let fullCharge = defaults.object(forKey: Self.lastFullChargeKey) as? Double {
            lastFullChargeAt = Date(timeIntervalSince1970: fullCharge)
        }
        schedule = ChargeSchedule.load()
        topUp = TopUpSession.load()
        timedCharge = TimedChargeSession.load()
        calibrationPlan = CalibrationPlan.load()
        events = store.recentChargeEvents()
        calibrationStartedAt = store.latestSystemOverrideStart()
        chargeEstimate = store.chargeTimeEstimate()
        dailyStats = store.dailyStats(since: Date().addingTimeInterval(-30 * 86_400))
        dataSampleCount = store.sampleCount(since: Date().addingTimeInterval(-30 * 86_400))
        refresh()
        recordChargeOverrideIfNeeded()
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
         previewTimedCharge: TimedChargeSession? = nil,
         previewChargeEstimate: ChargeTimeEstimate = .fallback,
         previewCalibrationPlan: CalibrationPlan = CalibrationPlan()) {
        loginItem = LoginItemService()
        lastProtectionLimit = 80
        notificationsEnabled = false
        charge80ReminderEnabled = false
        showOnboarding = false
        launchAtLogin = false
        loginItemState = .unknown
        lastFullChargeAt = nil
        schedule = previewSchedule
        topUp = previewTopUp
        timedCharge = previewTimedCharge
        chargeEstimate = previewChargeEstimate
        calibrationPlan = previewCalibrationPlan
        calibrationStartedAt = nil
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
        guard let snapshot, snapshot.mclSupported, topUp == nil, timedCharge == nil else { return false }
        guard let limit = snapshot.chargeLimit else { return false }
        return limit < 100
    }

    // MARK: - 定時充滿（歷史學習）

    /// 可用於等待期間的保護上限：目前上限 < 100 優先，否則退回上次保護上限。
    var timedChargeProtectionLimit: Int? {
        guard let snapshot else { return nil }
        if let limit = snapshot.chargeLimit, limit < 100 { return limit }
        return lastProtectionLimit < 100 ? lastProtectionLimit : nil
    }

    var canStartTimedCharge: Bool {
        guard let snapshot else { return false }
        return snapshot.mclSupported
            && topUp == nil
            && timedCharge == nil
            && snapshot.percentage < 100
            && timedChargeProtectionLimit != nil
    }

    /// 目前定時充滿 session 的即時計畫（等待期間 / 已解除後都可用）。
    var timedChargePlan: TimedChargePlan? {
        guard let session = timedCharge, let snapshot else { return nil }
        return TimedChargePlanner.plan(session: session, snapshot: snapshot, estimate: chargeEstimate)
    }

    /// 尚未排程時，用目前電量與學習模型預覽指定目標時間的計畫。
    func timedChargePreview(target: Date, bufferMinutes: Int) -> TimedChargePlan? {
        guard let snapshot, let protectionLimit = timedChargeProtectionLimit else { return nil }
        return TimedChargePlanner.plan(target: target,
                                       bufferMinutes: bufferMinutes,
                                       protectionLimit: protectionLimit,
                                       currentPercentage: snapshot.percentage,
                                       externalConnected: snapshot.externalConnected,
                                       estimate: chargeEstimate)
    }

    func nextTimedChargeTarget(hour: Int, minute: Int) -> Date {
        TimedChargePlanner.nextTarget(hour: hour, minute: minute)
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
            cancelTimedChargeForManualOverride()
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
        if topUp != nil {
            topUp = nil
            TopUpSession.clear()
        }
        cancelTimedChargeForManualOverride()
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

    /// 使用者手動改上限時，取消進行中的定時充滿（避免和手動選擇互相覆寫）。
    private func cancelTimedChargeForManualOverride() {
        guard timedCharge != nil else { return }
        timedCharge = nil
        TimedChargeSession.clear()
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
        guard !isApplyingLimit else { return }
        guard let snapshot, snapshot.mclSupported else {
            showMessage("此系統不支援原生充電上限，無法使用出發前充滿。", isError: true)
            return
        }
        guard timedCharge == nil else {
            showMessage("定時充滿進行中，請先取消定時充滿。", isError: true)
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

    // MARK: - 定時充滿

    /// 建立定時充滿：等待期間維持保護上限，到計算出的解除時間才放行到 100%，
    /// 充滿 100% 後立刻恢復保護上限；若目標時間到仍未滿，最多再寬限 20 分鐘。
    func startTimedCharge(target: Date, bufferMinutes: Int = TimedChargeSession.defaultBufferMinutes) async {
        guard !isApplyingLimit else { return }
        guard let snapshot, snapshot.mclSupported else {
            showMessage("此系統不支援原生充電上限，無法使用定時充滿。", isError: true)
            return
        }
        guard timedCharge == nil else { return }
        guard topUp == nil else {
            showMessage("出發前充滿進行中，請先取消或等待結束。", isError: true)
            return
        }
        let now = Date()
        guard target > now else {
            showMessage("目標時間必須晚於現在。", isError: true)
            return
        }
        guard snapshot.percentage < 100 else {
            showMessage("電池已充滿 100%，不需要定時充滿。", isError: false)
            return
        }
        guard let previousLimit = timedChargeProtectionLimit else {
            showMessage("目前沒有可用的保護上限；請先設定 80–95% 的上限。", isError: true)
            return
        }

        let clampedBuffer = max(0, bufferMinutes)
        let session = TimedChargeSession(target: target,
                                         previousLimit: previousLimit,
                                         createdAt: now,
                                         bufferMinutes: clampedBuffer)
        timedCharge = session
        session.save()

        let plan = TimedChargePlanner.plan(target: target,
                                           bufferMinutes: clampedBuffer,
                                           protectionLimit: previousLimit,
                                           currentPercentage: snapshot.percentage,
                                           externalConnected: snapshot.externalConnected,
                                           estimate: chargeEstimate,
                                           now: now)
        // 立刻評估：若解除時間已到（目標很近或時間不足）直接解除；否則在等待期間維持保護上限。
        await evaluateAutomation()
        if let active = timedCharge, active.releasedAt == nil {
            let targetText = Self.timedFormatter.string(from: target)
            let releaseText = Self.timeOfDayFormatter.string(from: plan.releaseLimitAt)
            showMessage("已排程定時充滿：目標 \(targetText)；預計 \(releaseText) 解除上限，等待期間維持 \(previousLimit)%。",
                        isError: false)
        }
    }

    func cancelTimedCharge() async {
        guard let session = timedCharge, !isApplyingLimit else { return }

        let needsRestore: Bool
        if session.releasedAt != nil {
            needsRestore = true
        } else if let snapshot = snapshot {
            needsRestore = snapshot.chargeLimit != session.previousLimit || snapshot.mclTemporarilyDisabled
        } else {
            needsRestore = false
        }

        if needsRestore {
            isApplyingLimit = true
            let outcome = await controller.applyLimit(session.previousLimit, kind: .timedChargeExpired)
            isApplyingLimit = false
            if outcome.success {
                if timedCharge == session {
                    timedCharge = nil
                    TimedChargeSession.clear()
                }
                finish(copyOutcome(outcome, message: "已取消定時充滿，已恢復 \(session.previousLimit)% 上限。"))
            } else {
                finish(outcome)
            }
        } else {
            timedCharge = nil
            TimedChargeSession.clear()
            showMessage("已取消定時充滿。", isError: false)
        }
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
        guard !isApplyingLimit else { return nil }
        if topUp != nil {
            topUp = nil
            TopUpSession.clear()
        }
        if timedCharge != nil {
            timedCharge = nil
            TimedChargeSession.clear()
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
            showMessage("已解除所有充電控制：上限 100%、排程停用、出發前充滿、定時充滿與每週自動充滿已取消。", isError: false)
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
                             timedCharge: timedCharge,
                             chargeEstimate: chargeEstimate,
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
        case .schedule, .topUp, .topUpExpired,
             .timedChargeHold, .timedCharge, .timedChargeComplete, .timedChargeExpired:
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
        ensureProtectionLimitEnforcedIfNeeded()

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
        // 學習模型變動緩慢：每 30 分鐘重算一次；充滿 100% 時會立即重算。
        if tickCount % 1800 == 0 {
            refreshChargeEstimate()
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
        recordChargeReminderIfNeeded(next)
    }

    private func recordFullChargeIfNeeded(_ snapshot: BatterySnapshot?) {
        guard let snapshot, snapshot.percentage >= 100 else { return }
        let now = Date()
        if let last = lastFullChargeAt, now.timeIntervalSince(last) < 3_600 { return }
        lastFullChargeAt = now
        defaults.set(now.timeIntervalSince1970, forKey: Self.lastFullChargeKey)
        // 剛完成一次充滿：重新學習兩段充電時間。
        refreshChargeEstimate()
    }

    /// 電量首次充到 80% 時提醒：系統通知 + 頁內訊息 + 事件紀錄。
    /// 偵測器不論設定是否開啟都持續更新，避免使用者剛好在 80% 才打開設定時被誤判為「剛充到」。
    private func recordChargeReminderIfNeeded(_ snapshot: BatterySnapshot?) {
        guard let snapshot else { return }
        let reached = chargeReminderDetector.evaluate(percentage: snapshot.percentage,
                                                       externalConnected: snapshot.externalConnected)
        guard reached, notificationsEnabled, charge80ReminderEnabled else { return }
        let threshold = ChargeReminderDetector.threshold
        let message = "電池已充到 \(snapshot.percentage)%（提醒門檻 \(threshold)%）。"
        store.insertChargeEvent(kind: "charge_reminder",
                                fromLimit: nil,
                                toLimit: nil,
                                success: true,
                                message: message)
        events = store.recentChargeEvents()
        showMessage(message, isError: false)
        notifications.notify(title: "Ampera｜充電已達 \(threshold)%", body: message)
    }

    private func refreshChargeEstimate() {
        chargeEstimate = store.chargeTimeEstimate()
    }

    private func refreshHistorySummary() {
        let since = Date().addingTimeInterval(-30 * 86_400)
        dailyStats = store.dailyStats(since: since)
        dataSampleCount = store.sampleCount(since: since)
    }

    /// 只有「系統校正」造成的覆寫才寫事件 / 發通知；使用者自己「暫時解除上限」不算。
    private func recordChargeOverrideIfNeeded() {
        guard let snapshot else { return }
        let now = Date()
        let detectorState = overrideDetector.evaluate(snapshot: snapshot, now: now)
        lastOverrideDetectorState = detectorState
        let overridden: Bool
        switch detectorState {
        case .active:
            overridden = true
        case .inactive:
            overridden = false
        case .pending:
            // 觀察期（行為型判定）維持先前的判定，避免校正中重啟或短暫抖動造成誤判結束。
            overridden = previousChargeOverride ?? (calibrationStartedAt != nil)
        }
        if previousChargeOverride == nil {
            // 啟動時只記錄狀態，不重複寫事件 / 通知；後續的變化才記錄。
            previousChargeOverride = overridden
            isSystemOverrideActive = overridden
            if overridden {
                aboveLimitReapplyHandledForLimit = nil
                if calibrationStartedAt == nil {
                    calibrationStartedAt = now
                }
            } else if calibrationStartedAt != nil {
                // 上次執行期間開始的校正，已在 App 關閉時結束：補記「校正結束」，不重發通知。
                calibrationStartedAt = nil
                aboveLimitReapplyHandledForLimit = nil
                lastAutoReapplyAt = nil
                logSystemOverrideEnded(snapshot, notify: false)
            }
            return
        }
        guard previousChargeOverride != overridden else {
            isSystemOverrideActive = overridden
            if overridden { aboveLimitReapplyHandledForLimit = nil }
            return
        }
        previousChargeOverride = overridden
        isSystemOverrideActive = overridden
        if overridden {
            aboveLimitReapplyHandledForLimit = nil
            // 啟動後才偵測到的行為型覆寫（首次判定為 active）也要記錄；若 SQLite 已有未結束的校正事件則沿用原本開始時間。
            if calibrationStartedAt == nil {
                calibrationStartedAt = now
                logSystemOverride(snapshot)
            }
        } else {
            calibrationStartedAt = nil
            aboveLimitReapplyHandledForLimit = nil
            lastAutoReapplyAt = nil
            logSystemOverrideEnded(snapshot)
        }
    }

    /// 當保護上限生效中（< 100、未暫時解除）但電量仍高於上限時，主動重新套用一次上限。
    /// macOS 在校正（mitigation）期間會暫停 SOC limit policy，結束後可能仍維持停用狀態；
    /// 重新寫入可讓系統恢復「高於上限時自動放電回上限」的行為（例如 100% → 80%）。
    private func ensureProtectionLimitEnforcedIfNeeded() {
        guard let snapshot else { return }
        let now = Date()
        guard snapshot.mclSupported, !snapshot.mclTemporarilyDisabled,
              let limit = snapshot.chargeLimit, limit < 100,
              !isSystemOverrideActive, lastOverrideDetectorState == .inactive,
              topUp == nil, timedCharge == nil else { return }
        guard snapshot.percentage > limit else {
            if aboveLimitReapplyHandledForLimit == limit {
                aboveLimitReapplyHandledForLimit = nil
            }
            return
        }
        guard aboveLimitReapplyHandledForLimit != limit, !isApplyingLimit else { return }
        if let last = lastAutoReapplyAt, now.timeIntervalSince(last) < 300 { return }
        lastAutoReapplyAt = now
        isApplyingLimit = true
        Task { [weak self] in
            guard let self else { return }
            let outcome = await self.controller.applyLimit(limit, kind: .reapplyLimit)
            self.isApplyingLimit = false
            if outcome.success {
                self.aboveLimitReapplyHandledForLimit = limit
            }
            self.finish(outcome)
        }
    }

    private func logSystemOverride(_ snapshot: BatterySnapshot) {
        let configured = snapshot.chargeLimit ?? 0
        let effective = snapshot.effectiveChargeLimit ?? 100
        let message: String
        if effective > configured {
            message = "macOS 電池校正中，暫時忽略 \(configured)% 上限（有效上限 \(effective)%）。"
        } else {
            message = "macOS 電池校正中，已暫停 \(configured)% 上限政策（目前電量 \(snapshot.percentage)%）。"
        }
        store.insertChargeEvent(kind: "system_override",
                                fromLimit: configured,
                                toLimit: effective > configured ? effective : snapshot.percentage,
                                success: true,
                                message: message)
        events = store.recentChargeEvents()
        notifications.notify(title: "Ampera｜macOS 電池校正中",
                             body: "系統暫時暫停 \(configured)% 上限，校正完成後 Ampera 會自動重新套用；若要立刻停止充電，請拔掉電源。")
    }

    private func logSystemOverrideEnded(_ snapshot: BatterySnapshot, notify: Bool = true) {
        let limitText = snapshot.chargeLimit.map { "\($0)%" } ?? "—"
        store.insertChargeEvent(kind: "system_override_ended",
                                fromLimit: nil,
                                toLimit: snapshot.chargeLimit,
                                success: true,
                                message: "macOS 電池校正結束，充電上限恢復為 \(limitText)。")
        events = store.recentChargeEvents()
        if notify {
            notifications.notify(title: "Ampera｜電池校正結束", body: "充電上限已恢復為 \(limitText)。")
        }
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

        // 0) 定時充滿：等待期間維持保護上限、到時解除、充滿後恢復；期間不讓排程或校準充滿介入。
        if timedCharge != nil {
            await evaluateTimedCharge()
            return
        }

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

    // MARK: - 定時充滿評估

    private func evaluateTimedCharge() async {
        guard let snapshot, let currentSession = timedCharge else { return }
        let now = Date()
        var session = currentSession

        if session.releasedAt == nil {
            if snapshot.percentage >= 100 {
                await completeTimedCharge(session, kind: .timedChargeComplete, reason: "已充滿 100%")
                return
            }
            if now >= session.target {
                await completeTimedCharge(session, kind: .timedChargeExpired, reason: "已達目標時間但尚未充滿")
                return
            }
            let plan = TimedChargePlanner.plan(session: session, snapshot: snapshot, estimate: chargeEstimate, now: now)
            if now >= plan.releaseLimitAt {
                isApplyingLimit = true
                let outcome = await controller.applyLimit(100, kind: .timedCharge)
                isApplyingLimit = false
                if outcome.success {
                    guard timedCharge == session else { return }
                    // 先解除成功才標記 releasedAt；若在寫入前 App 結束，下次啟動會重新評估並補做。
                    session.releasedAt = now
                    timedCharge = session
                    session.save()
                    let targetText = Self.timedFormatter.string(from: session.target)
                    let message: String
                    if snapshot.externalConnected {
                        message = "定時充滿開始：已解除上限，目標 \(targetText) 充滿 100%。"
                    } else {
                        message = "定時充滿已到時間並解除上限；目前未接電源，請接上電源開始充電（目標 \(targetText)）。"
                    }
                    finish(copyOutcome(outcome, message: message))
                } else {
                    timedCharge = nil
                    TimedChargeSession.clear()
                    finish(outcome)
                }
                return
            }
            // 等待期間：若目前上限不是保護上限（或已被暫時解除），維持保護上限。
            if snapshot.chargeLimit != session.previousLimit || snapshot.mclTemporarilyDisabled {
                isApplyingLimit = true
                let outcome = await controller.applyLimit(session.previousLimit, kind: .timedChargeHold)
                isApplyingLimit = false
                if !outcome.success {
                    // 無法維持保護上限（例如系統拒絕寫入）：取消排程，避免等待期間提前充到 100%。
                    if timedCharge == session {
                        timedCharge = nil
                        TimedChargeSession.clear()
                    }
                }
                finish(outcome)
            }
            return
        }

        // 已解除上限：等電池到 100%，或目標時間到（最多寬限 20 分鐘）。
        if snapshot.percentage >= 100 {
            await completeTimedCharge(session, kind: .timedChargeComplete, reason: "已充滿 100%")
            return
        }
        let graceDeadline = session.target.addingTimeInterval(TimedChargeSession.graceInterval)
        if now >= session.target {
            if now >= graceDeadline || !snapshot.externalConnected {
                // 已過寬限或拔電：直接結束，不再發「未達標、會繼續充」的過時通知。
                await completeTimedCharge(session, kind: .timedChargeExpired, reason: "已達目標時間且未充滿")
                return
            }
            if !session.notifiedTarget {
                session.notifiedTarget = true
                timedCharge = session
                session.save()
                let targetText = Self.timeOfDayFormatter.string(from: session.target)
                let graceText = Self.timeOfDayFormatter.string(from: graceDeadline)
                let message = "定時充滿已到目標時間（\(targetText)），目前 \(snapshot.percentage)%，尚未充滿；會繼續充到 100%，最晚 \(graceText) 恢復 \(session.previousLimit)%。"
                showMessage(message, isError: false)
                notifications.notify(title: "Ampera｜定時充滿未達標", body: message)
            }
        }
    }

    private func completeTimedCharge(_ session: TimedChargeSession, kind: ChargeChangeKind, reason: String) async {
        isApplyingLimit = true
        let outcome = await controller.applyLimit(session.previousLimit, kind: kind)
        isApplyingLimit = false
        if outcome.success {
            if timedCharge == session {
                timedCharge = nil
                TimedChargeSession.clear()
            }
            let message: String
            if kind == .timedChargeComplete {
                message = "定時充滿完成：已達 100%，已恢復 \(session.previousLimit)% 上限。"
            } else {
                message = "定時充滿結束（\(reason)）：已恢復 \(session.previousLimit)% 上限。"
            }
            finish(copyOutcome(outcome, message: message))
            refreshChargeEstimate()
        } else {
            finish(outcome)
        }
    }

    private func copyOutcome(_ outcome: ChargeControlOutcome, message: String) -> ChargeControlOutcome {
        ChargeControlOutcome(kind: outcome.kind, success: outcome.success, fromLimit: outcome.fromLimit,
                             targetLimit: outcome.targetLimit, verifiedLimit: outcome.verifiedLimit,
                             message: message, detail: outcome.detail, timestamp: outcome.timestamp)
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

    private static let timeOfDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let timedFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd（EEE）HH:mm"
        formatter.locale = Locale(identifier: "zh_TW")
        return formatter
    }()
}
