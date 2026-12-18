import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct HistoryPoint: Identifiable {
    let id = UUID()
    let timestamp: Date
    let percentage: Int
    let temperature: Double?
    let powerWatts: Double
}

/// 每日電池摘要（M3 趨勢）。
struct DailyBatteryStat: Identifiable, Sendable {
    let id: String
    let day: Date
    let minPercentage: Int
    let maxPercentage: Int
    let avgPercentage: Double
    let avgTemperature: Double?
    let maxTemperature: Double?
    let avgPowerWatts: Double
    let sampleCount: Int
}

/// 充電上限變更紀錄（M2 驗收：每次變更都回讀並記錄）。
struct ChargeEvent: Identifiable, Sendable {
    let id: Int64
    let timestamp: Date
    let kind: String
    let fromLimit: Int?
    let toLimit: Int?
    let success: Bool
    let message: String

    var kindTitle: String {
        switch kind {
        case "set_limit": return "設定上限"
        case "restore_100": return "回復 100%"
        case "temporarily_disable": return "暫時解除"
        case "reapply_limit": return "恢復上限"
        case "schedule": return "排程切換"
        case "top_up": return "出發前充滿"
        case "top_up_expired": return "充滿結束"
        case "power_connected": return "接上電源"
        case "power_disconnected": return "拔除電源"
        case "system_override": return "系統校正"
        case "system_override_ended": return "校正結束"
        case "calibration_reminder": return "每週充滿提醒"
        case "calibration_auto": return "每週自動充滿"
        case "charge_reminder": return "充電到 80% 提醒"
        case "timed_charge_hold": return "定時充滿等待"
        case "timed_charge": return "定時充滿開始"
        case "timed_charge_complete": return "定時充滿完成"
        case "timed_charge_expired": return "定時充滿結束"
        default: return kind
        }
    }
}

final class HistoryStore {
    private var db: OpaquePointer?

    init(databaseURL: URL? = nil) {
        let url: URL
        if let databaseURL {
            url = databaseURL
        } else {
            let fileManager = FileManager.default
            let directory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Ampera", isDirectory: true)
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            url = directory.appendingPathComponent("history.sqlite")
        }
        guard sqlite3_open(url.path, &db) == SQLITE_OK else {
            db = nil
            return
        }
        sqlite3_exec(db,
            "PRAGMA journal_mode=WAL;" +
            "CREATE TABLE IF NOT EXISTS samples (ts REAL NOT NULL, pct INTEGER NOT NULL, temp REAL, power REAL);" +
            "CREATE INDEX IF NOT EXISTS idx_samples_ts ON samples(ts);" +
            "CREATE TABLE IF NOT EXISTS charge_events (" +
            "  id INTEGER PRIMARY KEY AUTOINCREMENT, ts REAL NOT NULL, kind TEXT NOT NULL," +
            "  from_limit INTEGER, to_limit INTEGER, success INTEGER NOT NULL, message TEXT NOT NULL);" +
            "CREATE INDEX IF NOT EXISTS idx_events_ts ON charge_events(ts);",
            nil, nil, nil)
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    func insert(_ snapshot: BatterySnapshot) {
        guard let db else { return }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT INTO samples (ts, pct, temp, power) VALUES (?, ?, ?, ?);", -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, snapshot.timestamp.timeIntervalSince1970)
        sqlite3_bind_int(statement, 2, Int32(snapshot.percentage))
        if let temperature = snapshot.temperatureCelsius {
            sqlite3_bind_double(statement, 3, temperature)
        } else {
            sqlite3_bind_null(statement, 3)
        }
        sqlite3_bind_double(statement, 4, snapshot.powerWatts)
        sqlite3_step(statement)
    }

    func insertChargeEvent(kind: String, fromLimit: Int?, toLimit: Int?, success: Bool, message: String) {
        guard let db else { return }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db,
            "INSERT INTO charge_events (ts, kind, from_limit, to_limit, success, message) VALUES (?, ?, ?, ?, ?, ?);",
            -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, Date().timeIntervalSince1970)
        sqlite3_bind_text(statement, 2, kind, -1, sqliteTransient)
        if let fromLimit { sqlite3_bind_int(statement, 3, Int32(fromLimit)) } else { sqlite3_bind_null(statement, 3) }
        if let toLimit { sqlite3_bind_int(statement, 4, Int32(toLimit)) } else { sqlite3_bind_null(statement, 4) }
        sqlite3_bind_int(statement, 5, success ? 1 : 0)
        sqlite3_bind_text(statement, 6, message, -1, sqliteTransient)
        sqlite3_step(statement)
    }

