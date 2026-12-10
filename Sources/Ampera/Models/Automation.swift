import Foundation

// MARK: - 充電排程

struct ScheduleRule: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    /// Calendar weekday：1 = 週日，2 = 週一 … 7 = 週六。
    var days: Set<Int>
    var startMinutes: Int
    var endMinutes: Int
    var limit: Int
    var enabled: Bool

    init(id: UUID = UUID(),
         days: Set<Int> = [2, 3, 4, 5, 6],
         startMinutes: Int = 8 * 60,
         endMinutes: Int = 19 * 60,
         limit: Int = 80,
         enabled: Bool = true) {
        self.id = id
        self.days = days
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
        self.limit = limit
        self.enabled = enabled
    }

    /// 跨午夜（例如 22:00–07:00）。
    var isOvernight: Bool { startMinutes > endMinutes }

    var timeText: String {
        String(format: "%02d:%02d–%02d:%02d",
               startMinutes / 60, startMinutes % 60,
               endMinutes / 60, endMinutes % 60)
    }

    var daySummary: String {
        let allDays = Set(1...7)
        if days == allDays { return "每天" }
        if days == [1, 7] { return "週末" }
        if days == [2, 3, 4, 5, 6] { return "平日" }
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        return days.sorted().map { "週" + names[$0 - 1] }.joined(separator: "、")
    }

    var summary: String { "\(daySummary) \(timeText) → \(limit)%" }
}

struct ChargeSchedule: Codable, Sendable {
    var enabled: Bool
    var fallbackLimit: Int
    var rules: [ScheduleRule]

    static let storageKey = "chargeSchedule.v1"

    init(enabled: Bool = false,
         fallbackLimit: Int = 100,
         rules: [ScheduleRule] = [ScheduleRule()]) {
        self.enabled = enabled
        self.fallbackLimit = fallbackLimit
        self.rules = rules
    }

    static func load() -> ChargeSchedule {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(ChargeSchedule.self, from: data) else {
            return ChargeSchedule()
        }
        return decoded
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
}

enum ScheduleEngine {
    static func activeRule(for date: Date,
                           schedule: ChargeSchedule,
                           calendar: Calendar = .current) -> ScheduleRule? {
        guard schedule.enabled else { return nil }
        let components = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = components.weekday,
              let hour = components.hour,
              let minute = components.minute else { return nil }
        let minutes = hour * 60 + minute
        let previousWeekday = weekday == 1 ? 7 : weekday - 1

        return schedule.rules.first { rule in
            guard rule.enabled else { return false }
            if rule.startMinutes == rule.endMinutes {
                return rule.days.contains(weekday)
            }
            if !rule.isOvernight {
                return rule.days.contains(weekday)
                    && minutes >= rule.startMinutes
                    && minutes < rule.endMinutes
            }
            if minutes >= rule.startMinutes { return rule.days.contains(weekday) }
            if minutes < rule.endMinutes { return rule.days.contains(previousWeekday) }
            return false
        }
    }

    /// 回傳 nil 代表排程未啟用。
    static func desiredLimit(for date: Date,
                             schedule: ChargeSchedule,
                             calendar: Calendar = .current) -> Int? {
        guard schedule.enabled else { return nil }
        return activeRule(for: date, schedule: schedule, calendar: calendar)?.limit
            ?? schedule.fallbackLimit
    }

    /// 目前規則的識別字串，用來避免每次檢查都重複寫入。
    static func stateKey(for date: Date,
                         schedule: ChargeSchedule,
                         calendar: Calendar = .current) -> String {
        guard schedule.enabled else { return "disabled" }
        if let rule = activeRule(for: date, schedule: schedule, calendar: calendar) {
            return "rule-\(rule.id.uuidString)-\(rule.limit)"
        }
        return "fallback-\(schedule.fallbackLimit)"
    }
}

// MARK: - 出發前充滿

struct TopUpSession: Codable, Sendable {
    var deadline: Date
    var previousLimit: Int
    var startedAt: Date

    static let storageKey = "topUpSession.v1"

    static func load() -> TopUpSession? {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(TopUpSession.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }
}

// MARK: - 每週校準充滿

/// macOS 的電池校正（battery gauging）時機由 powerd 依電池資料自行決定，
/// 第三方 App 無法指定或關閉。這個設定只做「每週主動安排一次充滿」：
/// 在固定的方便時間先滿足校正條件，降低系統在出門前突然忽略上限、直接充到 100% 的機率。
struct CalibrationPlan: Codable, Sendable, Equatable {
    enum Mode: String, Codable, CaseIterable, Identifiable, Sendable {
        case off
        case remind
        case automatic

