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
    let availableLimits: [Int]

    var mclTemporarilyDisabled: Bool { mclEnabledState == 3 }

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

/// 只透過 PowerUI 讀取 MCL 狀態的輕量快照，供寫入後回讀驗證使用。
struct MCLStatus: Sendable {
    let supported: Bool
    let enabled: Bool
    let enabledState: UInt64
    let temporarilyDisabled: Bool
    let supportsTemporaryDisable: Bool
    let limit: Int?
    let availableLimits: [Int]
}
