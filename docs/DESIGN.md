# 設計說明：Liquid Glass、充電控制、M4 打磨與 M5 定時充滿

> 2026-12-16 · 對應 macOS 27.2.1（Xcode 27.2 / SDK 27.2）· 版本 0.5.0

## 1. 設計原則

依 Apple Liquid Glass 的使用原則：

1. **玻璃留給「浮動層」**：導覽、控制、主要動作與摘要面板；內容列表與資料卡不用玻璃。
2. **不疊玻璃**：玻璃面板內不再放玻璃按鈕，改用系統 bordered 按鈕。
3. **跟隨系統**：透明度、對比、動態、著色、深淺色與強調色都由系統決定，App 不強制覆寫。
4. **可降級**：macOS 26 以前、或使用者開啟「減少透明度」時，自動退回材質 / 實色，版面不變。

## 2. 玻璃使用位置

| 位置 | 元件 | 說明 |
| --- | --- | --- |
| 總覽主面板 | `HeroPanel` | 電量圓環 + 摘要 + 主要動作，浮在漸層底上 |
| 充電保護主面板 | `ChargeProtectionView.hero` | 目前上限、狀態、電池圖示 |
| 上限選擇膠囊 | `limitPill` + `GlassEffectContainer` | 五個可互動玻璃膠囊；同容器批次處理 |
| 主要動作按鈕 | `.amperaGlassButtonStyle()` | 暫時解除 / 恢復上限 / 回復 100% |
| 關於頁標頭 | `AboutView.header` | App 圖示與版本 |
| 選單列 / 側邊欄 / 工具列 | 系統 | macOS 26+ 由系統自動套用玻璃，不另加 |

內容卡（即時資料、健康、曲線、最近變更、安全說明）使用 `.amperaCard()`：材質底 + 細邊框，刻意不用玻璃。

## 3. 系統設定適應矩陣

`SystemGlassAppearance` 每 2 秒與在通知事件時重新讀取：

| 系統設定 | 來源 | App 行為 |
| --- | --- | --- |
| 減少透明度 | `NSWorkspace.accessibilityDisplayShouldReduceTransparency` | 停用 `glassEffect`，玻璃面板改 `.regularMaterial`；卡片改實色；背景移除亮面圖層 |
| 提高對比 | `accessibilityDisplayShouldIncreaseContrast` | 玻璃 / 卡片邊框加深（primary 0.22–0.30） |
| 減少動態 | `accessibilityDisplayShouldReduceMotion` | 關閉膠囊縮放、背景過場、電池圖示脈動 |
| Liquid Glass 著色量 | 全域預設 `NSGlassTintAmount`（0 = 清澈、1 = 著色） | `adaptiveTintStrength = clamp(1 − 著色量 × 1.35)`：系統越著色，自訂 tint 越淡；介面顯示「清澈 / 標準 / 著色」 |
| 深色 / 淺色 | `NSApp.effectiveAppearance` | 背景光暈與陰影強度不同；文字使用語意色 |
| 強調色 | `Color.accentColor` | 圓環、選取膠囊、圖示跟隨系統強調色 |
| macOS < 26 | `#available` | 全部玻璃退回材質 / bordered 按鈕；其餘版面一致 |

> `NSGlassTintAmount` 目前是未公開的全域偏好鍵，採「有就讀、沒有就用 0.5」的 best-effort 策略，不寫入、不依賴其存在。

## 4. M2 控制流程

```
使用者點選上限
  └─ 確認對話框
      └─ AppModel.applyLimit
          └─ ChargingController
              ├─ 讀取目前狀態（PowerUI）
              ├─ 白名單檢查（僅 80/85/90/95/100 或 100）
              ├─ setMCLLimit:error:（背景佇列）
              ├─ 每 250ms 回讀，最多 2.5 秒
              ├─ 寫入 charge_events
              ├─ 顯示頁內提示 + 系統通知
              └─ 立即刷新快照
```

### 行為語意（實測）

