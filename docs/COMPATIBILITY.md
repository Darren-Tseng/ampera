# 為什麼你之前裝的充電限制軟體會失效

> 實測日期：2026-12-10 · 目標機：MacBook Air M3 / macOS 27.2.1 / SIP enabled

## 結論（先講重點）

**不是你的錯，也不像硬體故障——是那些軟體走錯了管道。**

它們大多靠 **SMC（系統管理控制器）的充電鍵** 來限制充電；但在這台機器 + 這個 macOS 版本上：

1. 本機 M3 的舊 SMC 充電鍵（BCLM / CHWA / CH0B / CH0I）**不存在**。
2. 存在的充電控制鍵（CH0J / CHLS）對一般程式**連讀取都被權限阻擋**（0xe00002c1）。
3. macOS 15 之後，SMC 寫入需要 kernel entitlement 或關閉 SIP（bclm 官方 issue 已確認）；本機 **SIP = enabled**，所以那些 App 的 helper 也寫不進去。
4. 因此不管你在 App 裡怎麼設定，它們都無法改變充電行為。

同時，我們實測證明**這台機器本身可以軟體控制充電**，只是要走 macOS 26.4 之後新增的原生「手動充電上限（MCL）」：

- 非 root、未簽章程式呼叫 PowerUISmartChargeClient：isMCLSupported = 1。
- setMCLLimit:80 → 成功，回讀 80；setMCLLimit:100 → 成功，回讀 100。
- 可用上限固定為 80 / 85 / 90 / 95 / 100。

## 現場證據

| 檢查 | 結果 |
| --- | --- |
| 已安裝 AlDente | AlDente.app 1.40.3（build 131） |
| AlDente helper | /Library/LaunchDaemons/com.apphousekitchen.aldente-pro.helper，狀態 **not running** |
| SIP | enabled |
| SMC 舊充電鍵 | BCLM / CHWA / CH0B / CH0I 不存在 |
| SMC 受保護鍵 | CH0J / CHLS 讀取回 0xe00002c1 |
| SMC 寫入（非 root） | 拒絕（0xe00002c1） |
| 原生 MCL 讀取 | 成功（80/85/90/95/100，目前 100） |
| 原生 MCL 寫入 | 成功（80 ↔ 100 來回測試後已還原） |
| 電池硬體 | 148 循環、健康度約 90.6%、Condition Normal → 看不出硬體異常 |

## 建議

1. **停用 / 移除舊的充電限制軟體**（至少把 AlDente 的 helper 移除），避免未來兩個工具搶同一組設定。
   - 移除方式：用 AlDente 內建的解除安裝，或刪除 /Library/LaunchDaemons/com.apphousekitchen.aldente-pro.helper.plist 與 /Library/PrivilegedHelperTools/ 下的 helper（需要管理者權限）。
2. 若想保留 AlDente 當監控用也可以，但不要同時讓它嘗試控制充電。
3. 之後 Ampera 的控制功能會直接使用原生 MCL，與系統設定頁面的「充電上限」是同一個機制，因此不會再出現「寫不進去」的問題。

## 為什麼硬體應該沒問題

- 電池健康度 90.6%、循環 148 次、狀態 Normal。
- 系統自己的「充電上限」功能正常（可讀可寫）。
- 問題只出在第三方 App 使用的舊 SMC 介面已被 macOS 封鎖。

> 注：以上為本機實測推論；若之後出現電池硬體異常（例如膨脹、異常掉電），仍應由 Apple 檢測。