    func recentChargeEvents(limit: Int = 30) -> [ChargeEvent] {
        guard let db else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db,
            "SELECT id, ts, kind, from_limit, to_limit, success, message FROM charge_events ORDER BY id DESC LIMIT ?;",
            -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int(statement, 1, Int32(limit))
        var events: [ChargeEvent] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
            let timestamp = Date(timeIntervalSince1970: sqlite3_column_double(statement, 1))
            let kind = String(cString: sqlite3_column_text(statement, 2))
            let fromLimit: Int? = sqlite3_column_type(statement, 3) == SQLITE_NULL ? nil : Int(sqlite3_column_int(statement, 3))
            let toLimit: Int? = sqlite3_column_type(statement, 4) == SQLITE_NULL ? nil : Int(sqlite3_column_int(statement, 4))
            let success = sqlite3_column_int(statement, 5) != 0
            let message = String(cString: sqlite3_column_text(statement, 6))
            events.append(ChargeEvent(id: id, timestamp: timestamp, kind: kind,
                                      fromLimit: fromLimit, toLimit: toLimit,
                                      success: success, message: message))
        }
        return events
    }

    /// 最近一次「尚未結束」的系統校正開始時間；App 重啟後可沿用原本的開始時間。
    func latestSystemOverrideStart() -> Date? {
        guard let db else { return nil }
        let sql = """
        SELECT ts FROM charge_events
        WHERE kind = 'system_override'
          AND id > COALESCE((SELECT MAX(id) FROM charge_events WHERE kind = 'system_override_ended'), 0)
        ORDER BY id DESC LIMIT 1;
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return Date(timeIntervalSince1970: sqlite3_column_double(statement, 0))
    }

    func dailyStats(since date: Date) -> [DailyBatteryStat] {
        guard let db else { return [] }
        var statement: OpaquePointer?
        let sql = """
        SELECT strftime('%Y-%m-%d', ts, 'unixepoch', 'localtime') AS day,
               MIN(pct), MAX(pct), AVG(pct), AVG(temp), MAX(temp), AVG(power), COUNT(*)
        FROM samples
        WHERE ts >= ?
        GROUP BY day
        ORDER BY day ASC;
        """
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, date.timeIntervalSince1970)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current

        var stats: [DailyBatteryStat] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let dayCString = sqlite3_column_text(statement, 0) else { continue }
            let dayText = String(cString: dayCString)
            let day = formatter.date(from: dayText) ?? Date()
            let avgTemperature: Double? = sqlite3_column_type(statement, 4) == SQLITE_NULL
                ? nil : sqlite3_column_double(statement, 4)
            let maxTemperature: Double? = sqlite3_column_type(statement, 5) == SQLITE_NULL
                ? nil : sqlite3_column_double(statement, 5)
            stats.append(DailyBatteryStat(
                id: dayText,
                day: day,
                minPercentage: Int(sqlite3_column_int(statement, 1)),
                maxPercentage: Int(sqlite3_column_int(statement, 2)),
                avgPercentage: sqlite3_column_double(statement, 3),
                avgTemperature: avgTemperature,
                maxTemperature: maxTemperature,
                avgPowerWatts: sqlite3_column_double(statement, 6),
                sampleCount: Int(sqlite3_column_int(statement, 7))
            ))
        }
        return stats
    }

    func sampleCount(since date: Date) -> Int {
        guard let db else { return 0 }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM samples WHERE ts >= ?;", -1, &statement, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, date.timeIntervalSince1970)
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(statement, 0))
    }

    func samples(since date: Date, limit: Int = 3000) -> [HistoryPoint] {
        guard let db else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT ts, pct, temp, power FROM samples WHERE ts >= ? ORDER BY ts ASC LIMIT ?;", -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, date.timeIntervalSince1970)
        sqlite3_bind_int(statement, 2, Int32(limit))
        var points: [HistoryPoint] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let timestamp = Date(timeIntervalSince1970: sqlite3_column_double(statement, 0))
            let percentage = Int(sqlite3_column_int(statement, 1))
            let temperature: Double? = sqlite3_column_type(statement, 2) == SQLITE_NULL ? nil : sqlite3_column_double(statement, 2)
            let power = sqlite3_column_double(statement, 3)
            points.append(HistoryPoint(timestamp: timestamp, percentage: percentage, temperature: temperature, powerWatts: power))
        }
        return points
    }

    /// 依最近 `lookbackDays` 天的歷史樣本學習兩段充電時間（低於 80% 速率、80% → 100% 時間）。
    /// 唯讀，不更動系統設定。
    func chargeTimeEstimate(lookbackDays: Int = ChargeTimeLearner.lookbackDays, now: Date = Date()) -> ChargeTimeEstimate {
        let since = now.addingTimeInterval(-Double(lookbackDays) * 86_400)
        return ChargeTimeLearner.learn(samples: samples(since: since, limit: 1_000_000))
    }
}
