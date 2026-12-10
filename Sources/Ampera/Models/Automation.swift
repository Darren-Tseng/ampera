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