- 設定 80–95：`enabled_state=1`，上限生效。
- 設定 100：`enabled_state=0`，等於解除限制（系統會關閉 MCL 旗標），屬正常。
- 暫時解除：需目前有生效上限；成功後上限 100、`enabled_state=3`、`temporarily_disabled=true`。
- 恢復上限：重新 `setMCLLimit` 到上次保護值（存於 UserDefaults `lastProtectionLimit`）。
- 不直接呼叫 `enableMCL`：實測它會套回系統記住的舊上限（例如 80），可能與使用者預期不符。

### 安全設計

- 每次變更都白名單檢查 + 回讀驗證；失敗會顯示系統錯誤並記錄。
- 上限由 macOS powerd 保管，App 結束或崩潰不影響上限。
- 私有 API 全部包在 C bridge；用 `respondsToSelector` 偵測，缺失時降級唯讀。
- 通知權限未授權時不影響控制流程（頁內提示仍會顯示）。

## 5. 檔案對照

| 檔案 | 職責 |
| --- | --- |
| `DesignSystem/AmperaTheme.swift` | 玻璃面板 / 材質卡 / 玻璃按鈕 / 背景 |
| `Services/SystemGlassAppearance.swift` | 系統外觀與輔助使用設定觀察 |
| `Services/ChargingController.swift` | 寫入、回讀驗證、結果訊息 |
| `Services/AppModel.swift` | UI 狀態、事件記錄、通知、刷新 |
| `Services/MenuBarController.swift` | 原生選單列圖示與選單；展開期間凍結結構、延後按鈕刷新 |
| `Services/NotificationService.swift` | 通知授權與送出（可降級） |
| `Services/HistoryStore.swift` | SQLite samples + charge_events；`chargeTimeEstimate` 取近 60 天樣本 |
| `Services/PreviewRenderer.swift` | 開發用離屏預覽（`--render-preview`） |
| `Views/ChargeProtectionView.swift` | M2 控制頁、校正助手與定時充滿卡片 |
| `Models/Automation.swift` | 排程規則 / 引擎、出發前充滿 session |
| `Models/ChargingTimeLearning.swift` | 兩段充電時間學習、fallback、定時充滿 session 與規劃公式 |
| `Views/TimedChargeView.swift` | 定時充滿卡片與目標時間 sheet |
| `Services/CLITool.swift` | `--self-check`、`--charge-estimate`、預覽與匯出 CLI |
| `Services/ExportService.swift` | CSV / JSON / PDF 匯出與報告版面 |
| `Views/DashboardView.swift` | 總覽 / 健康 / 充電 / 關於 |
| `Views/ScheduleView.swift` | 排程規則列表與編輯器 |
| `Views/HistoryView.swift` | 趨勢圖、事件時間軸、匯出 |
| `Views/AmperaComponents.swift` | 圓環、資料卡、狀態膠囊、校正警告橫幅 |
| `Views/SettingsView.swift` | 啟動 / 通知 / 自動化 / 每週校準充滿 / 安全 / 關於 |
| `Views/OnboardingView.swift` | 首次啟動導覽（初始上限、登入時啟動） |
| `Services/LoginItemService.swift` | SMAppService 登入項目封裝與狀態對應 |
| `scripts/make-dmg.sh` | 建置 + DMG 打包 |

## 6. M3：自動化、歷史與匯出

### 導覽結構

- 電池：總覽 / 健康 / 充電 / 歷史
- 保護：充電保護 / 排程
- 設定、關於

第一次啟動另顯示 Onboarding（初始上限 + 登入時啟動），完成後不再自動出現，可由設定頁重新顯示。

新頁面沿用同一套玻璃語言：頁首主面板用玻璃，資料卡、規則列、匯出區用材質卡。

### 排程

1. 使用者在「排程」頁新增規則：星期、起訖時間、上限、是否啟用。
2. 規則存在 UserDefaults（JSON），App 啟動時載入。
3. App 每 30 秒計算 ScheduleEngine.desiredLimit：
   - 先找符合目前時間的規則（支援跨午夜），否則使用「其他時間上限」。
   - 若與目前系統上限不同、且距離上次手動調整超過 10 分鐘，就寫入並回讀驗證。
   - 以 state key（規則 ID + 上限）避免反覆寫入；手動調整會清除 key，讓排程在冷卻後重新接手。
4. 失敗或成功都寫入 charge_events，成功時可發通知。

### 出發前充滿

