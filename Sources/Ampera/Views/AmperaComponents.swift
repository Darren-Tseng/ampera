import SwiftUI

struct AmperaSectionHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .font(.headline)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}

struct ChargeRing: View {
    let percentage: Int
    let isCharging: Bool
    var size: CGFloat = 176
    var lineWidth: CGFloat = 15

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.10), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.002, min(1.0, Double(percentage) / 100.0)))
                .stroke(ringStyle, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: ringColor.opacity(0.45), radius: 10, y: 2)
            VStack(spacing: 2) {
                Text("\(percentage)")
                    .font(.system(size: size * 0.30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("電池電量 \(percentage)%")
    }

    private var ringColor: Color {
        if percentage <= 20 { return .red }
        if isCharging { return .green }
        return .accentColor
    }

    private var ringStyle: AngularGradient {
        AngularGradient(colors: [ringColor.opacity(0.55), ringColor], center: .center)
    }
}

struct MetricCard: View {
    let systemImage: String
    let title: String
    let value: String
    let unit: String
    var detail: String = ""
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                if !unit.isEmpty {
                    Text(unit)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !detail.isEmpty {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .amperaCard()
    }
}

struct StatusPill: View {
    let text: String
    var color: Color = .accentColor
    var systemImage: String?

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.14)))
        .overlay(Capsule().strokeBorder(color.opacity(0.22), lineWidth: 0.5))
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = .primary

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(valueColor)
        }
    }
}

/// macOS 電池校正（battery gauging）的文案工具：持續時間、狀態描述。
enum CalibrationText {
    static func duration(since start: Date?, now: Date = Date()) -> String? {
        guard let start else { return nil }
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        if seconds < 60 { return "不到 1 分鐘" }
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60
        if days > 0 { return "\(days) 天 \(hours) 小時" }
        if hours > 0 { return "\(hours) 小時 \(minutes) 分" }
        return "\(minutes) 分"
    }
}

/// macOS 電池校正（battery gauging）會暫時忽略充電上限，需要明確提示使用者。
/// 依電量分成「校正中」與「已充滿、等待系統收尾」兩種文案，並顯示已持續時間。
struct ChargeOverrideBanner: View {
    let configuredLimit: Int
    /// PowerUI 回報的有效上限（只有高於設定上限時才有意義；mitigation 情況下可能仍等於設定上限）。
    let effectiveLimit: Int?
    let percentage: Int
    let externalConnected: Bool
    let startedAt: Date?

    private var atFullCharge: Bool { percentage >= 100 }

    private var effectiveText: String {
        guard let effectiveLimit, effectiveLimit > configuredLimit else { return "" }
        return "系統目前的有效上限是 \(effectiveLimit)%・"
    }

    private var title: String {
        if atFullCharge {
            return "電池已充滿 100%，等待 macOS 完成校正"
        }
        return "macOS 電池校正中，暫時忽略 \(configuredLimit)% 上限"
    }

    private var detail: String {
        if atFullCharge {
            if externalConnected {
                return effectiveText + "校正期間 macOS 會暫停 \(configuredLimit)% 上限，因此即使接電也會維持在 100%，不會自動放電回 \(configuredLimit)%；校正結束後 Ampera 會自動重新套用上限，接電時就會放電回 \(configuredLimit)%。若想立刻停止充電，請拔掉電源。"
            }
            return effectiveText + "目前未接電源；校正結束後 Ampera 會自動重新套用 \(configuredLimit)% 上限，接回電源時會放電回 \(configuredLimit)%。"
        }
        return effectiveText + "這是 macOS powerd 的定期電池校準（battery gauging）；校正期間系統會暫停 \(configuredLimit)% 上限，完成後 Ampera 會自動重新套用 \(configuredLimit)% 上限。若想立刻停止充電，請拔掉電源。"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: atFullCharge ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(Color.orange)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.callout.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let duration = CalibrationText.duration(since: startedAt) {
                    Text("校正已持續 \(duration)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.30), lineWidth: 1)
        }
    }
}

enum BatteryGlyph {
    static func symbol(for percentage: Int, charging: Bool) -> String {
        if charging { return "battery.100.bolt" }
        switch percentage {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }
}
