import Foundation

/// 由本機歷史充電資料學到的兩段充電時間模型：
/// 「低於 80% → 80%」的每 % 分鐘數，以及「80% → 100%」的總分鐘數。
struct ChargeTimeEstimate: Equatable, Sendable {
    /// 低於 80% 時，每上升 1% 所需的分鐘數。
    let below80MinutesPerPercent: Double
    let below80SampleCount: Int
    /// 80% → 100% 所需的分鐘數。
    let minutes80To100: Double
    let from80To100SampleCount: Int

    static let fallback = ChargeTimeEstimate(below80MinutesPerPercent: 1.5,
                                             below80SampleCount: 0,
                                             minutes80To100: 70,
                                             from80To100SampleCount: 0)

    var hasBelow80Data: Bool { below80SampleCount > 0 }
    var has80To100Data: Bool { from80To100SampleCount > 0 }

    /// 目前電量 → 80% 的估計時間（分鐘）。>= 80 回傳 0。
    func minutesTo80(from percentage: Int) -> Double {
        guard percentage < 80 else { return 0 }
        return Double(80 - percentage) * below80MinutesPerPercent
    }

    /// 目前電量 → 100% 的估計時間（分鐘）；<80 回傳完整的 80→100 時間；80..99 依比例分攤；>=100 回傳 0。
    func minutes80To100(from percentage: Int) -> Double {
        if percentage < 80 { return minutes80To100 }
        if percentage >= 100 { return 0 }
        return Double(100 - percentage) / 20 * minutes80To100
    }

    /// 目前電量 → 100% 的總估計時間（分鐘）。<80 = minutesTo80 + minutes80To100；>=80 = minutes80To100。
    func minutesToFull(from percentage: Int) -> Double {
        if percentage < 80 {
            return minutesTo80(from: percentage) + minutes80To100(from: percentage)
        }
        return minutes80To100(from: percentage)
    }
}

/// 從歷史樣本切出「充電段（episode）」並學習兩段充電時間。
enum ChargeTimeLearner {
    /// 只使用最近 60 天的樣本。
    static let lookbackDays = 60

    /// 與前一樣本相隔超過此秒數視為資料中斷（睡眠 / App 未執行），結束 episode。
    private static let gapThreshold: TimeInterval = 180
    /// 功率高於此瓦數視為充電中。
    private static let chargingPowerThreshold: Double = 0.5
    /// 低於 80% 的速率樣本至少要有 3% 的 span，避免 78→80 之類的短雜訊。
    private static let minimumBelow80Span = 3
    /// 接受的低於 80% 速率範圍（分 / %）。
    private static let below80RateRange: ClosedRange<Double> = 0.05...15
    /// 接受的 80→100 時間範圍（分鐘）。
    private static let from80To100DurationRange: ClosedRange<Double> = 5...240

    static func learn(samples: [HistoryPoint]) -> ChargeTimeEstimate {
        let episodes = chargingEpisodes(from: samples)

        var below80Rates: [(rate: Double, span: Int)] = []
        var from80To100Durations: [Double] = []

        for episode in episodes {
            guard let start = episode.first else { continue }
            let startPercentage = start.percentage
            let t80 = crossing(episode, threshold: 80)
            let t100 = crossing(episode, threshold: 100)

            // 低於 80 的速率：起點 < 80、有越過 80、且 span >= 3。
            if let t80, startPercentage < 80 {
                let span = 80 - startPercentage
                if span >= minimumBelow80Span {
                    let minutes = t80.timeIntervalSince(start.timestamp) / 60
                    let rate = minutes / Double(span)
                    if below80RateRange.contains(rate) {
                        below80Rates.append((rate, span))
                    }
                }
            }

            // 80→100 時間：起點 <= 80，同時越過 80 與 100，且 t100 > t80。
            if let t80, let t100, startPercentage <= 80, t100 > t80 {
                let duration = t100.timeIntervalSince(t80) / 60
                if from80To100DurationRange.contains(duration) {
                    from80To100Durations.append(duration)
                }
            }
        }

        // 低於 80：以 span 為權重的加權平均；沒有資料 → fallback。
        let totalSpan = below80Rates.reduce(0) { $0 + $1.span }
        let below80MinutesPerPercent: Double
        if totalSpan > 0 {
            let weightedSum = below80Rates.reduce(0) { $0 + $1.rate * Double($1.span) }
            below80MinutesPerPercent = weightedSum / Double(totalSpan)
        } else {
            below80MinutesPerPercent = ChargeTimeEstimate.fallback.below80MinutesPerPercent
        }

        // 80→100：中位數；沒有資料 → fallback。
        let minutes80To100: Double
        if from80To100Durations.isEmpty {
            minutes80To100 = ChargeTimeEstimate.fallback.minutes80To100
        } else {
            let sorted = from80To100Durations.sorted()
            let middle = sorted.count / 2
            if sorted.count % 2 == 1 {
                minutes80To100 = sorted[middle]
            } else {
                minutes80To100 = (sorted[middle - 1] + sorted[middle]) / 2
            }
        }

        return ChargeTimeEstimate(below80MinutesPerPercent: below80MinutesPerPercent,
                                  below80SampleCount: below80Rates.count,
                                  minutes80To100: minutes80To100,
                                  from80To100SampleCount: from80To100Durations.count)
    }

