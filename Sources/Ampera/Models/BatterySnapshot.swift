import Foundation

struct BatterySnapshot {
    let timestamp: Date
    let percentage: Int
    let isCharging: Bool
    let externalConnected: Bool
    let fullyCharged: Bool
    let voltageMillivolts: Int
    let amperageMilliamps: Int
    let powerWatts: Double
    let temperatureCelsius: Double?
    let cycleCount: Int
    let designCapacity: Int
    let maxCapacity: Int
    let currentCapacity: Int
    let healthPercent: Double
    let timeRemainingMinutes: Int?
    let adapterWatts: Int?
    let adapterVoltageMillivolts: Int?
    let adapterAmperageMilliamps: Int?
    let systemLoadMilliwatts: Int?
    let chargeLimit: Int?
    let mclSupported: Bool
    let mclEnabled: Bool
    /// 原生回報的 MCL 狀態：0 = 停用、1 = 啟用、3 = 暫時解除。
    let mclEnabledState: UInt64
    let mclSupportsTemporaryDisable: Bool
    /// 系統目前實際生效的上限（可能因電池校準而大於設定值）。
    let effectiveChargeLimit: Int?
    let availableLimits: [Int]

    var mclTemporarilyDisabled: Bool { mclEnabledState == 3 }

    /// 系統「有效上限」高於設定上限的原始訊號。
    /// 注意：使用者自己按「暫時解除上限」時也可能出現同樣的組合，因此 UI 提示請改用
    /// `isSystemCalibrationActive`，才不會把使用者自己的操作誤報成 macOS 校正。
    var isChargeLimitOverridden: Bool {
        guard let chargeLimit, let effectiveChargeLimit else { return false }
        return effectiveChargeLimit > chargeLimit
    }

    /// 真正可歸因於 macOS 電池校正（battery gauging）的暫時覆寫。
    /// 注意：`effectiveChargeLimit` 必須來自系統「實際套用的目標」（chargeLimitTargetSoC）；
    /// 舊的 currentChargeLimit 在校正結束後實測會殘留 100，會造成校正警告卡住不消失。
    var isSystemCalibrationActive: Bool {
        guard !mclTemporarilyDisabled else { return false }
        return isChargeLimitOverridden
    }

    /// 設定上限生效中（< 100、未暫時解除），但電池實際仍在充電且電量已高於上限。
    /// 2026-12-16 實測：macOS powerd 的 battery gauging（mitigation）會暫停 SOC limit policy，
    /// 但 chargeLimitTargetSoC 仍維持設定上限（80），只看 PowerUI 欄位會漏判；這種情況要靠行為訊號補足。
    var isChargingAboveConfiguredLimit: Bool {
        guard mclSupported, !mclTemporarilyDisabled,
              let limit = chargeLimit, limit < 100,
              externalConnected, percentage > limit else { return false }
        return isCharging || powerWatts > 0.5
    }

    /// 目前上限是否真的在限制充電（100% 等於沒有限制）。
    var isLimitActive: Bool {
        guard let chargeLimit else { return false }
        return chargeLimit < 100
    }

    var limitSummary: String {
        guard mclSupported else { return "此系統不支援" }
        guard let chargeLimit else { return "—" }
        if mclTemporarilyDisabled { return "暫時解除（可充至 100%）" }
        if chargeLimit >= 100 { return "100%（未限制）" }
        return "\(chargeLimit)%"
    }

    var stateText: String {
        if isCharging { return "充電中" }
        if externalConnected && fullyCharged { return "已充滿（外接電源）" }
        if externalConnected { return "已接電源（暫停充電）" }
        return "放電中"
    }

    var remainingText: String {
        guard let minutes = timeRemainingMinutes, minutes > 0, minutes < 2000 else { return "—" }
        let h = minutes / 60
        let m = minutes % 60
        return h > 0 ? "\(h) 小時 \(m) 分" : "\(m) 分"
    }
}

/// 綜合 PowerUI 欄位與實際充電行為，判斷 macOS 是否正暫停充電上限（電池校正 / gauging mitigation）。
/// 行為型判定（電量高於上限且仍在充電）需要持續一段寬限時間，避免剛到上限或切換上限時的瞬時過衝誤報。
struct ChargeOverrideDetector {
    enum State: Equatable {
        case inactive
        case pending
        case active
    }

    /// 行為型覆寫的持續時間門檻（秒）。
    static let overLimitChargeGrace: TimeInterval = 60

    private var chargingAboveLimitSince: Date?

    mutating func evaluate(snapshot: BatterySnapshot, now: Date = Date()) -> State {
        if snapshot.mclTemporarilyDisabled {
            chargingAboveLimitSince = nil
            return .inactive
        }
        if snapshot.isChargeLimitOverridden {
            chargingAboveLimitSince = nil
            return .active
        }
        guard snapshot.isChargingAboveConfiguredLimit else {
            chargingAboveLimitSince = nil
            return .inactive
        }
        let since = chargingAboveLimitSince ?? now
        chargingAboveLimitSince = since
        return now.timeIntervalSince(since) >= Self.overLimitChargeGrace ? .active : .pending
    }
}

/// 只透過 PowerUI 讀取 MCL 狀態的輕量快照，供寫入後回讀驗證使用。
struct MCLStatus: Sendable {
    let supported: Bool
    let enabled: Bool
    let enabledState: UInt64
    let temporarilyDisabled: Bool
    let supportsTemporaryDisable: Bool
    let limit: Int?
    /// PowerUI 的 chargeLimitTargetSoC：系統實際套用的充電目標 SoC（校正期間會暫時變成 100，結束後回落）。
    let targetLimit: Int?
    /// PowerUI 的 currentChargeLimit：舊的「有效上限」欄位。實測校正結束後可能殘留 100，只作為後備。
    let currentChargeLimit: Int?
    let availableLimits: [Int]

    /// 實際生效的充電上限：優先採用 chargeLimitTargetSoC，取不到才退回 currentChargeLimit。
    var effectiveLimit: Int? { targetLimit ?? currentChargeLimit }

    /// 與 `BatterySnapshot.isSystemCalibrationActive` 相同的判斷：排除使用者自己的「暫時解除」。
    var isCalibrationActive: Bool {
        guard !temporarilyDisabled else { return false }
        guard let limit, let effectiveLimit else { return false }
        return effectiveLimit > limit
    }
}
