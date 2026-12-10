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
    let availableLimits: [Int]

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
