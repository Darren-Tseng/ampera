import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var glass: SystemGlassAppearance

    @State private var showReleaseConfirm = false

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.5.3"
    }

    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "9"
    }

    private var dataURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ampera", isDirectory: true)
            .appendingPathComponent("history.sqlite")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                startupCard
                notificationCard
                automationCard
                calibrationCard
                safetyCard
                aboutCard
            }
            .padding(24)
            .frame(maxWidth: 780)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog("解除所有充電控制？",
                             isPresented: $showReleaseConfirm) {
            Button("解除控制", role: .destructive) {
                Task { await model.releaseAllControls() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("會把上限設回 100%、停用排程、取消出發前充滿、定時充滿與每週自動充滿。App 本身與歷史資料不會被刪除。")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Color.accentColor, Color.teal],
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 64, height: 64)

            VStack(alignment: .leading, spacing: 4) {
                Text("設定")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                Text("啟動、通知、自動化與安全選項")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(22)
        .amperaGlassPanel(cornerRadius: 28, tint: Color.accentColor.opacity(0.22))
    }

    // MARK: - Cards

    private var startupCard: some View {
        settingCard(title: "啟動", systemImage: "power") {
            Toggle(isOn: Binding(get: { model.launchAtLogin },
                                 set: { model.setLaunchAtLogin($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("登入時自動啟動 Ampera")
                    Text("開機後在選單列常駐，排程才能持續運作")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            HStack(spacing: 8) {
                Circle()
                    .fill(model.loginItemState.isEnabled ? Color.green : Color.secondary)
                    .frame(width: 6, height: 6)
                Text("系統狀態：" + model.loginItemState.description)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if model.loginItemState == .requiresApproval {
                Button("開啟登入項目設定") {
                    model.openLoginItemSettings()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Text("需要 App 位於 /Applications 且簽章有效；從 build 目錄執行時系統可能拒絕註冊。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private var notificationCard: some View {
        settingCard(title: "通知", systemImage: "bell") {
            Toggle(isOn: $model.notificationsEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("變更時傳送系統通知")
                    Text("上限切換、排程、出發前充滿與失敗都會通知")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            Divider().opacity(0.4)

            Toggle(isOn: $model.charge80ReminderEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("充電到 80% 時彈出提醒")
                    Text(model.notificationsEnabled
                         ? "接上電源充到 80% 時發送系統通知；每次充電只提醒一次，掉回 80% 以下後重新計算"
                         : "需先開啟上方的系統通知")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .disabled(!model.notificationsEnabled)
        }
    }

    private var automationCard: some View {
        settingCard(title: "自動化", systemImage: "calendar.badge.clock") {
            Toggle(isOn: Binding(get: { model.schedule.enabled },
                                 set: { model.setScheduleEnabled($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("啟用充電排程")
                    Text(model.schedule.rules.isEmpty
                         ? "尚未建立規則，可在側邊欄「排程」新增"
                         : "\(model.schedule.rules.count) 條規則 · 其他時間 \(model.schedule.fallbackLimit)%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .disabled(!(model.snapshot?.mclSupported ?? false))

            if let topUp = model.topUp {
                HStack {
                    Label("出發前充滿進行中", systemImage: "airplane.departure")
                        .font(.caption)
                    Spacer()
                    Text(topUp.deadline, style: .relative)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }


    private var calibrationCard: some View {
        let plan = model.calibrationPlan
        return settingCard(title: "每週校準充滿", systemImage: "calendar.badge.clock") {
            Text("macOS 的電池校正時機由系統決定，App 無法指定。此設定只會在固定時間主動安排一次充滿，先滿足校正條件，降低它在不方便時突然發生的機率。")
                .fixedSize(horizontal: false, vertical: true)

            Picker("模式", selection: calibrationModeBinding) {
                ForEach(CalibrationPlan.Mode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if !(model.snapshot?.mclSupported ?? false) {
                Label("此系統不支援原生充電上限，自動充滿不會生效，僅提醒仍可使用。",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption2)
                    .foregroundStyle(Color.orange)
            }

            if plan.isEnabled {
                HStack(spacing: 14) {
                    Picker("星期", selection: calibrationWeekdayBinding) {
                        ForEach(1...7, id: \.self) { day in
                            Text(Self.weekdayNames[day - 1]).tag(day)
                        }
                    }
                    .frame(maxWidth: 150)

                    DatePicker("時間", selection: calibrationTimeBinding,
                               displayedComponents: .hourAndMinute)
                        .frame(maxWidth: 190)
                }

                Picker("充滿時間", selection: calibrationDurationBinding) {
                    ForEach([60, 120, 180, 240], id: \.self) { minutes in
                        Text("\(minutes / 60) 小時").tag(minutes)
                    }
                }
                .frame(maxWidth: 200)

                if let next = model.calibrationNextDate {
                    Label("下次：\(Self.calibrationFormatter.string(from: next)) · \(plan.mode.detail)",
                          systemImage: "clock")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text(plan.mode.detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Text("自動充滿需要接上電源；未接電源時只會提醒。錯過超過 6 小時不會補做；進行中可在「充電保護」頁取消。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("可在方便的時間（例如週日晚上）安排一次充滿，避免 macOS 在出門前突然忽略上限。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var calibrationModeBinding: Binding<CalibrationPlan.Mode> {
        Binding(get: { model.calibrationPlan.mode },
                set: { model.setCalibrationMode($0) })
    }

    private var calibrationWeekdayBinding: Binding<Int> {
        Binding(get: { model.calibrationPlan.weekday },
                set: { value in model.updateCalibrationPlan { $0.weekday = value } })
    }

    private var calibrationDurationBinding: Binding<Int> {
        Binding(get: { model.calibrationPlan.durationMinutes },
                set: { value in model.updateCalibrationPlan { $0.durationMinutes = value } })
    }

    private var calibrationTimeBinding: Binding<Date> {
        Binding(get: {
            let minutes = model.calibrationPlan.minutes
            return Calendar.current.date(bySettingHour: minutes / 60,
                                         minute: minutes % 60,
                                         second: 0,
                                         of: Date()) ?? Date()
        }, set: { date in
            let components = Calendar.current.dateComponents([.hour, .minute], from: date)
            let minutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
            model.updateCalibrationPlan { $0.minutes = minutes }
        })
    }

    private static let weekdayNames = ["週日", "週一", "週二", "週三", "週四", "週五", "週六"]

    private static let calibrationFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd（EEE）HH:mm"
        formatter.locale = Locale(identifier: "zh_TW")
        return formatter
    }()

    private var safetyCard: some View {
        settingCard(title: "安全", systemImage: "shield.lefthalf.filled") {
            Text("上限由 macOS powerd 保管；Ampera 結束或當掉都不會解除系統上限。所有變更都會回讀驗證並記錄。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("解除所有充電控制")
                    Text("上限 100%、排程停用、取消出發前充滿與定時充滿")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("一鍵解除…") {
                    showReleaseConfirm = true
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .disabled(model.isApplyingLimit)
            }

            Text("移除 App 前建議先按一次，確認系統回到 100% 無限制狀態。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private var aboutCard: some View {
        settingCard(title: "關於與資料", systemImage: "info.circle") {
            InfoRow(label: "版本", value: "\(version)（Build \(build)）")
            InfoRow(label: "私有 API", value: model.snapshot?.mclSupported == true ? "原生 MCL 可用" : "不可用（唯讀）")
            InfoRow(label: "歷史資料", value: "\(model.dataSampleCount) 筆（最近 30 天）")

            HStack(spacing: 10) {
                Button("在 Finder 顯示資料庫") {
                    NSWorkspace.shared.activateFileViewerSelecting([dataURL])
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("重新顯示導覽") {
                    model.showOnboardingAgain()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    // MARK: - Helpers

    private func settingCard<Content: View>(title: String,
                                            systemImage: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            VStack(alignment: .leading, spacing: 9) {
                content()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .amperaCard(cornerRadius: 20)
    }
}