1. 使用者在保護頁或選單列選擇目標時間（預設下一個 08:00）。
2. App 先把上限設為 100%，並把 session（目標時間 + 原上限）存到 UserDefaults。
3. 每秒檢查：到達目標時間或電量 100% → 自動把上限恢復成原保護值，寫入事件。
4. 期間若手動改上限，會自動取消 session（避免互相覆寫）。
5. App 結束時系統保留解除狀態；下次啟動會立即檢查並恢復。

> 未使用 PowerUI 的 temporarilyEnableCharging / fullChargeDeadline：實測在電池供電下回報錯誤，且行為不夠可預測；改用「設 100% + App 端到期恢復」較安全、可驗證。

### 歷史與匯出

- 每 10 秒寫入 samples；每日以 SQLite strftime 聚合出 min / max / avg 電量與溫度。
- 歷史頁：7 / 30 天切換、電量區間圖、溫度圖、事件時間軸。
- 匯出：
  - 歷史 CSV：timestamp, percentage, temperature_c, power_w
  - 事件 CSV：timestamp, kind, from/to limit, success, message
  - 摘要 JSON：電池現況、容量、每日統計、事件、排程、出發前充滿
  - PDF：A4 一頁式健檢報告，以 SwiftUI NSHostingView + dataWithPDF 產生（純文字 / 表格，避免離屏圖表問題）

### App Icon

- 由 scripts/make-icon.swift 以 AppKit 繪製 1024px 母圖（藍綠漸層 squircle、白色電池與閃電）。
- scripts/make-icon.sh 產生 iconset 並用 iconutil 打包成 Resources/AppIcon.icns。
- build-app.sh 複製 icns 進 bundle，Info.plist 設定 CFBundleIconFile。

## 7. M4：系統整合、每週校準充滿與 DMG

### 設定頁與 Onboarding

- 設定頁沿用「頁首玻璃 + 材質卡片」：卡片依序為啟動、通知、自動化、每週校準充滿、安全、關於與資料。
- 登入時啟動以 SMAppService.mainApp 實作；畫面顯示系統回報狀態，requiresApproval 時提供開啟系統設定的按鈕。
- Onboarding 為第一次啟動的 sheet：選擇初始上限（80–100）與是否登入時啟動；選擇結果走同一套 ChargingController 與 LoginItemService，不另寫控制邏輯。
- 設定頁的「一鍵解除所有控制」會把上限設回 100%、停用排程、取消出發前充滿與每週自動充滿，但保留 App 與歷史資料。

### 每週校準充滿

macOS 電池校正（battery gauging）的時機由 powerd 依 DOD0 / QMax / 上次充滿等資料自行決定，第三方 App **沒有** API 可以指定或關閉。App 能做的只有「提前滿足條件」：

1. 使用者在設定頁選模式（關閉 / 僅提醒 / 自動充滿）、星期、時間、充滿視窗長度（1–4 小時）。
2. App 每 30 秒檢查一次；到排定時間且 6 小時內（寬限）就處理一次，處理後把排定時間記在 lastTriggeredAt，同一週不重複。
3. **僅提醒**：發通知與頁內提示，不改上限。
4. **自動充滿**：接上電源時沿用「出發前充滿」機制（上限 100%，到期或充滿後恢復原上限）；未接電源時只提醒，不把上限長時間掛在 100%。
5. 校正進行中若系統把有效上限提高到 100%，保護頁 / 總覽 / 選單列會顯示警告；想立刻停止充電只能拔電源。

> 這是「降低突然被校正的機率」，不是「控制 macOS 何時校正」；App 不會嘗試繞過系統的校正政策。

