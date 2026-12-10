import SwiftUI

struct ScheduleView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var glass: SystemGlassAppearance
    @State private var editingRule: ScheduleRule?

    private var limits: [Int] {
        model.availableLimits.isEmpty ? [80, 85, 90, 95, 100] : model.availableLimits
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                statusPanel
                rulesCard
                notesCard
            }
            .padding(24)
            .frame(maxWidth: AmperaDesign.contentWidth)
            .frame(maxWidth: .infinity)
        }
        .sheet(item: $editingRule) { rule in
            ScheduleRuleEditor(rule: rule, limits: limits) { saved in
                saveRule(saved)
            }
        }
    }

    // MARK: - Status

    private var statusPanel: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("自動切換充電上限")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(stateTitle)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                Text(stateDetail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle(isOn: Binding(get: { model.schedule.enabled },
                                     set: { model.setScheduleEnabled($0) })) {
                    Text("啟用排程")
                }
                .toggleStyle(.switch)
                .disabled(!(model.snapshot?.mclSupported ?? false))
            }

            Spacer(minLength: 12)

            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 46))
                .foregroundStyle(model.schedule.enabled ? Color.accentColor : Color.secondary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .amperaGlassPanel(cornerRadius: 30,
                          tint: model.schedule.enabled ? Color.accentColor.opacity(0.26) : nil)
    }

    private var stateTitle: String {
        guard model.schedule.enabled else { return "排程已停用" }
        if let rule = model.activeScheduleRule {
            return "\(rule.limit)% · \(rule.daySummary) \(rule.timeText)"
        }
        return "預設 \(model.schedule.fallbackLimit)%"
    }

    private var stateDetail: String {
        guard model.schedule.enabled else {
            return "啟用後，Ampera 會依規則自動切換充電上限；關閉時完全交由手動控制。"
        }
        if !(model.snapshot?.mclSupported ?? false) {
            return "此系統不支援原生充電上限，排程不會生效。"
        }
        let active = model.activeScheduleRule?.limit ?? model.schedule.fallbackLimit
        let current = model.snapshot?.chargeLimit.map { "\($0)%" } ?? "—"
        return "目前應套用 \(active)%，現在系統上限為 \(current)。手動調整後 10 分鐘內不會被排程覆寫。"
    }

    // MARK: - Rules

    private var rulesCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("排程規則", systemImage: "list.bullet")
                    .font(.headline)
                Spacer()
                Button {
                    editingRule = ScheduleRule(limit: limits.first ?? 80)
                } label: {
                    Label("新增規則", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.bottom, 10)

            Divider().opacity(0.5)

            if model.schedule.rules.isEmpty {
                Text("尚無規則。新增規則後，排程會依時間自動切換上限。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                ForEach(Array(model.schedule.rules.enumerated()), id: \.element.id) { index, rule in
                    ruleRow(rule)
                    if index < model.schedule.rules.count - 1 {
                        Divider().opacity(0.35)
                    }
                }
            }

            Divider().opacity(0.5).padding(.top, 4)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("其他時間上限")
                        .font(.callout)
                    Text("沒有規則符合時（例如下班後）使用的上限")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: Binding(get: { model.schedule.fallbackLimit },
                                              set: { newValue in
                                                  var updated = model.schedule
                                                  updated.fallbackLimit = newValue
                                                  model.updateSchedule(updated)
                                              })) {
                    ForEach(limits, id: \.self) { limit in
                        Text("\(limit)%").tag(limit)
                    }
                }
                .labelsHidden()
                .frame(width: 90)
            }
            .padding(.top, 10)
        }
        .padding(18)
        .amperaCard(cornerRadius: 22)
    }

    private func ruleRow(_ rule: ScheduleRule) -> some View {
        let isActive = model.schedule.enabled && model.activeScheduleRule?.id == rule.id
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(rule.daySummary)
                        .font(.callout.weight(.medium))
                    Text(rule.timeText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    StatusPill(text: "上限 \(rule.limit)%", color: .accentColor)
                    if isActive {
                        StatusPill(text: "套用中", color: .green)
                    }
                    if rule.isOvernight {
                        StatusPill(text: "跨午夜", color: .orange)
                    }
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { rule.enabled },
                                     set: { toggleRule(rule, enabled: $0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            Button {
                editingRule = rule
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .help("編輯")
            Button {
                deleteRule(rule)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
            .help("刪除")
        }
        .padding(.vertical, 9)
        .opacity(rule.enabled ? 1 : 0.55)
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("運作方式與限制", systemImage: "info.circle")
                .font(.headline)
            note("Ampera 每 30 秒檢查一次規則；符合規則時自動寫入上限並回讀驗證。")
            note("手動調整上限後 10 分鐘內，排程不會覆寫你的選擇。")
            note("跨午夜規則（例如 22:00–07:00）從開始日的隔天凌晨仍算同一段。")
            note("App 結束時不會切換上限，系統會保留最後一次設定；重新開啟後會重新評估。")
            note("建議：平日 08:00–19:00 上限 80%，其他時間 100%，兼顧保護與出門電量。")
        }
        .padding(18)
        .amperaCard(cornerRadius: 20)
    }

    private func note(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•").font(.caption).foregroundStyle(.secondary)
            Text(text).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Actions

    private func saveRule(_ rule: ScheduleRule) {
        var updated = model.schedule
        if let index = updated.rules.firstIndex(where: { $0.id == rule.id }) {
            updated.rules[index] = rule
        } else {
            updated.rules.append(rule)
        }
        updated.rules.sort { lhs, rhs in
            if lhs.startMinutes == rhs.startMinutes { return lhs.limit < rhs.limit }
            return lhs.startMinutes < rhs.startMinutes
        }
        model.updateSchedule(updated)
    }

    private func toggleRule(_ rule: ScheduleRule, enabled: Bool) {
        var updated = model.schedule
        if let index = updated.rules.firstIndex(where: { $0.id == rule.id }) {
            updated.rules[index].enabled = enabled
            model.updateSchedule(updated)
        }
    }

    private func deleteRule(_ rule: ScheduleRule) {
        var updated = model.schedule
        updated.rules.removeAll { $0.id == rule.id }
        model.updateSchedule(updated)
    }
}

// MARK: - Rule editor

struct ScheduleRuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @State private var rule: ScheduleRule

    let limits: [Int]
    let onSave: (ScheduleRule) -> Void

    init(rule: ScheduleRule, limits: [Int], onSave: @escaping (ScheduleRule) -> Void) {
        _rule = State(initialValue: rule)
        self.limits = limits
        self.onSave = onSave
    }

    private static let dayNames = ["日", "一", "二", "三", "四", "五", "六"]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("排程規則")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
            }

            VStack(alignment: .leading, spacing: 7) {
                Text("套用日")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(1...7, id: \.self) { day in
                        let selected = rule.days.contains(day)
                        Button {
                            toggleDay(day)
                        } label: {
                            Text(Self.dayNames[day - 1])
                                .font(.caption.weight(.semibold))
                                .frame(width: 32, height: 28)
                                .background {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? Color.accentColor : Color.primary.opacity(0.08))
                                }
                                .foregroundStyle(selected ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 18) {
                DatePicker("開始", selection: timeBinding(\.startMinutes),
                           displayedComponents: .hourAndMinute)
                DatePicker("結束", selection: timeBinding(\.endMinutes),
                           displayedComponents: .hourAndMinute)
            }

            Picker("上限", selection: $rule.limit) {
                ForEach(limits, id: \.self) { limit in
                    Text("\(limit)%").tag(limit)
                }
            }

            Toggle("啟用此規則", isOn: $rule.enabled)

            Text("跨午夜（例如 22:00–07:00）會從開始日當天生效，到隔天結束時間為止。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("儲存") {
                    onSave(rule)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 450)
    }

    private func toggleDay(_ day: Int) {
        if rule.days.contains(day) {
            rule.days.remove(day)
        } else {
            rule.days.insert(day)
        }
    }

    private func timeBinding(_ keyPath: WritableKeyPath<ScheduleRule, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minutes = rule[keyPath: keyPath]
                var components = DateComponents()
                components.hour = minutes / 60
                components.minute = minutes % 60
                return Calendar.current.date(from: components) ?? Date()
            },
            set: { date in
                let components = Calendar.current.dateComponents([.hour, .minute], from: date)
                rule[keyPath: keyPath] = (components.hour ?? 0) * 60 + (components.minute ?? 0)
            }
        )
    }
}
