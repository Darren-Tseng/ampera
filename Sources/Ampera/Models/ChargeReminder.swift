import Foundation

/// 「充電到 80%」提醒的狀態機。
///
/// 只在「先看到電量低於門檻 → 接上電源後充到門檻以上」時觸發一次：
/// - 啟動時電量已在 80% 以上不補發，避免一開啟 App 就跳出過時提醒。
/// - 同一輪充電不重複觸發；掉回 80% 以下才重新武裝，讓下一次充電可再次提醒。
/// - 以 `externalConnected` 判斷是否接電，而不是只看 `isCharging`：
///   若充電上限剛好設在 80%，系統可能在到達 80% 的瞬間停止充電（`isCharging` 轉為 false），
///   此時仍應視為「充到 80%」。
struct ChargeReminderDetector {
    static let threshold = 80

    private var hasObservedBelowThreshold = false
    private var hasRemindedCurrentCycle = false

    /// 回傳 true 代表本輪第一次到達提醒門檻，呼叫端可據此發出提醒。
    mutating func evaluate(percentage: Int, externalConnected: Bool) -> Bool {
        if percentage < Self.threshold {
            hasObservedBelowThreshold = true
            hasRemindedCurrentCycle = false
            return false
        }
        guard externalConnected, hasObservedBelowThreshold, !hasRemindedCurrentCycle else {
            return false
        }
        hasRemindedCurrentCycle = true
        return true
    }
}