        var id: String { rawValue }

        var title: String {
            switch self {
            case .off: return "關閉"
            case .remind: return "僅提醒"
            case .automatic: return "自動充滿"
            }
        }

        var detail: String {
            switch self {
            case .off: return "不安排每週充滿。"
            case .remind: return "到設定時間發通知，由你決定是否安排充滿。"
            case .automatic: return "到設定時間自動解除上限；到期或充滿後恢復原本上限。"
            }
        }
    }

    var mode: Mode
    /// Calendar weekday：1 = 週日，2 = 週一 … 7 = 週六。
    var weekday: Int
    /// 當天幾點（0…1439 分鐘）。
    var minutes: Int
    /// 自動充滿的視窗長度（分鐘）；到期未滿也會恢復原本上限。
    var durationMinutes: Int
    /// 最近一次已處理的排定時間（提醒與自動都會記錄），避免同一週重複觸發。
    var lastTriggeredAt: Date?

    static let storageKey = "calibrationPlan.v1"

    init(mode: Mode = .off,
         weekday: Int = 1,
         minutes: Int = 22 * 60,
         durationMinutes: Int = 180,
         lastTriggeredAt: Date? = nil) {
        self.mode = mode
        self.weekday = weekday
        self.minutes = minutes
        self.durationMinutes = durationMinutes
        self.lastTriggeredAt = lastTriggeredAt
    }

    static func load() -> CalibrationPlan {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(CalibrationPlan.self, from: data) else {
            return CalibrationPlan()
        }
        return decoded
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    var isEnabled: Bool { mode != .off }

    var timeText: String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    var weekdayText: String {
        let names = ["週日", "週一", "週二", "週三", "週四", "週五", "週六"]
        return names[min(max(weekday, 1), 7) - 1]
    }

    var durationText: String {
        let hours = durationMinutes / 60
        let remainder = durationMinutes % 60
        if remainder == 0 { return "\(hours) 小時" }
        return "\(hours) 小時 \(remainder) 分"
    }

    var summary: String {
        switch mode {
        case .off: return "未啟用"
        case .remind: return "\(weekdayText) \(timeText) 提醒"
        case .automatic: return "\(weekdayText) \(timeText) 自動充滿（\(durationText)）"
        }
    }

    /// 下一次排定時間（顯示用；若剛好就是現在，會回傳下週同一時間）。
    func nextOccurrence(after date: Date, calendar: Calendar = .current) -> Date? {
        guard isEnabled else { return nil }
        return calendar.nextDate(after: date,
                                 matching: matchingComponents,
                                 matchingPolicy: .nextTime,
                                 direction: .forward)
    }

    /// 最近一次已到時間、且還沒處理過的排定時刻。
    /// 超過 6 小時的錯過不補做，避免 App 好幾天沒開後一啟動就突然充滿。
    func dueOccurrence(now: Date, calendar: Calendar = .current) -> Date? {
        guard isEnabled,
              let previous = previousOccurrence(onOrBefore: now, calendar: calendar),
              now.timeIntervalSince(previous) <= Self.graceInterval else { return nil }
        if let lastTriggeredAt, lastTriggeredAt >= previous { return nil }
        return previous
    }

    static let graceInterval: TimeInterval = 6 * 3_600

    private var matchingComponents: DateComponents {
        var components = DateComponents()
        components.weekday = weekday
        components.hour = minutes / 60
        components.minute = minutes % 60
        components.second = 0
        return components
    }

    private func previousOccurrence(onOrBefore date: Date, calendar: Calendar) -> Date? {
        guard let start = calendar.date(byAdding: .day, value: -8, to: date),
              var candidate = calendar.nextDate(after: start,
                                                matching: matchingComponents,
                                                matchingPolicy: .nextTime,
                                                direction: .forward) else { return nil }
        while let next = calendar.nextDate(after: candidate,
                                           matching: matchingComponents,
                                           matchingPolicy: .nextTime,
                                           direction: .forward),
              next <= date {
            candidate = next
        }
        return candidate <= date ? candidate : nil
    }
}
