import SwiftUI
import AppKit

@main
struct AmperaApp: App {
    @StateObject private var model = AppModel()

    init() {
        if CommandLine.arguments.contains("--dump") {
            DumpTool.run()
            exit(0)
        }
    }

    var body: some Scene {
        WindowGroup("Ampera", id: "dashboard") {
            DashboardView()
                .environmentObject(model)
        }
        .defaultSize(width: 900, height: 620)

        MenuBarExtra {
            MenuBarPanel()
                .environmentObject(model)
        } label: {
            Text(model.snapshot.map { "\($0.percentage)%" } ?? "--")
        }
    }
}

struct MenuBarPanel: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let snapshot = model.snapshot {
            Text("\(snapshot.percentage)% · \(snapshot.stateText)")
            Text("電池溫度 " + (snapshot.temperatureCelsius.map { String(format: "%.1f°C", $0) } ?? "—"))
            Text("功率 " + String(format: "%.1f W", snapshot.powerWatts))
            Text("充電上限 " + (snapshot.chargeLimit.map { "\($0)%" } ?? "—"))
            Divider()
        }
        Button("開啟儀表板") {
            openWindow(id: "dashboard")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        Button("結束 Ampera") {
            NSApplication.shared.terminate(nil)
        }
    }
}

enum DumpTool {
    static func run() {
        guard let snapshot = BatteryReader.read() else {
            print("{\"error\": \"no battery data\"}")
            return
        }
        let dictionary: [String: Any] = [
            "percentage": snapshot.percentage,
            "is_charging": snapshot.isCharging,
            "external_connected": snapshot.externalConnected,
            "fully_charged": snapshot.fullyCharged,
            "voltage_mv": snapshot.voltageMillivolts,
            "amperage_ma": snapshot.amperageMilliamps,
            "power_w": snapshot.powerWatts,
            "temperature_c": snapshot.temperatureCelsius ?? NSNull(),
            "cycle_count": snapshot.cycleCount,
            "design_capacity_mah": snapshot.designCapacity,
            "max_capacity_mah": snapshot.maxCapacity,
            "current_capacity_mah": snapshot.currentCapacity,
            "health_percent": snapshot.healthPercent,
            "time_remaining_min": snapshot.timeRemainingMinutes ?? NSNull(),
            "adapter_watts": snapshot.adapterWatts ?? NSNull(),
            "adapter_voltage_mv": snapshot.adapterVoltageMillivolts ?? NSNull(),
            "adapter_current_ma": snapshot.adapterAmperageMilliamps ?? NSNull(),
            "system_load_mw": snapshot.systemLoadMilliwatts ?? NSNull(),
            "charge_limit": snapshot.chargeLimit ?? NSNull(),
            "mcl_supported": snapshot.mclSupported,
            "mcl_enabled": snapshot.mclEnabled,
            "available_limits": snapshot.availableLimits,
            "state": snapshot.stateText
        ]
        if let data = try? JSONSerialization.data(withJSONObject: dictionary, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: data, encoding: .utf8) {
            print(text)
        }
    }
}
