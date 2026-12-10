# 設計說明：Liquid Glass 與 M2 充電控制

> 2026-12-10 · 對應 macOS 27.2.1（Xcode 27.2 / SDK 27.2）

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
| `Services/NotificationService.swift` | 通知授權與送出（可降級） |
| `Services/HistoryStore.swift` | SQLite samples + charge_events |
| `Services/PreviewRenderer.swift` | 開發用離屏預覽（`--render-preview`） |
| `Views/ChargeProtectionView.swift` | M2 控制頁 |
| `Models/Automation.swift` | 排程規則 / 引擎、出發前充滿 session |
| `Services/ExportService.swift` | CSV / JSON / PDF 匯出與報告版面 |
| `Views/DashboardView.swift` | 總覽 / 健康 / 充電 / 關於 |
| `Views/ScheduleView.swift` | 排程規則列表與編輯器 |
| `Views/HistoryView.swift` | 趨勢圖、事件時間軸、匯出 |
| `Views/AmperaComponents.swift` | 圓環、資料卡、狀態膠囊等 |

## 6. M3：自動化、歷史與匯出

### 導覽結構

- 電池：總覽 / 健康 / 充電 / 歷史
- 保護：充電保護 / 排程
- 關於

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

## 7. 已知限制

- 離屏預覽無法合成 Liquid Glass（會顯示材質版），玻璃效果需實際開啟 App 檢視。
- 玻璃與系統著色行為由 OS 控制；不同 macOS 版本可能有細節差異。
- 上限僅 80–100；低於 80 需要 SMC（本專案不做）。
- 系統通知需權限；ad-hoc 簽章 App 的通知行為可能因系統版本而異，失敗時不影響功能。
- 排程與出發前充滿由 App 端邏輯執行：App 未執行時不會切換上限；重新開啟後會補做評估。
- 出發前充滿期間若 App 結束，系統會維持解除上限狀態，下次開啟才恢復。
- 離屏 PDF 報告不含圖表（避免離屏渲染問題），以文字與表格呈現摘要。
