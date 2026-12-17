import SwiftUI

/// 定時充滿：依歷史學習的「低於 80% → 80%」與「80% → 100%」兩段時間，
/// 對準外出目標時間解除保護上限，充到 100% 後立刻恢復原本上限。
struct TimedChargeCard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var glass: SystemGlassAppearance

    let snapshot: BatterySnapshot

    @State private var showTimedChargeSheet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let session = model.timedCharge {
                activeContent(session)
            } else {
                idleContent
            }
        }
        .padding(18)
        .amperaCard(cornerRadius: 20)
        .sheet(isPresented: $showTimedChargeSheet) {
            TimedChargeSheet { target, bufferMinutes in
                Task { await model.startTimedCharge(target: target, bufferMinutes: bufferMinutes) }
            }
            .environmentObject(model)
        }
        .animation(glass.reduceMotion ? nil : .easeInOut(duration: 0.22), value: model.timedCharge?.target)
    }

    // MARK: - Header

    private var header: some View {
        let session = model.timedCharge
        let phase = currentPhase(for: session)
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: "clock.badge.checkmark")
                .font(.title3)
                .foregroundStyle(session == nil ? Color.secondary : Color.accentColor)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("定時充滿")
                        .font(.headline)
                    if let phase {
                        StatusPill(text: phase.title, color: phase.color, systemImage: phase.icon)
                    }
                }
                Text("依歷史充電時間，對準目標時間充滿 100%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let session {
                Button(session.releasedAt != nil ? "取消並恢復" : "取消定時充滿") {
                    Task { await model.cancelTimedCharge() }
                }
                .buttonStyle(.bordered)
                .disabled(model.isApplyingLimit)
            } else {
                Button("設定目標時間…") {
                    showTimedChargeSheet = true
                }
                .buttonStyle(.bordered)
                .disabled(disabledReason != nil || model.isApplyingLimit)
            }
        }
    }

    private func currentPhase(for session: TimedChargeSession?) -> TimedChargePhase? {
        guard let session else { return nil }
        return TimedChargePhase(released: session.releasedAt != nil, pastTarget: Date() >= session.target)
    }

    // MARK: - Idle

    private var idleContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("指定外出時間，App 會在剛好的時間解除 \(protectionLimitLabel)，充到 100% 後立刻恢復，不會長時間維持 100%。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            learnedTimes

            Text("實際時間受溫度與負載影響。")
                .font(.caption2)
                .foregroundStyle(.tertiary)

            if let reason = disabledReason {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "info.circle")
                    Text(reason)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var protectionLimitLabel: String {
        if let limit = model.timedChargeProtectionLimit {
            return "\(limit)% 上限"
        }
        return "保護上限"
    }

    private var disabledReason: String? {
        if !snapshot.mclSupported {
            return "此系統不支援原生充電上限，無法使用定時充滿。"
        }
        if snapshot.percentage >= 100 {
            return "電池已滿 100%，不需要定時充滿。"
        }
        if model.topUp != nil {
            return "已有其他充滿進行中（出發前充滿），請先取消後再設定。"
        }
        if model.timedCharge != nil {
            return "已有定時充滿進行中。"
        }
        if model.isApplyingLimit {
            return "正在套用充電上限，請稍候。"
        }
        if !model.canStartTimedCharge {
            if model.timedChargeProtectionLimit == nil {
                return "目前沒有可用的保護上限（需 80–95%），請先設定充電上限。"
            }
            return "目前無法設定定時充滿。"
        }
        return nil
    }

    private var learnedTimes: some View {
        let estimate = model.chargeEstimate
        return HStack(alignment: .top, spacing: 10) {
            learnedTile(icon: "battery.50",
                        title: "低於 80% → 80%",
                        value: below80LearnedText(estimate),
                        isFallback: !estimate.hasBelow80Data)
            learnedTile(icon: "battery.100",
                        title: "80% → 100%",
                        value: fullLearnedText(estimate),
                        isFallback: !estimate.has80To100Data)
        }
    }

    private func learnedTile(icon: String,
                             title: String,
                             value: String,
                             isFallback: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isFallback ? Color.secondary : Color.accentColor)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.callout.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(isFallback ? Color.secondary : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        }
    }

    private func below80LearnedText(_ estimate: ChargeTimeEstimate) -> String {
        guard estimate.hasBelow80Data else {
            return "約 1.5 分/%（預設，尚無紀錄）"
        }
        let rate = String(format: "%.1f", estimate.below80MinutesPerPercent)
        return "約 \(rate) 分/%（\(estimate.below80SampleCount) 次）"
    }

    private func fullLearnedText(_ estimate: ChargeTimeEstimate) -> String {
        guard estimate.has80To100Data else {
            return "約 70 分（預設，尚無紀錄）"
        }
        let minutes = Int(estimate.minutes80To100.rounded())
        return "約 \(minutes) 分（\(estimate.from80To100SampleCount) 次）"
    }

    // MARK: - Active

    @ViewBuilder
    private func activeContent(_ session: TimedChargeSession) -> some View {
        let plan = model.timedChargePlan
        let now = Date()
        let released = session.releasedAt != nil
        let currentPercentage = plan?.currentPercentage ?? snapshot.percentage

        VStack(alignment: .leading, spacing: 12) {
            Text("目標 \(TimedChargeFormat.target(session.target)) · 目前 \(currentPercentage)% · 緩衝 \(session.bufferMinutes) 分")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)

            countdownRow(session: session, now: now)

            if let plan {
                planDetail(plan: plan, session: session, released: released, now: now)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在取得電池資料以計算充電計畫…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider().opacity(0.4)

            VStack(alignment: .leading, spacing: 3) {
                if let plan {
                    Text("低於 80% 約 \(TimedChargeFormat.minutes(plan.minutesBelow80)) 分 · 80% → 100% 約 \(TimedChargeFormat.minutes(plan.minutes80To100)) 分")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("實際時間受溫度與負載影響。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func countdownRow(session: TimedChargeSession, now: Date) -> some View {
        let remaining = session.target.timeIntervalSince(now)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "timer")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(remaining > 0 ? "距目標時間" : "已超過目標時間")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(remaining > 0
                 ? TimedChargeFormat.remaining(remaining)
                 : TimedChargeFormat.elapsed(-remaining))
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(remaining > 0 ? Color.primary : Color.orange)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func planDetail(plan: TimedChargePlan,
                            session: TimedChargeSession,
                            released: Bool,
                            now: Date) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if released {
                detailLine(icon: "lock.open", text: "已解除上限，充電至 100% 中")
                detailLine(icon: "battery.100.bolt",
                           text: "預計 \(TimedChargeFormat.time(plan.expectedFullAt)) 充滿")
                if !plan.externalConnected {
                    warningLine("尚未接上電源，請插電以充至 100%")
                }
                if now >= session.target {
                    let limitTime = session.target.addingTimeInterval(TimedChargeSession.graceInterval)
                    warningLine("已超過目標時間，繼續充電中（最多至 \(TimedChargeFormat.time(limitTime)))")
                }
                if !plan.isOnTime {
                    warningLine("可能晚於目標時間")
                }
            } else {
                detailLine(icon: "lock", text: "預計 \(TimedChargeFormat.time(plan.releaseLimitAt)) 解除上限")
                if !plan.externalConnected {
                    detailLine(icon: "powerplug",
                               text: "最晚 \(TimedChargeFormat.time(plan.latestStartAt)) 前插電")
                    if now > plan.latestStartAt {
                        warningLine("已超過最晚插電時間，請盡快接上電源")
                    }
                }
                detailLine(icon: "battery.100.bolt",
                           text: "預計 \(TimedChargeFormat.time(plan.expectedFullAt)) 充滿（目標 \(TimedChargeFormat.time(session.target))）")
                if !plan.isOnTime {
                    warningLine("預估充滿 \(TimedChargeFormat.time(plan.expectedFullAt))（晚於目標 \(TimedChargeFormat.lateness(plan)) 分）")
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        }
    }

    private func detailLine(icon: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 14)
            Text(text)
                .font(.caption)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func warningLine(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
                .frame(width: 14)
            Text(text)
                .font(.caption)
                .foregroundStyle(.orange)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - 定時充滿設定

struct TimedChargeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel

    @State private var target: Date
    @State private var bufferMinutes: Int

    let onConfirm: (Date, Int) -> Void

    private static let bufferOptions = [0, 5, 10, 15]

    init(onConfirm: @escaping (Date, Int) -> Void) {
        self.onConfirm = onConfirm
        _target = State(initialValue: TimedChargePlanner.nextTarget(hour: 13, minute: 0))
        _bufferMinutes = State(initialValue: TimedChargeSession.defaultBufferMinutes)
    }

    var body: some View {
        let now = Date()
        let plan = model.timedChargePreview(target: target, bufferMinutes: bufferMinutes)

        VStack(alignment: .leading, spacing: 14) {
            header

            Text("指定外出時間後，Ampera 會維持\(protectionLimitLabel)等待，在剛好的時間解除上限，充到 100% 後立刻恢復，不會長時間維持 100%。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                DatePicker("目標時間", selection: $target, in: now...,
                           displayedComponents: [.date, .hourAndMinute])
                Text("預設為下一個 13:00（今天已過則為明天）；可自行調整日期與時間。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            bufferSection

            if let plan {
                previewSection(plan, now: now)
                warningSection(plan: plan, now: now)
            } else {
                previewUnavailable
            }

            footer(plan: plan, now: now)
        }
        .padding(24)
        .frame(width: 480)
    }

    // MARK: - Header / intro

    private var header: some View {
        HStack {
            Label("設定定時充滿", systemImage: "clock.badge.checkmark")
                .font(.title3.weight(.semibold))
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("關閉")
        }
    }

    private var protectionLimitLabel: String {
        if let limit = model.timedChargeProtectionLimit {
            return " \(limit)% 保護上限"
        }
        return "保護上限"
    }

    // MARK: - Content

    private var bufferSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("緩衝（提前充滿）")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("緩衝（提前充滿）", selection: $bufferMinutes) {
                ForEach(Self.bufferOptions, id: \.self) { minutes in
                    Text("\(minutes) 分鐘").tag(minutes)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("緩衝（提前充滿）")
            Text("把完成時間提前，避免剛好卡在目標時間；例如目標 13:00、緩衝 5 分，會在 12:55 前充滿。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func previewSection(_ plan: TimedChargePlan, now: Date) -> some View {
        let latestPassed = now > plan.latestStartAt || !plan.isBufferFeasible
        let releaseImmediate = plan.releaseLimitAt <= now.addingTimeInterval(1)
        let late = !plan.isOnTime
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Label("即時預覽", systemImage: "eye")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("緩衝 \(plan.bufferMinutes) 分 · 對準 \(TimedChargeFormat.time(plan.planningDeadline))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
            VStack(spacing: 7) {
                InfoRow(label: "目標時間", value: TimedChargeFormat.target(target))
                InfoRow(label: "目前電量", value: "\(plan.currentPercentage)%")
                InfoRow(label: "低於 80% 估計", value: below80Value(plan))
                InfoRow(label: "80% → 100% 估計", value: fullValue(plan))
                Divider().opacity(0.3)
                InfoRow(label: "最晚開始充電時間",
                        value: latestPassed
                            ? "\(TimedChargeFormat.time(plan.latestStartAt))（已超過）"
                            : TimedChargeFormat.time(plan.latestStartAt),
                        valueColor: latestPassed ? .orange : .primary)
                InfoRow(label: "App 解除上限時間",
                        value: releaseImmediate
                            ? "\(TimedChargeFormat.time(plan.releaseLimitAt))（立即）"
                            : TimedChargeFormat.time(plan.releaseLimitAt))
                InfoRow(label: "預估充滿時間（含緩衝）",
                        value: TimedChargeFormat.time(plan.expectedFullAt),
                        valueColor: late ? .orange : .primary)
            }
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        }
    }

    private var previewUnavailable: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("正在讀取電池資料以計算充電計畫…")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        }
    }

    private func below80Value(_ plan: TimedChargePlan) -> String {
        if plan.currentPercentage >= 80 { return "0 分（已達 80%）" }
        return "約 \(TimedChargeFormat.minutes(plan.minutesBelow80)) 分"
    }

    private func fullValue(_ plan: TimedChargePlan) -> String {
        if plan.currentPercentage >= 100 { return "0 分（已充滿）" }
        return "約 \(TimedChargeFormat.minutes(plan.minutes80To100)) 分"
    }

    // MARK: - Warning

    @ViewBuilder
    private func warningSection(plan: TimedChargePlan, now: Date) -> some View {
        let overdue = now > plan.latestStartAt || !plan.isBufferFeasible
        if overdue || !plan.isOnTime {
            warningBanner(overdue: overdue, plan: plan, now: now)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("時間充足：最晚 \(TimedChargeFormat.time(plan.latestStartAt)) 前開始充電即可，預計 \(TimedChargeFormat.time(plan.expectedFullAt)) 充滿。")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func warningBanner(overdue: Bool, plan: TimedChargePlan, now: Date) -> some View {
        let text: String
        if overdue {
            let overdueMinutes = max(1, Int((max(0, now.timeIntervalSince(plan.latestStartAt)) / 60).rounded(.up)))
            if plan.isOnTime {
                text = "時間緊迫：已超過最晚開始充電時間 \(TimedChargeFormat.time(plan.latestStartAt))（超過 \(overdueMinutes) 分），仍可在目標前充滿，但沒有緩衝。"
            } else {
                text = "時間不足：已超過最晚開始充電時間 \(TimedChargeFormat.time(plan.latestStartAt))（超過 \(overdueMinutes) 分）；預估充滿 \(TimedChargeFormat.time(plan.expectedFullAt))，晚於目標 \(TimedChargeFormat.lateness(plan)) 分。"
            }
        } else {
            text = "可能晚於目標：預估充滿 \(TimedChargeFormat.time(plan.expectedFullAt))，晚於目標 \(TimedChargeFormat.lateness(plan)) 分。"
        }
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.28), lineWidth: 1)
        }
    }

    // MARK: - Footer

    private func footer(plan: TimedChargePlan?, now: Date) -> some View {
        let blockingReason = confirmDisabledReason(plan: plan, now: now)
        return VStack(alignment: .leading, spacing: 8) {
            if let blockingReason {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                    Text(blockingReason)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("排程定時充滿") {
                    onConfirm(target, bufferMinutes)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(blockingReason != nil)
            }
        }
    }

    private func confirmDisabledReason(plan: TimedChargePlan?, now: Date) -> String? {
        if target <= now {
            return "目標時間已過，請重新選擇時間。"
        }
        if model.isApplyingLimit {
            return "正在套用充電上限，請稍候再試。"
        }
        if let snapshot = model.snapshot, snapshot.percentage >= 100 {
            return "電池已滿 100%，不需要定時充滿。"
        }
        if !model.canStartTimedCharge {
            return unavailableReason
        }
        if plan == nil {
            return "正在讀取電池資料，暫時無法預覽充電計畫。"
        }
        return nil
    }

    private var unavailableReason: String {
        guard let snapshot = model.snapshot else {
            return "正在讀取電池資料，請稍候再試。"
        }
        if !snapshot.mclSupported {
            return "此系統不支援原生充電上限，無法使用定時充滿。"
        }
        if snapshot.percentage >= 100 {
            return "電池已滿 100%，不需要定時充滿。"
        }
        if model.topUp != nil {
            return "已有其他充滿進行中（出發前充滿），請先取消後再設定。"
        }
        if model.timedCharge != nil {
            return "已有定時充滿排程中。"
        }
        if model.timedChargeProtectionLimit == nil {
            return "目前沒有可用的保護上限，請先設定 80–95% 的充電上限。"
        }
        return "目前無法排程定時充滿。"
    }
}

// MARK: - Helpers

private enum TimedChargePhase {
    case waiting
    case charging
    case overdue

    init(released: Bool, pastTarget: Bool) {
        if released {
            self = pastTarget ? .overdue : .charging
        } else {
            self = pastTarget ? .overdue : .waiting
        }
    }

    var title: String {
        switch self {
        case .waiting: return "等待中"
        case .charging: return "已解除上限充電中"
        case .overdue: return "已超過目標時間"
        }
    }

    var color: Color {
        switch self {
        case .waiting: return .blue
        case .charging: return .orange
        case .overdue: return .orange
        }
    }

    var icon: String {
        switch self {
        case .waiting: return "hourglass"
        case .charging: return "bolt.batteryblock.fill"
        case .overdue: return "exclamationmark.circle.fill"
        }
    }
}

private enum TimedChargeFormat {
    static let targetFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd（EEE）HH:mm"
        formatter.locale = Locale(identifier: "zh_TW")
        return formatter
    }()

    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.locale = Locale(identifier: "zh_TW")
        return formatter
    }()

    static func target(_ date: Date) -> String {
        targetFormatter.string(from: date)
    }

    static func time(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    static func minutes(_ value: Double) -> String {
        "\(Int(value.rounded()))"
    }

    static func lateness(_ plan: TimedChargePlan) -> Int {
        max(1, Int(plan.latenessMinutes.rounded(.up)))
    }

    static func remaining(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60
        let secs = seconds % 60
        if days > 0 { return "還有 \(days) 天 \(hours) 小時" }
        if hours > 0 { return "還有 \(hours) 小時 \(minutes) 分" }
        if minutes > 0 { return "還有 \(minutes) 分 \(secs) 秒" }
        return "還有 \(secs) 秒"
    }

    static func elapsed(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        let hours = seconds / 3_600
        let minutes = (seconds % 3_600) / 60
        if hours > 0 { return "\(hours) 小時 \(minutes) 分" }
        if minutes > 0 { return "\(minutes) 分" }
        return "不到 1 分鐘"
    }
}