### 校正偵測

  - 有效上限取自 PowerUI powerLogStatus 的 chargeLimitTargetSoC：設定上限 80、目標 100 代表系統正在覆寫。舊的 currentChargeLimit 在校正結束後實測會殘留 100（造成「校正中」卡住），只作為取不到目標值時的後備。
  - **行為型偵測（2026-12-16 修正）**：macOS powerd 的 battery gauging 會以 mitigation 暫停 SOC limit policy，但實測 `chargeLimitTargetSoC` 仍維持設定上限（80），只讀欄位會漏判。因此新增 `ChargeOverrideDetector`：上限生效中（<100、未暫時解除）、接電、電量高於上限且仍在充電（`isCharging` 或功率 > 0.5W；含 100% 接電微量充電）持續 60 秒，也判定為系統校正。使用者自己「暫時解除上限」或把上限設為 100% 不算。
  - **自動重新套用**：校正結束或拔電後，若保護上限生效中且電量仍高於上限，App 會自動以 `reapply_limit` 事件重新套用一次上限（同一上限不重複寫入、5 分鐘冷卻、不與出發前充滿／定時充滿競爭），讓 macOS 的 SOC limit policy 恢復，接電時就會放電回上限（實測 12/11 00:05–00:44 曾由 96% 放電回 80%）。
  - **UI 狀態**：總覽／保護頁／選單列／校正助手改用 `AppModel.isSystemOverrideActive`（包含行為型判定）；文案說明校正期間維持 100%、不會自動放電回 80%，校正結束後 App 會自動重新套用上限並放電回上限。`--dump` 新增 `charging_above_limit`，`calibration_active` 納入行為型判定。
- 只有「系統造成的覆寫」才算校正：使用者自己按「暫時解除上限」（enabled_state = 3）時，有效上限也可能大於設定值，這種情況不顯示校正警告、也不寫 system_override 事件。
- App 只在狀態「變化」時記錄 system_override / system_override_ended，啟動時的初次觀察不重複寫事件。校正開始時間會從 SQLite 的 system_override 事件還原，重啟 App 後仍可顯示已持續多久。
- 提示文案分兩段：尚未充滿時顯示「校正中，完成後會恢復」；已充滿 100% 時改成「等待系統完成校正，建議保持接電」，並在橫幅與選單列顯示校正已持續時間。
- 關閉主視窗後點 Dock 圖示（reopen 事件）會經 NSApplicationDelegate 把儀表板視窗叫回前景，不必再從選單列開一次。
- 事件時間軸標題為「系統校正 / 校正結束」；保護頁顯示「電池校正助手」。

### DMG

- scripts/make-dmg.sh：先呼叫 build-app.sh，再把 App 與 /Applications 捷徑放進 staging，用 hdiutil 產生 UDZO DMG。
- 產物：build/Ampera-0.4.0.dmg（約 1.5 MB）。
- 安裝後建議把 App 放進 /Applications，登入項目才能穩定註冊。

## 8. M5：定時充滿與充電時間學習

目標：在不長時間維持 100% 的前提下，依使用者指定的外出時間，用本機歷史資料估出「低於 80% → 80%」與「80% → 100%」兩段時間；先維持保護上限等待，時間到了才解除上限，充滿 100% 後立刻恢復保護上限。

### 充電時間學習（`Models/ChargingTimeLearning.swift`）

- **資料範圍**：`HistoryStore.chargeTimeEstimate()` 取近 60 天（`ChargeTimeLearner.lookbackDays = 60`）、最多 1,000,000 筆樣本，只用 timestamp / percentage / powerWatts；唯讀，不碰系統設定。`--charge-estimate` 可輸出估計 JSON。
- **充電段（episode）切分**：依時間排序後，`powerWatts > 0.5` 視為充電中；目前沒有 episode 時，遇到充電中的樣本（或連續資料中電量上升的樣本）才開始新 episode。開始後遇到下列情況結束 episode：
  1. 與前一樣本間隔 > 180 秒（資料中斷／睡眠）；
  2. 電量下降；
  3. 電量不變且功率 ≤ 0.5W 持續 ≥ 180 秒（例如停在 80% 上限、或充飽後停住）。
  短暫掉功率（< 180 秒，例如實測 40 秒掉到 −1W）會橋接，不中斷 episode。
