import Foundation
import SQLite3

struct HistoryPoint: Identifiable {
    let id = UUID()
    let timestamp: Date
    let percentage: Int
    let temperature: Double?
    let powerWatts: Double
}

final class HistoryStore {
    private var db: OpaquePointer?

    init() {
        let fileManager = FileManager.default
        let directory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ampera", isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("history.sqlite")
        guard sqlite3_open(url.path, &db) == SQLITE_OK else {
            db = nil
            return
        }
        sqlite3_exec(db,
            "PRAGMA journal_mode=WAL;" +
            "CREATE TABLE IF NOT EXISTS samples (ts REAL NOT NULL, pct INTEGER NOT NULL, temp REAL, power REAL);" +
            "CREATE INDEX IF NOT EXISTS idx_samples_ts ON samples(ts);",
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
}
