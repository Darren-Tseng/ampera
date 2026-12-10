import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var glass: SystemGlassAppearance

    @State private var selectedLimit = 80
    @State private var applyLimitNow = true
    @State private var enableLaunchAtLogin = false
    @State private var isFinishing = false
    @State private var didPrepare = false

    private var limits: [Int] {
        model.availableLimits.isEmpty ? [80, 85, 90, 95, 100] : model.availableLimits
    }

    private var mclSupported: Bool {
        model.snapshot?.mclSupported == true
    }

    var body: some View {
        ZStack {
            AmperaBackdrop()

            VStack(alignment: .leading, spacing: 20) {
                header
                featureList
                limitSection
                optionSection
                Spacer(minLength: 0)
                footer
            }
            .padding(28)
        }
        .frame(width: 600, height: 620)
        .interactiveDismissDisabled()
        .onAppear {
            guard !didPrepare else { return }
            didPrepare = true
            if let current = model.snapshot?.chargeLimit, current < 100, limits.contains(current) {
                selectedLimit = current
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [Color.accentColor, Color.teal],
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                Image(systemName: "bolt.batteryblock.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 72, height: 72)
            .shadow(color: Color.accentColor.opacity(0.35), radius: 14, y: 6)

            VStack(alignment: .leading, spacing: 4) {
                Text("歡迎使用 Ampera")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                Text("macOS 充電保護與電池診斷儀表板")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .amperaGlassPanel(cornerRadius: 26, tint: Color.accentColor.opacity(0.22))
    }

    private var featureList: some View {
        VStack(alignment: .leading, spacing: 10) {
            feature(icon: "bolt.batteryblock.fill", color: .accentColor,
                    title: "原生充電上限 80–100%",
                    detail: "直接使用 macOS 內建充電上限，免 root、免 helper；每次變更都會回讀驗證。")
            feature(icon: "calendar.badge.clock", color: .blue,
                    title: "排程與出發前充滿",
                    detail: "平日保護 80%，出門前自動充滿；所有動作都記錄在本機。")
            feature(icon: "circle.hexagongrid.fill", color: .teal,
                    title: "Liquid Glass 介面",
                    detail: "使用 macOS 原生玻璃材質，並跟隨系統的透明度、對比與動態設定。")
            feature(icon: "lock.shield", color: .green,
                    title: "資料只留在本機",
                    detail: "不連網、不上傳；歷史資料存在你自己的 Application Support。")
        }
    }

    private func feature(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Options

    @ViewBuilder
    private var limitSection: some View {
        if mclSupported {
            VStack(alignment: .leading, spacing: 8) {
                Text("初始充電上限")
                    .font(.headline)
                Text("建議日常使用 80%；之後可隨時在「充電保護」調整。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("", selection: $selectedLimit) {
                    ForEach(limits, id: \.self) { limit in
                        Text(limit == 80 ? "\(limit)%（建議）" : "\(limit)%").tag(limit)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Toggle("開始使用時立即套用上限", isOn: $applyLimitNow)
                    .toggleStyle(.checkbox)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .amperaCard(cornerRadius: 18)
        } else {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("此系統不支援原生充電上限，Ampera 會以唯讀儀表板模式運作。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .amperaCard(cornerRadius: 18)
        }
    }

    private var optionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $enableLaunchAtLogin) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("登入時自動啟動 Ampera")
                    Text("讓排程與充電保護在開機後持續運作（之後可在設定調整）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            Text("Ampera 使用 macOS 私有 API 控制充電上限；若系統更新後失效，會自動降級為唯讀儀表板。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .amperaCard(cornerRadius: 18)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button("稍後再說") {
                model.finishOnboarding()
            }
            .disabled(isFinishing)

            Spacer()

            if isFinishing {
                ProgressView().controlSize(.small)
            }

            Button {
                finish()
            } label: {
                Label("開始使用", systemImage: "checkmark")
            }
            .amperaGlassButtonStyle(prominent: true)
            .disabled(isFinishing)
        }
    }

    private func finish() {
        isFinishing = true
        Task {
            let limit = (applyLimitNow && mclSupported) ? selectedLimit : nil
            await model.applyOnboardingChoices(limit: limit,
                                               enableLaunchAtLogin: enableLaunchAtLogin)
            isFinishing = false
        }
    }
}
