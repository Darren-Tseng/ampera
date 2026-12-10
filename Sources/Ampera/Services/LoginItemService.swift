import Foundation
import ServiceManagement

/// 登入時自動啟動（macOS 13+ SMAppService）。
/// 注意：App 需要放在 /Applications 且正確簽章，系統才允許註冊；
/// ad-hoc 簽章 / 從 build 目錄執行時可能被系統拒絕，這裡會回報原因而非崩潰。
@MainActor
final class LoginItemService {
    enum State: Equatable {
        case enabled
        case disabled
        case requiresApproval
        case notFound
        case unknown

        var description: String {
            switch self {
            case .enabled: return "已啟用"
            case .disabled: return "未啟用"
            case .requiresApproval: return "需要在系統設定中允許"
            case .notFound: return "系統找不到此 App"
            case .unknown: return "未知"
            }
        }

        var isEnabled: Bool { self == .enabled }
    }

    var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .notRegistered: return .disabled
        case .requiresApproval: return .requiresApproval
        case .notFound: return .notFound
        @unknown default: return .unknown
        }
    }

    var isEnabled: Bool { state.isEnabled }

    /// 回傳 nil 代表成功，否則為使用者可讀的錯誤。
    func setEnabled(_ enabled: Bool) -> String? {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return Self.friendlyMessage(for: error)
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private static func friendlyMessage(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == "SMAppServiceErrorDomain" {
            switch nsError.code {
            case 1:
                return "系統不允許登入項目。請把 Ampera 放進 /Applications 後再試。"
            case 2:
                return "需要在「系統設定 → 一般 → 登入項目」中允許 Ampera。"
            default:
                break
            }
        }
        return error.localizedDescription
    }
}