    // MARK: - Episode 切分

    /// 依時間排序後切出充電段。規則見 .tmp/timed-charge-spec.md 第 2.2 節。
    private static func chargingEpisodes(from samples: [HistoryPoint]) -> [[HistoryPoint]] {
        let sorted = samples.sorted { $0.timestamp < $1.timestamp }
        var episodes: [[HistoryPoint]] = []
        var current: [HistoryPoint] = []
        var lowPowerStart: Date?
        var previous: HistoryPoint?

        func closeEpisode() {
            if !current.isEmpty {
                episodes.append(current)
            }
            current = []
            lowPowerStart = nil
        }

        for sample in sorted {
            let charging = sample.powerWatts > chargingPowerThreshold

            if current.isEmpty {
                // 目前 episode 為空：遇到充電中的樣本才開始；連續資料中電量上升也可視為開始。
                let withinGap = previous.map { sample.timestamp.timeIntervalSince($0.timestamp) <= gapThreshold } ?? false
                let rising = withinGap && sample.percentage > (previous?.percentage ?? 0)
                if charging || rising {
                    current = [sample]
                    lowPowerStart = nil
                }
                previous = sample
                continue
            }

            let last = current[current.count - 1]
            let delta = sample.timestamp.timeIntervalSince(last.timestamp)

            if delta > gapThreshold {
                // 資料中斷 / 睡眠：結束目前 episode；目前樣本若正在充電則另起新 episode。
                closeEpisode()
                if charging {
                    current = [sample]
                }
                previous = sample
                continue
            }

            if sample.percentage < last.percentage {
                // 電量下降：結束 episode（下降的樣本不納入）。
                closeEpisode()
                previous = sample
                continue
            }

            if sample.percentage == last.percentage && sample.powerWatts <= chargingPowerThreshold {
                // 電量不變且功率 <= 0.5W：從第一次出現起算，持續 >= 180 秒才結束 episode；
                // 短暫掉功率（例如 40 秒掉到 -1W）會被橋接，不中斷 episode。
                if lowPowerStart == nil {
                    lowPowerStart = sample.timestamp
                }
                if let lowPowerStart, sample.timestamp.timeIntervalSince(lowPowerStart) >= gapThreshold {
                    closeEpisode()
                    previous = sample
                    continue
                }
                current.append(sample)
                previous = sample
                continue
            }

            // 電量上升，或功率 > 0.5W：繼續，並清除低功率計時。
            current.append(sample)
            lowPowerStart = nil
            previous = sample
        }

        closeEpisode()
        return episodes
    }

    /// 找出 episode 越過門檻（80 / 100）的時間；跨門檻時線性內插。
    private static func crossing(_ episode: [HistoryPoint], threshold: Int) -> Date? {
        guard let index = episode.firstIndex(where: { $0.percentage >= threshold }) else { return nil }
        let current = episode[index]
        guard index > 0 else { return current.timestamp }
        let previous = episode[index - 1]
        guard previous.percentage < threshold, current.percentage > previous.percentage else {
            return current.timestamp
        }
        let fraction = Double(threshold - previous.percentage) / Double(current.percentage - previous.percentage)
        let interval = current.timestamp.timeIntervalSince(previous.timestamp)
        return previous.timestamp.addingTimeInterval(fraction * interval)
    }
}

/// 進行中的定時充滿 session（保存在 UserDefaults，App 重啟後可沿用）。
struct TimedChargeSession: Codable, Sendable, Equatable {
    var target: Date
    var previousLimit: Int
    var createdAt: Date
    var releasedAt: Date?
    var bufferMinutes: Int
    var notifiedTarget: Bool

    static let defaultBufferMinutes = 5
    static let graceInterval: TimeInterval = 20 * 60
    static let storageKey = "timedChargeSession.v1"

    init(target: Date,
         previousLimit: Int,
         createdAt: Date = Date(),
         releasedAt: Date? = nil,
         bufferMinutes: Int = TimedChargeSession.defaultBufferMinutes,
         notifiedTarget: Bool = false) {
        self.target = target
        self.previousLimit = previousLimit
        self.createdAt = createdAt
        self.releasedAt = releasedAt
        self.bufferMinutes = bufferMinutes
        self.notifiedTarget = notifiedTarget
    }

