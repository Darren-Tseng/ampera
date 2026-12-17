import SwiftUI
import AppKit

/// 開發用：把各頁離屏渲染成 PNG，方便在沒有螢幕錄製權限的環境檢查版面。
/// 注意：離屏渲染無法合成 Liquid Glass，預覽會強制走材質版本；玻璃效果需實際開啟 App 檢視。
@MainActor
enum PreviewRenderer {
    nonisolated static func run(outputDirectory: String) {
        MainActor.assumeIsolated {
            renderAll(outputDirectory: outputDirectory)
        }
    }

    @MainActor
    private static func renderAll(outputDirectory: String) {
        let directory = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let previewSchedule = ChargeSchedule(enabled: true,
                                             fallbackLimit: 100,
                                             rules: [ScheduleRule(days: Set(1...7),
                                                                  startMinutes: 0,
                                                                  endMinutes: 1_439,
                                                                  limit: 80)])
        let previewTopUp = TopUpSession(deadline: Date().addingTimeInterval(7_200),
                                        previousLimit: 80,
                                        startedAt: Date())
        let previewCalibration = CalibrationPlan(mode: .automatic,
                                                 weekday: 1,
                                                 minutes: 21 * 60,
                                                 durationMinutes: 180)
        let previewEstimate = ChargeTimeEstimate(below80MinutesPerPercent: 1.46,
                                                 below80SampleCount: 3,
                                                 minutes80To100: 67,
                                                 from80To100SampleCount: 1)
        let now = Date()
        let previewTimedWaiting = TimedChargeSession(target: now.addingTimeInterval(3 * 3_600),
                                                     previousLimit: 80,
                                                     createdAt: now,
                                                     releasedAt: nil,
                                                     bufferMinutes: TimedChargeSession.defaultBufferMinutes)
        let previewTimedCharging = TimedChargeSession(target: now.addingTimeInterval(65 * 60),
                                                      previousLimit: 80,
                                                      createdAt: now.addingTimeInterval(-20 * 60),
                                                      releasedAt: now.addingTimeInterval(-10 * 60),
                                                      bufferMinutes: TimedChargeSession.defaultBufferMinutes)

        func makeModel(_ timed: TimedChargeSession?) -> AppModel {
            AppModel(previewSnapshot: BatterySnapshot.preview,
                     previewHistory: HistoryPoint.preview,
                     previewEvents: ChargeEvent.preview,
                     previewDailyStats: DailyBatteryStat.previewWeek,
                     previewSchedule: previewSchedule,
                     // 定時充滿與出發前充滿在真實 App 互斥；預覽 active 定時充滿時不顯示同時進行的出發前充滿。
                     previewTopUp: timed == nil ? previewTopUp : nil,
                     previewTimedCharge: timed,
                     previewChargeEstimate: previewEstimate,
                     previewCalibrationPlan: previewCalibration)
        }
        let model = makeModel(nil)
        let waitingModel = makeModel(previewTimedWaiting)
        let chargingModel = makeModel(previewTimedCharging)
        let sheetModel = AppModel(previewSnapshot: BatterySnapshot.preview,
                                  previewHistory: HistoryPoint.preview,
                                  previewEvents: ChargeEvent.preview,
                                  previewDailyStats: DailyBatteryStat.previewWeek,
                                  previewSchedule: previewSchedule,
                                  previewTopUp: nil,
                                  previewTimedCharge: nil,
                                  previewChargeEstimate: previewEstimate,
                                  previewCalibrationPlan: previewCalibration)
        let glass = SystemGlassAppearance()
        glass.forceOpaquePreview = true

        let protectionSize = CGSize(width: 1024, height: 1720)
        let pages: [(String, AnyView, CGSize)] = [
            ("overview", AnyView(OverviewView(selection: .constant("overview"))), CGSize(width: 1024, height: 820)),
            ("protection", AnyView(ChargeProtectionView()), protectionSize),
            ("schedule", AnyView(ScheduleView()), CGSize(width: 1024, height: 900)),
            ("history", AnyView(HistoryView()), CGSize(width: 1024, height: 1400)),
            ("health", AnyView(HealthView()), CGSize(width: 1024, height: 620)),
            ("charging", AnyView(ChargingView()), CGSize(width: 1024, height: 700)),
            ("about", AnyView(AboutView()), CGSize(width: 1024, height: 900)),
            ("settings", AnyView(SettingsView()), CGSize(width: 800, height: 1460)),
            ("onboarding", AnyView(OnboardingView()), CGSize(width: 600, height: 620))
        ]

        for dark in [false, true] {
            for (name, view, size) in pages {
                renderWindow(view, model: model, glass: glass, size: size, dark: dark,
                             name: "\(name)-\(dark ? "dark" : "light").png", directory: directory)
            }
            renderWindow(AnyView(ChargeProtectionView()), model: waitingModel, glass: glass,
                         size: protectionSize, dark: dark,
                         name: "protection-timed-\(dark ? "dark" : "light").png", directory: directory)
            renderWindow(AnyView(ChargeProtectionView()), model: chargingModel, glass: glass,
                         size: protectionSize, dark: dark,
                         name: "protection-timed-charging-\(dark ? "dark" : "light").png", directory: directory)
            renderWindow(AnyView(TimedChargeSheet { _, _ in }), model: sheetModel, glass: glass,
                         size: CGSize(width: 520, height: 760), dark: dark,
                         name: "timed-charge-sheet-\(dark ? "dark" : "light").png", directory: directory)
        }
    }

