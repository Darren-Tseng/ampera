import Foundation
import CAmperaBridge

enum ChargeChangeKind: String, Sendable {
    case setLimit = "set_limit"
    case restoreDefault = "restore_100"
    case temporarilyDisable = "temporarily_disable"
    case reapplyLimit = "reapply_limit"
    case schedule = "schedule"
    case topUp = "top_up"
    case topUpExpired = "top_up_expired"
    case timedChargeHold = "timed_charge_hold"
    case timedCharge = "timed_charge"
    case timedChargeComplete = "timed_charge_complete"
    case timedChargeExpired = "timed_charge_expired"
}

struct ChargeControlOutcome: Sendable {
    let kind: ChargeChangeKind
    let success: Bool
    let fromLimit: Int?
    let targetLimit: Int?
    let verifiedLimit: Int?
    let message: String
    let detail: String?
    let timestamp: Date
}

/// 負責所有對原生 MCL 的寫入：寫入 → 回讀驗證 → 回報結果。
/// UI 只透過 AppModel 呼叫，不直接碰私有 API。
@MainActor
final class ChargingController {
    private let bridgeQueue = DispatchQueue(label: "com.cengyoulun.ampera.mcl-write", qos: .userInitiated)

    private struct WriteResult: Sendable {
        let ok: Bool
        let error: String?
    }

    func readStatus() async -> MCLStatus? {
        await run { MCLReader.read() }
    }

    func applyLimit(_ target: Int, kind: ChargeChangeKind = .setLimit) async -> ChargeControlOutcome {
        guard let status = await readStatus() else {
            return Self.failure(kind: kind, from: nil, target: target, message: "讀取不到原生充電上限狀態。")
        }
        let from = status.limit
        guard status.supported else {
            return Self.failure(kind: kind, from: from, target: target, message: "此系統不支援原生充電上限。")
        }
        guard target == 100 || status.availableLimits.contains(target) else {
            return Self.failure(kind: kind, from: from, target: target, message: "系統不支援 \(target)% 的充電上限。")
        }
        let outcome = await run {
            Self.setLimitSynchronously(target, from: from, kind: kind)
        }
        return outcome
    }

    func temporarilyDisable() async -> ChargeControlOutcome {
        guard let status = await readStatus() else {
            return Self.failure(kind: .temporarilyDisable, from: nil, target: nil,
                                message: "讀取不到原生充電上限狀態。")
        }
        guard status.supported, status.supportsTemporaryDisable else {
            return Self.failure(kind: .temporarilyDisable, from: status.limit, target: nil,
                                message: "此 macOS 版本不支援暫時解除充電上限。")
        }
        guard let limit = status.limit, limit < 100 else {
            return Self.failure(kind: .temporarilyDisable, from: status.limit, target: nil,
                                message: "目前沒有限制中的充電上限，不需要暫時解除。")
        }
        let outcome = await run {
            Self.temporarilyDisableSynchronously(from: limit)
        }
        return outcome
    }

    // MARK: - Synchronous core（CLI 驗證與 UI 共用同一條路徑）

    nonisolated static func setLimitSynchronously(_ target: Int, from: Int?,
                                                  kind: ChargeChangeKind = .setLimit) -> ChargeControlOutcome {
        let write = writeSetLimit(target)
        guard write.ok else {
            return failure(kind: kind, from: from, target: target,
                           message: "設定失敗，系統未接受此上限。", detail: write.error)
        }
        guard verifySynchronously({ $0.limit == target }) != nil else {
            return failure(kind: kind, from: from, target: target,
                           message: "寫入後回讀不到 \(target)%，請確認系統設定。")
        }
        let message: String
        switch kind {
        case .restoreDefault:
            message = "已回復 100%（解除上限），回讀驗證成功。"
        case .reapplyLimit:
            message = "已恢復充電上限 \(target)%，回讀驗證成功。"
        case .schedule:
            message = "排程已將充電上限切換為 \(target)%，回讀驗證成功。"
        case .topUp:
            message = "已為出發前充滿解除上限，充電可至 100%。"
        case .topUpExpired:
            message = "出發前充滿結束，已恢復充電上限 \(target)%。"
        case .timedChargeHold:
            message = "定時充滿等待中，已維持充電上限 \(target)%。"
        case .timedCharge:
            message = "定時充滿開始，已解除上限至 100%。"
        case .timedChargeComplete:
            message = "定時充滿完成，已恢復充電上限 \(target)%。"
        case .timedChargeExpired:
            message = "定時充滿結束，已恢復充電上限 \(target)%。"
        default:
            message = "已將充電上限設為 \(target)%，回讀驗證成功。"
        }
        return ChargeControlOutcome(kind: kind, success: true, fromLimit: from, targetLimit: target,
                                    verifiedLimit: target, message: message, detail: nil, timestamp: Date())
    }

    nonisolated static func temporarilyDisableSynchronously(from: Int?) -> ChargeControlOutcome {
        let write = writeTemporarilyDisable()
        guard write.ok else {
            return failure(kind: .temporarilyDisable, from: from, target: nil,
                           message: "暫時解除失敗，系統未接受。", detail: write.error)
        }
        guard verifySynchronously({ $0.limit == 100 || $0.temporarilyDisabled }) != nil else {
            return failure(kind: .temporarilyDisable, from: from, target: nil,
                           message: "暫時解除後回讀不到預期狀態。")
        }
        return ChargeControlOutcome(kind: .temporarilyDisable, success: true, fromLimit: from, targetLimit: 100,
                                    verifiedLimit: 100,
                                    message: "已暫時解除充電上限，充電可至 100%；需要時可再恢復上限。",
                                    detail: nil, timestamp: Date())
    }

    // MARK: - Private

    private func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            bridgeQueue.async {
                continuation.resume(returning: work())
            }
        }
    }

    private nonisolated static func verifySynchronously(_ predicate: (MCLStatus) -> Bool,
                                                        attempts: Int = 10) -> MCLStatus? {
        for _ in 0..<attempts {
            if let state = MCLReader.read(), predicate(state) { return state }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return nil
    }

    private nonisolated static func writeSetLimit(_ target: Int) -> WriteResult {
        var message = [CChar](repeating: 0, count: 256)
        let ok = message.withUnsafeMutableBufferPointer { buffer in
            ampera_mcl_set_limit(Int32(target), buffer.baseAddress, buffer.count)
        }
        return WriteResult(ok: ok, error: ok ? nil : String(cString: message))
    }

    private nonisolated static func writeTemporarilyDisable() -> WriteResult {
        var message = [CChar](repeating: 0, count: 256)
        let ok = message.withUnsafeMutableBufferPointer { buffer in
            ampera_mcl_temporarily_disable(buffer.baseAddress, buffer.count)
        }
        return WriteResult(ok: ok, error: ok ? nil : String(cString: message))
    }

    private nonisolated static func failure(kind: ChargeChangeKind, from: Int?, target: Int?,
                                            message: String, detail: String? = nil) -> ChargeControlOutcome {
        let detailText: String
        if let detail, !detail.isEmpty {
            detailText = "（\(detail)）"
        } else {
            detailText = ""
        }
        return ChargeControlOutcome(kind: kind, success: false, fromLimit: from, targetLimit: target,
                                    verifiedLimit: nil, message: message + detailText,
                                    detail: detail, timestamp: Date())
    }
}
