import Foundation
import IOKit
import CAmperaBridge

enum BatteryReader {
    static func read() -> BatterySnapshot? {
        guard let props = registryProperties() else { return nil }
        let battery = props["BatteryData"] as? [String: Any] ?? [:]

        func int(_ value: Any?) -> Int? {
            guard let number = value as? NSNumber else { return nil }
            return number.intValue
        }
        func int64(_ value: Any?) -> Int? {
            guard let number = value as? NSNumber else { return nil }
            return Int(clamping: number.int64Value)
        }
        func double(_ value: Any?) -> Double? {
            (value as? NSNumber)?.doubleValue
        }
        func bool(_ value: Any?) -> Bool {
            (value as? NSNumber)?.boolValue ?? false
        }

        let percentage = int(props["CurrentCapacity"]) ?? 0
        let externalConnected = bool(props["ExternalConnected"])
        let isCharging = bool(props["IsCharging"])
        let fullyCharged = bool(props["FullyCharged"])
        let voltage = int(props["Voltage"]) ?? 0
        let amperage = int64(props["Amperage"]) ?? 0
        let cycles = int(props["CycleCount"]) ?? int(battery["CycleCount"]) ?? 0
        let designCapacity = int(battery["DesignCapacity"]) ?? 0
        let maxCapacity = int(battery["AppleRawMaxCapacity"])
            ?? int(props["AppleRawMaxCapacity"])
            ?? int(battery["NominalChargeCapacity"])
            ?? 0
        let currentCapacity = int(battery["AppleRawCurrentCapacity"])
            ?? int(battery["RemainingCapacity"])
            ?? 0
        let health = designCapacity > 0 ? Double(maxCapacity) / Double(designCapacity) * 100.0 : 0

        var timeRemaining: Int?
        if isCharging {
            if let toFull = int(props["AvgTimeToFull"]), toFull > 0, toFull != 65535 { timeRemaining = toFull }
        } else {
            if let toEmpty = int(props["TimeRemaining"]), toEmpty > 0, toEmpty != 65535 { timeRemaining = toEmpty }
        }

        let adapter = props["AdapterDetails"] as? [String: Any] ?? [:]
        let telemetry = props["PowerTelemetryData"] as? [String: Any] ?? [:]

        var smc = ampera_smc_readings()
        let smcOK = ampera_smc_read(&smc) && smc.ok
        var temperature = smcOK && smc.temperature_c > 0 && smc.temperature_c < 120 ? smc.temperature_c : nil
        if temperature == nil, let raw = double(battery["Temperature"]) {
            temperature = raw / 10.0 - 273.15
        }

        let mclStatus = MCLReader.read()
        let limits = mclStatus?.availableLimits ?? []
        let chargeLimit = mclStatus?.limit
        let mclSupported = mclStatus?.supported ?? false
        let mclEnabled = mclStatus?.enabled ?? false
        let mclEnabledState = mclStatus?.enabledState ?? 0

        return BatterySnapshot(
            timestamp: Date(),
            percentage: percentage,
            isCharging: isCharging,
            externalConnected: externalConnected,
            fullyCharged: fullyCharged,
            voltageMillivolts: voltage,
            amperageMilliamps: amperage,
            powerWatts: Double(voltage) * Double(amperage) / 1_000_000.0,
            temperatureCelsius: temperature,
            cycleCount: cycles,
            designCapacity: designCapacity,
            maxCapacity: maxCapacity,
            currentCapacity: currentCapacity,
            healthPercent: health,
            timeRemainingMinutes: timeRemaining,
            adapterWatts: int(adapter["Watts"]),
            adapterVoltageMillivolts: int(adapter["Voltage"]),
            adapterAmperageMilliamps: int(adapter["Current"]),
            systemLoadMilliwatts: int64(telemetry["SystemLoad"]),
            chargeLimit: chargeLimit,
            mclSupported: mclSupported,
            mclEnabled: mclEnabled,
            mclEnabledState: mclEnabledState,
            mclSupportsTemporaryDisable: mclStatus?.supportsTemporaryDisable ?? false,
            effectiveChargeLimit: mclStatus?.effectiveLimit,
            availableLimits: limits
        )
    }

    private static func registryProperties() -> [String: Any]? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        let entry = IOIteratorNext(iterator)
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        var propertiesRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &propertiesRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let properties = propertiesRef else {
            return nil
        }
        let cfDictionary = properties.takeRetainedValue()
        let nsDictionary = cfDictionary as NSDictionary
        return nsDictionary as? [String: Any]
    }
}

/// 只讀 MCL 的輕量查詢：寫入驗證與選單列刷新都可安全地在背景執行。
enum MCLReader {
    static func read() -> MCLStatus? {
        var state = ampera_mcl_state()
        guard ampera_mcl_read(&state) else { return nil }
        var limits: [Int] = []
        if state.limit_count > 0 {
            var raw = [Int32](repeating: 0, count: 8)
            ampera_mcl_limits(&state, &raw, 8)
            limits = raw.prefix(Int(state.limit_count)).map { Int($0) }
        }
        return MCLStatus(
            supported: state.supported,
            enabled: state.mcl_enabled,
            enabledState: state.enabled_state,
            temporarilyDisabled: state.enabled_state == 3,
            supportsTemporaryDisable: state.supports_temporary_disable,
            limit: state.current_limit > 0 ? Int(state.current_limit) : nil,
            targetLimit: state.supports_target_limit && state.target_limit > 0
                ? Int(state.target_limit) : nil,
            currentChargeLimit: state.supports_effective_limit && state.effective_limit > 0
                ? Int(state.effective_limit) : nil,
            availableLimits: limits
        )
    }
}