    static func load() -> TimedChargeSession? {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(TimedChargeSession.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }
}

/// 定時充滿的排程計畫（最晚開始、解除上限、預估充滿時間）。
struct TimedChargePlan: Equatable, Sendable {
    let target: Date
    let bufferMinutes: Int
    let planningDeadline: Date
    let currentPercentage: Int
    let protectionLimit: Int
    let externalConnected: Bool
    let minutesBelow80: Double
    let minutes80To100: Double
    let totalMinutesFromNow: Double
    let latestStartAt: Date
    let releaseLimitAt: Date
    let expectedFullAt: Date
    let isOnTime: Bool
    let isBufferFeasible: Bool
    let latenessMinutes: Double
}

enum TimedChargePlanner {
    /// 依目前電量、保護上限與學習模型計算定時充滿計畫。
    /// - Parameter releasedAt: 非 nil 表示上限已解除、正在充電中；此時預估充滿時間改以「現在 + 剩餘時間」計算。
    static func plan(target: Date,
                     bufferMinutes: Int,
                     protectionLimit: Int,
                     currentPercentage: Int,
                     externalConnected: Bool,
                     estimate: ChargeTimeEstimate,
                     now: Date = Date(),
                     releasedAt: Date? = nil) -> TimedChargePlan {
        let buffer = max(0, bufferMinutes)
        let planningDeadline = target.addingTimeInterval(-Double(buffer) * 60)
        let pct = min(max(currentPercentage, 0), 100)
        let minutesBelow80 = estimate.minutesTo80(from: pct)
        let minutes80To100 = estimate.minutes80To100(from: pct)
        let totalSeconds = (minutesBelow80 + minutes80To100) * 60
        let limit = min(max(protectionLimit, 80), 100)
        let limitToFullSeconds = Double(100 - limit) / 20 * estimate.minutes80To100 * 60

        // 目前電量到保護上限的估計秒數。
        let reachLimitSeconds: Double
        if pct >= limit {
            reachLimitSeconds = 0
        } else if pct < 80 {
            reachLimitSeconds = (Double(80 - pct) * estimate.below80MinutesPerPercent
                + Double(max(0, limit - 80)) / 20 * estimate.minutes80To100) * 60
        } else {
            reachLimitSeconds = Double(limit - pct) / 20 * estimate.minutes80To100 * 60
        }

        let naiveFullAt = now.addingTimeInterval(totalSeconds)
        let feasibleFromNow = naiveFullAt <= planningDeadline
        let expectedFullAt: Date
        let isBufferFeasible: Bool
        if releasedAt != nil {
            // 已解除上限、充電中：直接以現在起算的剩餘時間預估充滿時間。
            expectedFullAt = naiveFullAt
            isBufferFeasible = expectedFullAt <= planningDeadline
        } else {
            expectedFullAt = max(planningDeadline, naiveFullAt)
            isBufferFeasible = feasibleFromNow
        }
        let latestStartAt = planningDeadline.addingTimeInterval(-totalSeconds)

        let releaseLimitAt: Date
        if pct > limit {
            // 電量已高於保護上限：解除前不會充電，最早只能在最晚開始時間解除。
            releaseLimitAt = max(now, latestStartAt)
        } else {
            let desired = planningDeadline.addingTimeInterval(-limitToFullSeconds)
            if now.addingTimeInterval(reachLimitSeconds) <= desired {
                // 會先充到保護上限等待，時間到再解除。
                releaseLimitAt = desired
            } else {
                // 時間不足：立刻解除。
                releaseLimitAt = now
            }
        }

        let isOnTime = expectedFullAt <= target.addingTimeInterval(1)
        let latenessMinutes = max(0, expectedFullAt.timeIntervalSince(target)) / 60

        return TimedChargePlan(target: target,
                               bufferMinutes: buffer,
                               planningDeadline: planningDeadline,
                               currentPercentage: pct,
                               protectionLimit: limit,
                               externalConnected: externalConnected,
                               minutesBelow80: minutesBelow80,
                               minutes80To100: minutes80To100,
                               totalMinutesFromNow: minutesBelow80 + minutes80To100,
                               latestStartAt: latestStartAt,
                               releaseLimitAt: releaseLimitAt,
                               expectedFullAt: expectedFullAt,
                               isOnTime: isOnTime,
                               isBufferFeasible: isBufferFeasible,
                               latenessMinutes: latenessMinutes)
    }

    /// 便利多載：從 session 與 snapshot 取資料（snapshot 只用到 percentage / externalConnected）。
    static func plan(session: TimedChargeSession,
                     snapshot: BatterySnapshot,
                     estimate: ChargeTimeEstimate,
                     now: Date = Date()) -> TimedChargePlan {
        plan(target: session.target,
             bufferMinutes: session.bufferMinutes,
             protectionLimit: session.previousLimit,
             currentPercentage: snapshot.percentage,
             externalConnected: snapshot.externalConnected,
             estimate: estimate,
             now: now,
             releasedAt: session.releasedAt)
    }

    /// 下一個 hour:minute（今天若已過則明天），固定用於 UI 預設與選單快捷。
    static func nextTarget(hour: Int, minute: Int, after now: Date = Date(), calendar: Calendar = .current) -> Date {
        let clampedHour = min(max(hour, 0), 23)
        let clampedMinute = min(max(minute, 0), 59)
        let startOfToday = calendar.startOfDay(for: now)
        var candidate = calendar.date(bySettingHour: clampedHour, minute: clampedMinute, second: 0, of: startOfToday)
            ?? startOfToday.addingTimeInterval(TimeInterval(clampedHour * 3600 + clampedMinute * 60))
        if candidate <= now {
            candidate = calendar.date(byAdding: .day, value: 1, to: candidate)
                ?? candidate.addingTimeInterval(86_400)
        }
        return candidate
    }
}
