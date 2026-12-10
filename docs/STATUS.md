# 專案狀態

> 更新：2026-12-10 22:05（M4 打磨完成，版本 0.4.0 Build 4）

## 已定案

| 項目 | 決定 |
| --- | --- |
| 名稱 | **Ampera（安培拉）** |
| 私有 API | 可接受（PowerUI 原生充電上限） |
| 上限範圍 | 80 / 85 / 90 / 95 / 100（系統原生限制） |
| 首發範圍 | 儀表板 + 上限控制 + 自動化 + 歷史 / 匯出 + 系統整合 |
| UI 語言 | 繁體中文 |
| 視覺 | macOS 原生 Liquid Glass（macOS 26+），舊系統材質降級 |
| App Icon | 程式繪製（scripts/make-icon.sh），已打包進 App |
| 發布方式 | 本機自用；ad-hoc 簽章；DMG 手動安裝 |

## 已完成

### M0 可行性
- 原生 MCL 讀寫皆免 root 實測成功；SMC 讀取可用、寫入不可行。

### M1 儀表板
- 選單列、總覽 / 健康 / 充電 / 關於、SQLite 歷史、建置腳本與探針。

### M2 上限控制
- C bridge 寫入 API（setMCLLimit / 暫時解除）、ChargingController 回讀驗證。
- 保護頁上限選擇、暫時解除、恢復上限、回復 100%；事件紀錄與通知。
- 選單列快捷操作；Liquid Glass 介面與系統設定適應。

### M3 自動化與歷史（2026-12-10）
- **排程**：多條規則（星期 + 時間 + 上限）、跨午夜、其他時間預設上限；每 30 秒檢查、手動調整後 10 分鐘不覆寫；自動寫入並回讀驗證。
- **出發前充滿**：解除上限至 100%，到期或充滿後自動恢復原保護上限；選單列可快速啟動；狀態顯示倒數。
- **歷史**：SQLite 每日統計（電量區間 / 平均 / 最高溫 / 樣本數），7 / 30 天 Swift Charts 趨勢。
- **事件時間軸**：上限變更、排程切換、出發前充滿、插拔電源事件。
- **匯出**：歷史 CSV、事件 CSV、摘要 JSON、一頁式 PDF 健檢報告（A4）。
- **App Icon**：可重現的程式繪製 icon（icns），打包進 App；修正側邊欄「充電保護」圖示。

### M4 打磨與電池校正（2026-12-10，0.4.0）
- **登入時自動啟動**：SMAppService.mainApp，設定頁可切換、顯示系統狀態、需要時開啟系統設定；從 /Applications 執行才能穩定註冊。
- **Onboarding**：首次啟動引導選擇初始上限與是否登入時啟動；設定頁可重新顯示。
- **設定頁**：啟動、通知、自動化、每週校準充滿、安全（一鍵解除所有控制）、關於與資料。
- **每週校準充滿**：固定星期與時間，模式為關閉 / 僅提醒 / 自動充滿；自動模式解除上限至 100%，到期或充滿後恢復；未接電源只提醒；錯過超過 6 小時不補做；事件與通知。
- **電池校正偵測**：讀取有效上限（currentChargeLimit），大於設定上限時顯示橘色警告（總覽 / 保護頁 / 選單列）、寫入 system_override 事件、通知；校正結束記錄並恢復提示。
- **電池校正助手**：保護頁顯示距上次充滿天數、每週充滿設定與下次時間、一鍵安排充滿。
- **DMG**：scripts/make-dmg.sh 一鍵建置 + 打包 build/Ampera-0.4.0.dmg（含 /Applications 捷徑）。
- **匯出**：JSON 加入 calibration_plan；PDF 頁尾版本更新。
- **版本**：0.4.0（Build 4）。

### M4 驗收證據（本機實測）
- 建置：`bash scripts/build-app.sh` release 成功，無編譯錯誤。
- 自我檢查：`--self-check` → sqlite_check / schedule_check / calibration_check 全部 passed。
- 校正邏輯：以固定日期驗證 nextOccurrence（週日 21:00）、到期觸發、已觸發不重複、6 小時寬限、超過不補做、關閉模式不觸發。
- 匯出：`--export-demo` 產生 4 個檔案；summary.json 含 calibration_plan（mode / weekday / time / duration / last_triggered_at）；PDF 可開啟。
- 介面：`--render-preview` 輸出 18 張 light/dark PNG；已檢查設定頁（每週校準充滿卡片）與保護頁（校正助手 + 下次充滿）版面。
- 登入項目：`--login-item-test`（從 build/Ampera.app 執行）註冊成功 → 已啟用，取消註冊成功 → 未啟用；測試後保持未啟用。
- 安裝：已 ditto 到 /Applications/Ampera.app，codesign 驗證通過；從 App bundle 執行 --login-item-enable → 狀態「已啟用」，App 已從 /Applications 啟動。
- DMG：`build/Ampera-0.4.0.dmg`（約 1.5 MB）可掛載，內容含 Ampera.app 與 Applications 捷徑。
- 現況：使用者上限 80%；撰寫時系統校正中（effective_limit = 100、limit_overridden = true），App 已顯示警告並記錄，未嘗試繞過系統校正。

## 目前未做

- 低於 80% 的自訂上限（需 SMC，本機 SIP enabled 下不可行）。
- 每程式耗電排行（需 root，P2）。
- 排程 / 每週充滿在 App 未執行時不會觸發（登入時啟動可降低影響）。
- 真正的 App Store 簽章 / 公證（本機自用，ad-hoc 簽章）。

## 下一步（使用回饋）

1. 已安裝到 /Applications 並開啟登入時啟動；實際使用 1–2 天收集回饋。
2. 收集排程、每週校準充滿與介面回饋；必要時調整預設時間 / 視窗長度。
3. 可選：歷史資料保留策略、PowerLog 匯入、報告更多圖表、選單列顯示下次充滿。

## 已知注意事項

- macOS 只支援 80 / 85 / 90 / 95 / 100；低於 80 需要 SMC（本專案不做）。
- 設定 100% 後系統回報 mcl_enabled=false 是正常的（等於關閉限制）。
- **macOS 電池校正無法由 App 指定或關閉**：powerd 會暫停上限政策直接充到 100%；App 只能偵測、提示與提前安排充滿。
- 排程、出發前充滿、每週校準充滿由 App 端邏輯執行；App 結束時系統保留最後上限，重新開啟後會重新評估。
- 若出發前充滿期間 App 結束，系統會維持解除狀態；下次開啟 Ampera 會自動恢復並記錄。
- 系統通知需使用者授權；未授權時 App 仍會顯示頁內提示。
- 私有 API 可能在系統更新後失效；程式已做能力偵測與唯讀降級。
- 舊的充電限制軟體（AlDente 1.40.3）helper 未執行；建議之後移除或停用，避免搶設定。
- 常駐 UI 每秒輪詢（含 SMC），約 0.5–3% CPU；在意耗電可再調整為視窗隱藏時降頻。
