# 可行性實測報告（v0.2，2026-12-10）

目標機：MacBook Air Mac15,12（Apple M3, 16GB）· macOS 27.2.1（Build 26B131）· SIP enabled · 無簽章身分 · 無 sudo 非互動權限

## 1. 結論（重點轉向）

| 能力 | 結果 | 證據 |
| --- | --- | --- |
| 原生充電上限（MCL）讀取 | ✅ 免 root、免 entitlement 可呼叫 | PowerUISmartChargeClient 實測回傳上限清單與目前值 |
| 原生 MCL 寫入 | ⏳ 待 M0 驗證（讀取已通，寫入方法存在） | 方法簽章已由 runtime 列出 |
| SMC 讀取（溫度 / 電芯 / 電流） | ✅ 免 root | 自製 C 探針讀到 TB0T 約 30°C |
| SMC 寫入 | ❌ 非 root 被拒 | 0xe00002c1 not privileged |
| bclm / SMC 控制可行性 | ❌ 本機不可行 | macOS 15+ 需關 SIP（本機 SIP enabled）；M3 舊鍵不存在 |
| 儀表板資料 | ✅ 全部免 root | IOKit + SMC 讀取 + PowerTelemetryData |

**架構結論**：v0.1 的「root helper + SMC 控制」路線取消，改為「單一 App + 原生 MCL 私有 API」。
充電控制不再需要 root、不需要 daemon、不需要關 SIP；風險只剩「私有 API 可能隨 OS 更新失效」。

## 2. 硬體與系統

    macOS 27.2.1 (Build 26B131)
    MacBook Air / Mac15,12 / Apple M3 / 16 GB
    Xcode 27.2 (27B52) / Swift 6.4.2
    csrutil status: enabled
    security find-identity -v -p codesigning: 0 valid identities

## 3. 電池現況（實測）

| 欄位 | 值 |
| --- | --- |
| 電量 | 80%（放電中） |
| 電壓 / 電流 | 12.1V / -0.84A |
| 電池溫度（SMC TB0T） | 約 30.0°C |
| 設計容量 | 4563 mAh |
| 滿充容量 FCC | 約 4132 mAh |
| 循環次數 | 148 |
| 系統健康度 | 91%（Condition: Normal） |

## 4. 原生 MCL 私有 API 實測（關鍵）

以 ObjC 載入 /System/Library/PrivateFrameworks/PowerUI.framework，取得類別 PowerUISmartChargeClient（NSObject）並建立實例（initWithClientName:）。**程序非 root、未簽章、未加任何 entitlement，呼叫成功。**

實測輸出（節錄）：

    dlopen: OK
    client: created
    isMCLSupported: 1
    isOBCSupported: 1
    isDEoCSupported: 0
    availableChargeLimits: ( 80, 85, 90, 95, 100 ) | err=nil
    getMCLLimit: 100 | err=nil
    isMCLCurrentlyEnabled: 1 | err=nil
    isSmartChargingCurrentlyEnabled: 0 | err=nil
    currentChargeLimit: 100 | err=nil
    isDEoCCurrentlyEnabled: 1 | err=nil

status 回傳 NSDictionary，內含 OBC 狀態與 Timeline，例如：

    CurrentState = 0
    Enabled = 0
    DesktopDevice = 0
    Timeline = ( { batteryLevel = 80; event = EligibleForIdle; } )
    TotalHoursSaved = "76.08578438089954"

（注意：偏好設定 com.apple.batteryui.charging.mac 的 prior.limit = 80 與 API 實際值 100 不一致 → **不可用偏好設定判斷目前上限**，必須呼叫 API。）

### 4.1 已由 runtime 列出的可用方法

讀取：

    isMCLSupported / isMCLSupportedWithHandler:
    availableChargeLimitsWithError: / availableChargeLimitsWithHandler:
    getMCLLimitWithError: / getMCLLimitWithHandler:
    currentChargeLimit:
    isMCLCurrentlyEnabled: / isMCLCurrentlyEnabledWithHandler:
    isSmartChargingCurrentlyEnabled: / isOBCSupported / isDEoCSupported
    status / powerLogStatus
    smartChargingUIState:chargeLimit:chargingOverrideAllowed:withError:

寫入（待 M0 驗證實際效果）：

    setMCLLimit:error: / setMCLLimit:withHandler:
    enableMCL: / disableMCL: / temporarilyDisableMCL:
    temporarilyEnableCharging:
    fullChargeDeadline: / fullChargeDeadlineWithHandler:
    engageFrom:until:repeatUntil:overrideAllSignals:
    setState:error: / setDEoCState:error:

### 4.2 印象修正

- v0.1 認為「原生 API 受 entitlement 保護、第三方不可用」→ **錯誤**：實測可直接呼叫（可能因為 MCL XPC 端只檢查 client 名稱 / 連線，而非 entitlement）。
- 仍保留的保守假設：不同 macOS 版本可能改變檢查方式 → 程式必須做能力偵測與降級。

## 5. SMC 探測（本機，免 root）

可讀關鍵鍵：TB0T / TB1T / TB2T（電池溫度）、TCHP / TCMb、B0AC / B0AV / B0FC / B0RM（電流 / 電壓 / 容量）、AC 系列（轉接器）、多數 CH 系列。
讀取被阻擋（0xe00002c1）：CH0J、CHLS。
本機不存在：BCLM、CHWA、CH0B、CH0I。
寫入測試（非 root）：CHWA → 0xe00002c1 not privileged。

**用途**：v1 只用 SMC 讀取（溫度、電芯電壓），不寫入。

## 6. 其他資料來源

- pmset -g batt / -g custom、system_profiler SPPowerDataType（免 root）。
- AppleSmartBattery：CurrentCapacity、MaxCapacity、Voltage、Amperage、CycleCount、TimeRemaining、DesignCapacity、AppleRawMaxCapacity、PowerTelemetryData、AdapterDetails。
- PowerLog SQLite：/var/db/powerlog/Library/BatteryLife/CurrentPowerlog.PLSQL（644，可讀；schema 私有，P2）。

## 7. 尚未驗證（M0 清單）

1. setMCLLimit:error: 是否同樣免 root 成功，且系統立即停止充電。
2. 上限是否跨重開機 / 睡眠保存。
3. temporarilyEnableCharging / fullChargeDeadline 的實際行為與時間格式。
4. 與系統「最佳化充電」的互動（是否互相覆蓋）。
5. 私有 API 在 ad-hoc 簽章的 .app 內（非命令列工具）是否同樣可用。
6. status 字典各欄位語義（充電暫停原因）。

## 8. 重現方式

    cd spikes/mcl-probe
    clang -fobjc-arc -O1 -w -framework Foundation -o mcl_read mcl_read.m
    ./mcl_read

    cd spikes/smc-probe
    clang -O1 -w -o smc_probe2 smc_probe2.c -framework IOKit
    ./smc_probe2

> 探針只做讀取；SMC 寫入測試僅有一次「權限」測試（非 root 必然失敗），未改變系統狀態。

## 9. 風險註記

- 私有 API 非官方介面，macOS 更新可能變動；本報告只代表 macOS 27.2.1 / M3。
- 本機可用上限固定為 80/85/90/95/100，無法低於 80。
- 若未來需要更低上限或區間巡航，只能走 SMC（需關 SIP），風險高，不建議。

---

## 10. 後續實測補充（同日）

### 10.1 原生 MCL 寫入（已驗證）

    supported=1 originalLimit=100
    setMCLLimit 80 -> ok=1
    readback after set: 80
    restore 100 -> ok=1
    final readback: 100

結論：非 root、未簽章程式可以設定充電上限；測試後已還原為 100%。

### 10.2 SMC 數值位元組序（已修正）

SMC 的 flt / ui16 在 Apple Silicon 為 little-endian（先前文件誤記為 big-endian）。
修正後電池溫度 = 31.5°C，與系統一致。

### 10.3 舊版第三方 App 失效原因

- 已安裝 AlDente 1.40.3，其 LaunchDaemon helper 存在但目前 not running。
- 本機 SIP enabled、M3 無 BCLM / CHWA / CH0B / CH0I，CH0J / CHLS 讀取被拒 → 舊 SMC 路線失效。
- 因此失敗原因是 macOS / 機型的介面變更，不是電池硬體問題。詳見 docs/COMPATIBILITY.md。