    @MainActor
    private static func renderWindow<V: View>(_ view: V,
                                              model: AppModel,
                                              glass: SystemGlassAppearance,
                                              size: CGSize,
                                              dark: Bool,
                                              name: String,
                                              directory: URL) {
        let content = ZStack {
            AmperaBackdrop()
            view
        }
        .environmentObject(model)
        .environmentObject(glass)
        .frame(width: size.width, height: size.height)

        let hosting = NSHostingView(rootView: content)
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(contentRect: hosting.frame,
                              styleMask: [.borderless],
                              backing: .buffered,
                              defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.4))
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()

        defer { window.orderOut(nil) }

        guard let representation = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            print("預覽失敗：\(name)")
            return
        }
        hosting.cacheDisplay(in: hosting.bounds, to: representation)
        guard let png = representation.representation(using: .png, properties: [:]) else {
            print("預覽編碼失敗：\(name)")
            return
        }
        do {
            try png.write(to: directory.appendingPathComponent(name))
            print("已輸出 \(name)")
        } catch {
            print("預覽寫入失敗：\(name) \(error.localizedDescription)")
        }
    }
}

// MARK: - Preview data

extension BatterySnapshot {
    static var preview: BatterySnapshot {
        BatterySnapshot(timestamp: Date(),
                        percentage: 82,
                        isCharging: false,
                        externalConnected: false,
                        fullyCharged: false,
                        voltageMillivolts: 12_180,
                        amperageMilliamps: -420,
                        powerWatts: -5.12,
                        temperatureCelsius: 31.6,
                        cycleCount: 148,
                        designCapacity: 4_563,
                        maxCapacity: 4_132,
                        currentCapacity: 3_129,
                        healthPercent: 90.6,
                        timeRemainingMinutes: 312,
                        adapterWatts: nil,
                        adapterVoltageMillivolts: nil,
                        adapterAmperageMilliamps: nil,
                        systemLoadMilliwatts: 5_120,
                        chargeLimit: 80,
                        mclSupported: true,
                        mclEnabled: true,
                        mclEnabledState: 1,
                        mclSupportsTemporaryDisable: true,
                        effectiveChargeLimit: 80,
                        availableLimits: [80, 85, 90, 95, 100])
    }
}

extension HistoryPoint {
    static var preview: [HistoryPoint] {
        let now = Date()
        return (0..<90).map { index in
            let progress = Double(index) / 89.0
            return HistoryPoint(timestamp: now.addingTimeInterval(Double(index - 89) * 40),
                                percentage: Int(78 + progress * 4),
                                temperature: 31.0 + progress * 0.8,
                                powerWatts: -4.8 + progress * 0.3)
        }
    }
}

extension DailyBatteryStat {
    static var previewWeek: [DailyBatteryStat] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<7).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            let index = 6 - offset
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            return DailyBatteryStat(id: formatter.string(from: day),
                                    day: day,
                                    minPercentage: 62 + index * 2,
                                    maxPercentage: 78 + index * 3,
                                    avgPercentage: 70 + Double(index) * 2,
                                    avgTemperature: 30.5 + Double(index) * 0.4,
                                    maxTemperature: 33.0 + Double(index) * 0.6,
                                    avgPowerWatts: -5.2 - Double(index) * 0.3,
                                    sampleCount: 8_000 + index * 120)
        }
    }
}

extension ChargeEvent {
    static var preview: [ChargeEvent] {
        let now = Date()
        return [
            ChargeEvent(id: 3, timestamp: now.addingTimeInterval(-640),
                        kind: "temporarily_disable", fromLimit: 80, toLimit: 100,
                        success: true, message: "已暫時解除充電上限，充電可至 100%；需要時可再恢復上限。"),
            ChargeEvent(id: 2, timestamp: now.addingTimeInterval(-2_400),
                        kind: "set_limit", fromLimit: 100, toLimit: 80,
                        success: true, message: "已將充電上限設為 80%，回讀驗證成功。"),
            ChargeEvent(id: 1, timestamp: now.addingTimeInterval(-86_400),
                        kind: "restore_100", fromLimit: 80, toLimit: 100,
                        success: true, message: "已回復 100%（解除上限），回讀驗證成功。")
        ]
    }
}
