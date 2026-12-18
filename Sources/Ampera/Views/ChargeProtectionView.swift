import SwiftUI

/// M2：充電上限控制。所有寫入都經由 AppModel → ChargingController，並在寫入後回讀驗證。
struct ChargeProtectionView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var glass: SystemGlassAppearance

    @State private var pendingLimit: Int?
    @State private var showTemporaryDisableConfirm = false
    @State private var showRestoreConfirm = false
    @State private var showTopUpSheet = false
    @State private var hoveredLimit: Int?

    private static let fallbackLimits = [80, 85, 90, 95, 100]

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let snapshot = model.snapshot {
                    if !snapshot.mclSupported {
                        unsupportedBanner
                    }
                    hero(snapshot)
                    if model.isSystemOverrideActive,
                       let configured = snapshot.chargeLimit {
                        ChargeOverrideBanner(configuredLimit: configured,
                                             effectiveLimit: snapshot.effectiveChargeLimit,
                                             percentage: snapshot.percentage,
                                             externalConnected: snapshot.externalConnected,
                                             startedAt: model.calibrationStartedAt)
                    }
                    if let message = model.controlMessage {
                        messageBanner(message)
                    }
                    limitPanel(snapshot)
                    actionRow(snapshot)
                    topUpCard(snapshot)
                    TimedChargeCard(snapshot: snapshot)
                    calibrationCard(snapshot)
                    historyCard
                    safetyCard(snapshot)
                } else {
                    ProgressView("正在讀取電池資料…")
                        .frame(maxWidth: .infinity, minHeight: 360)
                }
            }
            .padding(24)
            .frame(maxWidth: AmperaDesign.contentWidth)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog("套用充電上限",
                             isPresented: Binding(get: { pendingLimit != nil },
                                                  set: { if !$0 { pendingLimit = nil } }),
                             presenting: pendingLimit) { limit in
            Button("設為 \(limit)%") {
                pendingLimit = nil
                Task { await model.applyLimit(limit) }
            }
            Button("取消", role: .cancel) { pendingLimit = nil }
        } message: { limit in
            Text("系統會在電量達到 \(limit)% 時停止充電。此變更會寫入 macOS 原生充電上限並回讀驗證。")
        }
        .confirmationDialog("暫時解除充電上限？", isPresented: $showTemporaryDisableConfirm) {
            Button("暫時解除") {
                Task { await model.temporarilyDisableLimit() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("macOS 會暫時允許充電至 100%；需要時可隨時按「恢復上限」重新套用。")
        }
        .confirmationDialog("回復 100%（解除上限）？", isPresented: $showRestoreConfirm) {
            Button("回復 100%") {
                Task { await model.applyLimit(100) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("系統將不再限制充電上限，電池可充到 100%。")
        }
        .sheet(isPresented: $showTopUpSheet) {
            TopUpSheet(previousLimit: model.snapshot?.chargeLimit ?? model.lastProtectionLimit) { deadline in
                Task { await model.startTopUp(deadline: deadline) }
            }
        }
        .animation(glass.reduceMotion ? nil : .easeInOut(duration: 0.22), value: pendingLimit)
        .animation(glass.reduceMotion ? nil : .easeInOut(duration: 0.22), value: model.controlMessage)
    }

    // MARK: - Hero

    private func hero(_ snapshot: BatterySnapshot) -> some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("目前充電上限")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(snapshot.mclSupported ? (snapshot.chargeLimit.map { "\($0)" } ?? "—") : "—")
                        .font(.system(size: 62, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("%")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    if snapshot.mclTemporarilyDisabled {
                        StatusPill(text: "暫時解除中", color: .orange, systemImage: "bolt.slash")
                    } else if snapshot.isLimitActive {
                        StatusPill(text: "保護中", color: .green, systemImage: "checkmark.shield")
                    } else {
                        StatusPill(text: "未限制", color: .secondary, systemImage: "minus.circle")
                    }
                    StatusPill(text: "系統原生 MCL", color: .accentColor, systemImage: "lock.shield")
                }
                Text(heroSubtitle(snapshot))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            VStack(spacing: 10) {
                Image(systemName: BatteryGlyph.symbol(for: snapshot.percentage, charging: snapshot.isCharging))
                    .font(.system(size: 54))
                    .foregroundStyle(snapshot.isLimitActive ? Color.accentColor : Color.secondary)
                    .symbolEffect(.pulse, isActive: model.isApplyingLimit && !glass.reduceMotion)
                Text("\(snapshot.percentage)% · \(snapshot.stateText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .amperaGlassPanel(cornerRadius: 30,
                          tint: snapshot.isLimitActive ? Color.accentColor.opacity(0.30) : nil)
    }

    private func heroSubtitle(_ snapshot: BatterySnapshot) -> String {
        if snapshot.mclTemporarilyDisabled {
            return "macOS 暫時允許充電至 100%；可按「恢復上限」立即重新限制。"
        }
        if let limit = snapshot.chargeLimit, limit < 100 {
            return "電量達到 \(limit)% 後停止充電，減少長期滿電與高溫帶來的電池老化。"
        }
        return "目前沒有限制，電池可充到 100%。建議日常使用 80% 延緩衰減。"
    }

    // MARK: - Limit picker

    private func limitPanel(_ snapshot: BatterySnapshot) -> some View {
        let levels = snapshot.availableLimits.isEmpty ? Self.fallbackLimits : snapshot.availableLimits
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("選擇充電上限", systemImage: "slider.horizontal.3")
                    .font(.headline)
                Spacer()
                Text("macOS 原生支援 80–100%，5% 級距")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if #available(macOS 26.0, *), glass.effectiveGlassEnabled {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        ForEach(levels, id: \.self) { level in
                            limitPill(level, snapshot: snapshot)
                        }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ForEach(levels, id: \.self) { level in
                        limitPill(level, snapshot: snapshot)
                    }
                }
            }

            Text("點選即會套用；每次變更都會寫入、回讀驗證並記錄。設定 100% 等於不限制。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(20)
        .amperaCard(cornerRadius: 22)
    }

    private func limitPill(_ level: Int, snapshot: BatterySnapshot) -> some View {
        let isCurrent = snapshot.chargeLimit == level && !snapshot.mclTemporarilyDisabled
        let disabled = !snapshot.mclSupported || model.isApplyingLimit
        return Button {
            guard !isCurrent else { return }
            pendingLimit = level
        } label: {
            VStack(spacing: 3) {
                if model.isApplyingLimit && isCurrent {
                    ProgressView()
                        .controlSize(.small)
                        .frame(height: 20)
                } else {
                    Text("\(level)%")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .frame(height: 20)
                }
                Text(isCurrent ? "目前" : " ")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
                    .frame(height: 11)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background {
                if !glass.effectiveGlassEnabled {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(isCurrent ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.035))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .amperaGlassPanel(cornerRadius: 14,
                          tint: isCurrent ? Color.accentColor : nil,
                          interactive: true,
                          shadow: false)
        .scaleEffect(glass.reduceMotion ? 1 : (hoveredLimit == level ? 1.03 : 1))
        .opacity((!snapshot.mclSupported || model.isApplyingLimit) ? 0.55 : 1)
        .disabled(disabled || isCurrent)
        .onHover { hovering in
            guard !glass.reduceMotion else { return }
            if hovering {
                hoveredLimit = level
            } else if hoveredLimit == level {
                hoveredLimit = nil
            }
        }
        .animation(glass.reduceMotion ? nil : .easeOut(duration: 0.16), value: hoveredLimit)
        .accessibilityLabel("充電上限 \(level)%")
        .accessibilityAddTraits(isCurrent ? [.isSelected] : [])
    }

    // MARK: - Actions

    private func actionRow(_ snapshot: BatterySnapshot) -> some View {
        HStack(spacing: 12) {
            if snapshot.mclTemporarilyDisabled {
                Button {
                    Task { await model.reapplyProtectionLimit() }
                } label: {
                    Label("恢復上限 \(model.lastProtectionLimit)%", systemImage: "arrow.uturn.backward.circle")
                }
                .amperaGlassButtonStyle(prominent: true)
                .disabled(model.isApplyingLimit)
            } else if model.canTemporarilyDisable {
                Button {
                    showTemporaryDisableConfirm = true
                } label: {
                    Label("暫時解除上限", systemImage: "bolt.slash.circle")
                }
                .amperaGlassButtonStyle()
                .disabled(model.isApplyingLimit)
            }

            Button {
                showRestoreConfirm = true
            } label: {
                Label("回復 100%", systemImage: "battery.100")
            }
            .amperaGlassButtonStyle()
            .disabled(model.isApplyingLimit || !canRestore)

            Spacer()

            if model.isApplyingLimit {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("寫入並回讀驗證中…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var canRestore: Bool {
        guard let snapshot = model.snapshot else { return false }
        if snapshot.mclTemporarilyDisabled { return true }
        return (snapshot.chargeLimit ?? 100) < 100
    }

    // MARK: - 出發前充滿

    private func topUpCard(_ snapshot: BatterySnapshot) -> some View {
        Group {
            if let session = model.topUp {
                HStack(alignment: .center, spacing: 14) {
                    Image(systemName: "airplane.departure")
                        .font(.title2)
                        .foregroundStyle(Color.orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("出發前充滿中")
                            .font(.headline)
                        Text("目標 \(Self.deadlineFormatter.string(from: session.deadline))；到期或充滿後恢復 \(session.previousLimit)%。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(countdownText(session.deadline))
                            .font(.caption2)
                            .foregroundStyle(Color.orange)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 8)
                    Button("取消並恢復") {
                        Task { await model.cancelTopUp() }
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isApplyingLimit)
                }
            } else {
                HStack(alignment: .center, spacing: 14) {
                    Image(systemName: "airplane.departure")
                        .font(.title2)
                        .foregroundStyle(Color.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("出發前充滿")
                            .font(.headline)
                        Text("暫時解除上限，充到 100% 後或指定時間自動恢復保護上限。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("設定…") {
                        showTopUpSheet = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(!model.canStartTopUp || model.isApplyingLimit)
                }
            }
        }
        .padding(18)
        .amperaCard(cornerRadius: 20)
    }

    private func calibrationCard(_ snapshot: BatterySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("電池校正助手", systemImage: "battery.100.bolt")
                .font(.headline)
            Text("macOS 會定期做電池校正（battery gauging），期間會暫時忽略充電上限、直接充到 100%。校正時間由系統決定，App 無法指定；但你可以主動在方便時充滿，降低它在不方便時突然發生的機率。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text(model.daysSinceFullCharge.map { "距上次充滿：\($0) 天" } ?? "距上次充滿：尚無紀錄")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button("安排充滿…") {
                    showTopUpSheet = true
                }
                .buttonStyle(.bordered)
                .disabled(!model.canStartTopUp || model.isApplyingLimit)
            }

            HStack(spacing: 6) {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(.secondary)
                if model.calibrationPlan.isEnabled {
                    Text("每週校準充滿：\(model.calibrationPlan.summary)")
                        .font(.caption)
                    if let next = model.calibrationNextDate {
                        Text("· 下次 \(Self.calibrationFormatter.string(from: next))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("尚未安排每週充滿，可在設定中開啟。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                SettingsLink {
                    Text("設定")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if model.isSystemOverrideActive {
                let durationSuffix = CalibrationText.duration(since: model.calibrationStartedAt)
                    .map { "（已持續 \($0)）" } ?? ""
                let restore = snapshot.chargeLimit.map { "\($0)%" } ?? "原本上限"
                if snapshot.percentage >= 100 {
                    Text("校正進行中，電池已充滿\(durationSuffix)。校正期間 macOS 會暫停 \(restore) 上限，接電時會維持在 100%；完成後 Ampera 會自動重新套用上限並放電回 \(restore)。想立刻停止充電請拔掉電源。")
                        .font(.caption2)
                        .foregroundStyle(Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("目前校正進行中\(durationSuffix)：系統暫停 \(restore) 上限；若想立刻停止充電，請拔掉電源。完成後 Ampera 會自動重新套用上限。")
                        .font(.caption2)
                        .foregroundStyle(Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(18)
        .amperaCard(cornerRadius: 20)
    }

    private func countdownText(_ deadline: Date) -> String {
        let seconds = Int(max(0, deadline.timeIntervalSinceNow))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let remainingSeconds = seconds % 60
        if hours > 0 { return "還有 \(hours) 小時 \(minutes) 分" }
        if minutes > 0 { return "還有 \(minutes) 分 \(remainingSeconds) 秒" }
        return "即將恢復上限"
    }

    private static let deadlineFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter
    }()

    private static let calibrationFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd（EEE）HH:mm"
        formatter.locale = Locale(identifier: "zh_TW")
        return formatter
    }()

    // MARK: - Banner

    private func messageBanner(_ message: String) -> some View {
        let color: Color = model.controlMessageIsError ? .orange : .green
        return HStack(spacing: 10) {
            Image(systemName: model.controlMessageIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(color)
            Text(message)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button {
                model.dismissControlMessage()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(color.opacity(0.12))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(color.opacity(0.28), lineWidth: 1)
        }
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var unsupportedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("此系統不支援原生充電上限").font(.callout.weight(.medium))
                Text("Ampera 會維持唯讀儀表板模式，不會嘗試寫入系統設定。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.orange.opacity(0.10))
        }
    }

    // MARK: - History

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("最近變更", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                Spacer()
                Text("本機 SQLite")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if model.events.isEmpty {
                Text("尚無變更紀錄。套用上限後會出現在這裡。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 54)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.events.prefix(8).enumerated()), id: \.element.id) { index, event in
                        eventRow(event)
                        if index < min(model.events.count, 8) - 1 {
                            Divider().opacity(0.35)
                        }
                    }
                }
            }
        }
        .padding(18)
        .amperaCard(cornerRadius: 20)
    }

    private func eventRow(_ event: ChargeEvent) -> some View {
        HStack(spacing: 10) {
            Image(systemName: event.success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(event.success ? Color.green : Color.orange)
                .font(.system(size: 13))
            VStack(alignment: .leading, spacing: 2) {
                Text(eventTitle(event))
                    .font(.caption.weight(.medium))
                Text(event.message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Self.timeFormatter.string(from: event.timestamp))
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 7)
    }

    private func eventTitle(_ event: ChargeEvent) -> String {
        switch event.kind {
        case "set_limit": return "設定上限 \(event.toLimit.map { "\($0)%" } ?? "")"
        case "restore_100": return "回復 100%"
        case "temporarily_disable": return "暫時解除上限"
        case "reapply_limit": return "恢復上限 \(event.toLimit.map { "\($0)%" } ?? "")"
        case "schedule": return "排程切換 \(event.toLimit.map { "\($0)%" } ?? "")"
        case "top_up": return "出發前充滿"
        case "top_up_expired": return "充滿結束，恢復 \(event.toLimit.map { "\($0)%" } ?? "")"
        case "power_connected": return "接上電源"
        case "power_disconnected": return "拔除電源"
        case "system_override": return "macOS 電池校正（有效上限 \(event.toLimit.map { "\($0)%" } ?? "")）"
        case "system_override_ended": return "電池校正結束"
        case "calibration_reminder": return "每週充滿提醒"
        case "calibration_auto": return "每週自動充滿"
        case "charge_reminder": return "充電已達 80%"
        case "timed_charge_hold": return "定時充滿等待"
        case "timed_charge": return "定時充滿開始"
        case "timed_charge_complete": return "定時充滿完成"
        case "timed_charge_expired": return "定時充滿結束"
        default: return event.kindTitle
        }
    }

    // MARK: - Safety

    private func safetyCard(_ snapshot: BatterySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("安全與相容性", systemImage: "shield.lefthalf.filled")
                .font(.headline)

            VStack(alignment: .leading, spacing: 8) {
                bullet("上限由 macOS powerd 保管；Ampera 結束或當掉都不會解除系統上限。")
                bullet("每次變更都會寫入 → 回讀驗證 → 記錄到本機 SQLite。")
                bullet("macOS 只提供 80 / 85 / 90 / 95 / 100；低於 80 需 SMC，本專案不做。")
                bullet("若私有 API 在系統更新後失效，App 會自動降級為唯讀模式。")
            }

            Divider().opacity(0.5)

            Toggle(isOn: $model.notificationsEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("變更時傳送系統通知")
                    Text("首次開啟會詢問通知權限")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            Divider().opacity(0.5)

            HStack(spacing: 8) {
                Image(systemName: "circle.hexagongrid.fill")
                    .foregroundStyle(.secondary)
                Text(appearanceSummary(snapshot))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .amperaCard(cornerRadius: 20)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func appearanceSummary(_ snapshot: BatterySnapshot) -> String {
        let engine = glass.supportsLiquidGlass ? "Liquid Glass" : "材質（舊系統）"
        var parts = [engine, glass.glassTintDescription]
        parts.append(glass.reduceTransparency ? "已減少透明度" : "透明度開啟")
        if glass.increaseContrast { parts.append("高對比") }
        if glass.reduceMotion { parts.append("減少動態") }
        parts.append(snapshot.mclSupported ? "MCL 可用" : "MCL 不可用")
        return "外觀：" + parts.joined(separator: " · ")
    }
}

// MARK: - 出發前充滿設定

struct TopUpSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var deadline: Date

    let previousLimit: Int
    let onConfirm: (Date) -> Void

    init(previousLimit: Int, onConfirm: @escaping (Date) -> Void) {
        self.previousLimit = previousLimit
        self.onConfirm = onConfirm
        _deadline = State(initialValue: Self.defaultDeadline())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("安排充滿（至 100%）", systemImage: "battery.100.bolt")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
            }

            Text("Ampera 會先把上限解除，讓充電可達 100%；到目標時間或電池充滿後，自動恢復原本的 \(previousLimit)%。可用於出發前充滿，也可在方便的時間讓 macOS 完成電池校正。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            DatePicker("目標時間", selection: $deadline, in: Date()...,
                       displayedComponents: [.date, .hourAndMinute])

            HStack(spacing: 8) {
                Button("1 小時後") { deadline = Date().addingTimeInterval(3600) }
                Button("2 小時後") { deadline = Date().addingTimeInterval(7200) }
                Button("明早 8 點") { deadline = Self.tomorrowMorning() ?? deadline }
                Spacer()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Text("提醒：若 App 在目標時間前結束，系統會保留解除後的狀態；下次開啟 Ampera 時會自動恢復上限。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("開始") {
                    onConfirm(deadline)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 460)
    }

    private static func defaultDeadline() -> Date {
        Self.tomorrowMorning() ?? Date().addingTimeInterval(7200)
    }

    private static func tomorrowMorning() -> Date? {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: Date())
        components.hour = 8
        components.minute = 0
        guard let todayMorning = calendar.date(from: components) else { return nil }
        if Date() < todayMorning { return todayMorning }
        return calendar.date(byAdding: .day, value: 1, to: todayMorning)
    }
}