- **越過門檻時間**：對 80% 與 100% 門檻找第一個 `pct >= threshold` 的樣本，並用前後樣本的百分比與時間線性內插，避免整數跳階造成誤差。
- **低於 80% 速率**：只採 episode 起點 < 80%、有越過 80%、且 `80 − startPct >= 3` 的 episode（避免 78→80 這類過短雜訊）；`rate = (t80 − startTs) / 60 / (80 − startPct)` 分/%，只接受 0.05…15 分/%。以電量跨度（`80 − startPct`）加權平均：`Σ(rate × span) / Σ(span)`；樣本數為接受的 episode 數。
- **80% → 100% 時間**：只採 episode 起點 ≤ 80%、同時越過 80% 與 100%、且 `t100 > t80` 的 episode；`(t100 − t80) / 60` 分鐘，只接受 5…240 分鐘；取中位數，樣本數為接受的 episode 數。80% 停留（功率 ≤ 0.5W 且電量不變持續 ≥ 180 秒）會結束前一段 episode，因此不會把 80% 停留時間算進 80→100。
- **Fallback**：沒有可用樣本時使用預設值——低於 80% 為 1.5 分/%、80% → 100% 為 70 分鐘，樣本數 0；UI 顯示「預設，尚無紀錄」。
- **誤差來源**：實際充電時間受電池溫度、系統負載、充電功率與電量曲線（80% 以上通常較慢）影響；估計是歷史平均／中位數，不是即時模型。

### 規劃公式（`TimedChargePlanner`）

輸入：目標時間 `target`、緩衝 `bufferMinutes`（預設 5；UI 可選 0 / 5 / 10 / 15）、保護上限 `protectionLimit`（clamp 80…100）、目前電量 `currentPercentage`、是否接電、估計值與 `now`。

- `planningDeadline = target − buffer` 分鐘；排程對準扣除緩衝後的時間，確保提早充滿。
- `minutesBelow80 = estimate.minutesTo80(pct)`（≥ 80 為 0）；`minutes80To100 = estimate.minutes80To100(pct)`（< 80 回傳完整 80→100 時間；80…99 依比例分攤；≥ 100 為 0）；`total = minutesBelow80 + minutes80To100`。
- `latestStartAt = planningDeadline − total`：目前未接電時，最晚應插電開始充電的時間。
- 解除上限時間 `releaseLimitAt`：
  - 目前電量高於保護上限：`max(now, latestStartAt)`（解除前不會充電）。
  - 否則令 `desired = planningDeadline − limitToFullSeconds`，其中 `limitToFullSeconds = (100 − limit) / 20 × minutes80To100 × 60`；`reachLimitSeconds` 為目前電量充到保護上限的估計秒數（低於 80 用低於 80 速率加上保護上限以上比例；80 以上依比例；已達上限為 0）。若 `now + reachLimitSeconds <= desired`，`releaseLimitAt = desired`（先充到保護上限等待）；否則 `releaseLimitAt = now`（時間不足，立刻解除）。
- `expectedFullAt = max(planningDeadline, now + total)`；`isOnTime = expectedFullAt <= target + 1 秒`（1 秒浮點容忍）；`latenessMinutes = max(0, expectedFullAt − target) / 60`；`isBufferFeasible = now + total <= planningDeadline`。時間不足時預估充滿會晚於目標，UI 以橘色提醒。
- 進行中 session 已解除上限（`releasedAt != nil`）時，`expectedFullAt` 改以「現在 + 剩餘估計」計算（不取 `max(planningDeadline, …)`），`isBufferFeasible` 也改為 `expectedFullAt <= planningDeadline`，讓已解除後的預計充滿時間與倒數反映實際進度；規劃階段（尚未解除）仍用上面的 `max` 公式。
- `nextTarget(hour:minute:after:)` 回傳下一個指定時刻（今天已過或等於現在則明天），UI 預設目標時間為下一個 13:00。

### 自動化流程

1. 使用者在保護頁「定時充滿」卡片按「設定目標時間…」，於 sheet 選擇目標日期時間與緩衝；sheet 以 `timedChargePreview` 即時顯示目前電量、兩段估計、最晚開始充電時間、預計解除上限與預估充滿時間，時間不足或可能晚於目標時顯示警告。電池已滿 100%、MCL 不支援、已有其他充滿進行中，或沒有可用保護上限（目前上限 100 且沒有上次保護上限）時不可排程。
2. 確認後 `startTimedCharge` 建立並保存 `TimedChargeSession`（目標、原保護上限、建立時間、是否已解除、緩衝、是否已通知）並立刻評估：若已到解除時間就直接解除上限（見第 4 點）；否則進入等待期間，若目前上限偏離保護上限就套用保護上限並記錄 `timed_charge_hold`（定時充滿等待）。
3. **等待期間**：維持保護上限，不提前跳到 100%；UI 顯示「預計 HH:mm 解除上限」，未接電源時顯示「最晚 HH:mm 前插電」，超過最晚插電時間以橘色提醒。
4. **到解除時間**：App 自動把上限設為 100%，記錄 `timed_charge`（定時充滿開始），充電至 100%。
5. **充滿**：偵測到 100% 立刻恢復原保護上限，記錄 `timed_charge_complete`（定時充滿完成）並通知，避免長時間維持 100%。
6. **目標時間後**：已解除上限但尚未充滿時，繼續充電並在第一次超過 `target` 時通知一次；最晚到 `target + 20 分鐘`（`TimedChargeSession.graceInterval`），若仍未充滿、或期間拔掉電源，就結束定時充滿、恢復保護上限並記錄 `timed_charge_expired`（定時充滿結束）。若尚未解除上限就已到 `target`（例如解除失敗或 App 曾暫停），也直接結束並恢復。
7. **取消與手動改上限**：使用者可按「取消定時充滿／取消並恢復」，需要時恢復原保護上限並清除 session；套用上限中按鈕停用，避免競態。若使用者手動改上限或暫時解除，會自動取消定時充滿 session（不覆寫使用者的新選擇），避免互相覆寫。
8. **事件**：`timed_charge_hold`（定時充滿等待）、`timed_charge`、`timed_charge_complete`、`timed_charge_expired` 寫入 `charge_events`；保護頁與歷史時間軸顯示對應標題與圖示。

> 與出發前充滿的差異：出發前充滿是「立刻解除上限，到期或充滿後恢復」；定時充滿多了「先維持保護上限等待、到時才解除」與「依歷史估計反推最晚開始時間」。兩者皆由 App 端邏輯執行，App 未執行時不會觸發。

### 版本與驗證

- 版本：0.5.0（Build 6）；`--self-check` 加入 `charge_learning_check` 與 `timed_charge_check` 並納入 exit code。
- 驗收證據（build、`--charge-estimate`、`--render-preview`、DMG）記錄於 [專案狀態](STATUS.md) 的 M5 章節。

## 9. 已知限制

- 離屏預覽無法合成 Liquid Glass（會顯示材質版），玻璃效果需實際開啟 App 檢視。
- 玻璃與系統著色行為由 OS 控制；不同 macOS 版本可能有細節差異。
- 上限僅 80–100；低於 80 需要 SMC（本專案不做）。
- 系統通知需權限；ad-hoc 簽章 App 的通知行為可能因系統版本而異，失敗時不影響功能。
- 排程與出發前充滿由 App 端邏輯執行：App 未執行時不會切換上限；重新開啟後會補做評估。
- 出發前充滿期間若 App 結束，系統會維持解除上限狀態，下次開啟才恢復。
- 離屏 PDF 報告不含圖表（避免離屏渲染問題），以文字與表格呈現摘要。
- 每週校準充滿只在 App 執行時檢查；App 未執行（也未登入啟動）不會觸發。錯過超過 6 小時不補做。
- 「自動充滿」需要接上電源；未接電源時只會提醒，避免上限長時間停在 100%。
- macOS 電池校正無法指定或關閉；App 僅偵測、提示與提前安排，不保證校正不會發生。
- 電池校正（mitigation）期間 macOS 會暫停 SOC limit policy 並維持 100%；此時第三方 App 無法強制放電回 80%，只能拔電停止充電。校正結束／拔電後 App 會自動重新套用保護上限；若系統仍拒絕寫入，會顯示失敗事件與通知。
- 充電時間估計受溫度與負載影響；80% → 100% 需有近 60 天內完整的歷史充電段，否則退回預設 70 分（低於 80% 預設 1.5 分/%）。
- 定時充滿時間不足時會晚於目標；目標後最多寬限 20 分鐘。
- 定時充滿由 App 端邏輯執行：等待期間 App 未執行不會解除上限；解除後若 App 結束，系統維持最後上限，下次開啟才處理。App 未執行（也未登入啟動）時不會觸發。若是手動改上限，會取消進行中的定時充滿。
