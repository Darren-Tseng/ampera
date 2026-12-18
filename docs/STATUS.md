# 專案狀態

> 更新：2026-12-18（0.5.3 Build 9：新增「充電到 80% 時彈出提醒」設定；0.5.2 為選單列原生 AppKit 修正、MIT 授權與首個公開發布；0.5.1 為電池校正 mitigation 偵測修正；0.5.0 為 M5 定時充滿與充電時間學習）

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
- **電池校正偵測**：讀取有效上限（powerLogStatus.chargeLimitTargetSoC；取不到才退回 currentChargeLimit），大於設定上限時顯示橘色警告（總覽 / 保護頁 / 選單列）、寫入 system_override 事件、通知；校正結束記錄並恢復提示。
- **電池校正助手**：保護頁顯示距上次充滿天數、每週充滿設定與下次時間、一鍵安排充滿。
- **校正提示精準化**：使用者「暫時解除上限」造成的有效上限變化不再誤報為校正；已充滿 100% 時文案改為「等待系統完成校正，建議保持接電」，並顯示校正已持續時間（重啟後由 SQLite 還原開始時間）。
- **Dock 圖示重新開啟**：關閉主視窗後點 Dock 圖示會重新顯示儀表板（applicationShouldHandleReopen），不再需要從選單列開啟。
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
- 現況：使用者上限 80%；2026-12-10 晚間 macOS 曾暫時覆寫上限並充滿 100%，App 顯示警告並記錄，未嘗試繞過系統校正。
- **2026-12-11 修正（校正誤報卡住）**：校正結束後 PowerUI 的 currentChargeLimit 仍回報 100，導致 App 一直顯示「校正中」。改以 chargeLimitTargetSoC 判斷實際有效上限（currentChargeLimit 僅後備）；`--mcl-status` 同時輸出 target_limit / current_charge_limit 方便診斷。修正後本機：limit = 80、target_limit = 80、current_charge_limit = 100（殘留值）、calibration_active = false。

### M5 定時充滿與充電時間學習（2026-12-16，0.5.0）

- **充電時間學習**：`ChargingTimeLearning.swift` 由近 60 天歷史樣本（最多 1,000,000 筆）切出充電段（episode，充電中或連續資料中電量上升時開始）；低於 80% 的速率以電量跨度加權平均（分/%），80% → 100% 取中位數（分鐘）；無資料時退回預設 1.5 分/% 與 70 分。80% 上限停留或充飽後停留會結束充電段（電量不變且功率 ≤ 0.5W 持續 ≥ 180 秒），不會被誤算進 80% → 100%；短暫掉功率（< 180 秒）橋接不中斷。
- **定時充滿規劃**：指定目標時間與緩衝（0 / 5 / 10 / 15 分鐘，預設 5），以 `planningDeadline = target − buffer` 反推最晚開始充電時間與解除上限時間；等待期間維持保護上限，到解除時間才設為 100%；時間不足時會晚於目標，目標後最多寬限 20 分鐘。
- **定時充滿流程**：建立 session 後立刻評估：已到解除時間就直接解除至 100%（記錄 `timed_charge`）；否則等待期間維持保護上限，若上限偏離保護上限會套用並記錄 `timed_charge_hold`；到解除時間設為 100%；充滿 100% 後立刻恢復原保護上限並記錄 `timed_charge_complete`；已解除後到目標時間仍未充滿，最多繼續充 20 分鐘（期間拔電會提早結束），逾時則結束並恢復（`timed_charge_expired`）；尚未解除就超過目標時間亦視為逾時。使用者可隨時取消並恢復；手動改上限會取消定時充滿。App 未執行時不會觸發。
- **UI**：保護頁新增「定時充滿」卡片，閒置時顯示學到的兩段時間與樣本數（無資料時標示預設）；設定目標時間 sheet 可選日期時間與緩衝，即時預覽最晚開始充電、預計解除上限與預估充滿時間，並顯示時間不足／晚於目標警告；進行中顯示狀態、倒數、預計解除與充滿時間、晚到提醒與取消。事件時間軸與保護頁加入 4 種定時充滿事件樣式。電池已滿 100%、MCL 不支援、已有其他充滿進行中或沒有可用保護上限時停用並說明原因。
- **CLI**：新增 `--charge-estimate` 輸出學習結果 JSON（含兩段估計、樣本數、lookback_days、source_samples 與是否使用 fallback）；`--self-check` 加入 `charge_learning_check` 與 `timed_charge_check` 並納入 exit code。
- **版本**：0.5.0（Build 6）。

### M5 驗收證據（2026-12-16，本機實測）
- 建置：`bash scripts/build-app.sh` exit 0；`build/Ampera.app` 0.5.0（Build 6）、ad-hoc signed。`bash scripts/make-dmg.sh` → `build/Ampera-0.5.0.dmg`（1,683,747 bytes）。
- 自我檢查：`--self-check` exit 0（連跑兩次輸出相同）：sqlite / schedule / calibration / charge_learning / timed_charge 全部 passed；不碰真實 DB / MCL / UserDefaults（真實 event / sample 數與 MCL 狀態前後不變，`timedChargeSession.v1` 未被建立）。
- 充電時間學習：`--charge-estimate` exit 0；2026-12-16 12:13:31 快照 6525 筆 → below80 1.46 分/%（3 次）、80→100 66.99 分（1 次）、lookback_days 60、fallback false，與獨立 Python 依規格計算（1.457705 / 3、66.991430 / 1）一致；12:23:06（6582 筆）與 12:24 最終重建後（6594 筆）取得相同值。註：12/16 舊 App 既有的充電段至驗證時仍在 99%，尚未形成第二筆完整 80→100；完成後會自動更新為 2 筆中位數。學習樣本上限最終為 1,000,000 筆（避免 60 天每 10 秒的 51.8 萬筆被截斷）。
- 定時充滿邏輯：`--self-check` 的 timed_charge_check passed；另以離線 scratch 驗證 learner 49/49、planner 31 案×15 欄位 465/465、session / nextTarget / HistoryStore 邊界；以原始 AppModel.swift + in-memory stubs 跑自動化狀態機 141 PASS / 0 FAIL（等待維持上限、到時解除、充滿立即恢復、目標後 20 分寬限、拔電提早結束、重啟各情境、取消、手動改上限取消、排程互斥、還原失敗重試、isApplyingLimit 競態等）。未在真實系統啟動測試 session 或寫入 MCL（避免改動系統設定與干擾實際資料）；30 秒真實 timer / 實機通知外觀未互動實測。
- 介面：`--render-preview` 輸出 24 張 PNG（既有 18 張 + protection-timed / protection-timed-charging / timed-charge-sheet 各 light / dark）；已檢視保護頁閒置 / 等待 / 已解除、sheet、about、settings，版面無裁切重疊、深色對比正常；active 定時充滿預覽不與出發前充滿同時顯示。
- 套件：`build/Ampera-0.5.0.dmg`（1,683,747 bytes）可掛載，內含 Ampera.app（0.5.0，Build 6）與 /Applications 捷徑。

### M5.1 電池校正（mitigation）偵測修正與自動重新套用（2026-12-16，0.5.1 / Build 7）

**使用回饋**：電池充到 100% 後，似乎不會再自動調節、放電回 80%。

**根因（本機 powerd 日誌 + App SQLite／系統狀態佐證）**：
- 12/16 11:26:19 接上電源時，powerd `[batterygauging]` 觸發 `Charge To Full Request: 1`；11:26:20 起 `[charging] SOC limit policy suspend due to mitigation active:1` 持續到 13:07 拔電。期間充電上限政策被系統暫停：電池由 76% 一路充到 100%（12:57），即使 11:43 重新寫入 80% 也被 mitigation 暫停；充到 100% 後接電維持 100%（trickle 約 2–3W），不會放電回 80%。
- 此路徑下 PowerUI 的 `getMCLLimit`（80）與 `chargeLimitTargetSoC`（80）都仍回報設定上限（powerd 充電狀態日誌 `CHNC:80` 亦同），所以舊版只檢查 `effectiveChargeLimit > chargeLimit` 會漏判：沒有顯示校正警告、沒有寫 `system_override`，App 看起來像「上限 80% 正常」但實際被系統忽略。
- 對照 12/11 00:05–00:44（mitigation 結束、SOC limit policy 恢復後）：接電狀態下電池由 96% 放電回 80% 並停在 80%，確認使用者期待的「自動放電回 80%」在政策生效時是 macOS 正常行為；政策被暫停時才不會發生。13:12:27 powerd 另記錄 `SOC limit disabled`（拔電後），而舊版校正結束只寫事件、不重新套用上限。

**修正**：
- `BatterySnapshot.swift`：新增 `isChargingAboveConfiguredLimit`（上限 <100、未暫時解除、接電、電量 > 上限且 `isCharging` 或功率 >0.5W）與 `ChargeOverrideDetector`（欄位型立即判定；行為型持續 60 秒才判定，避免到上限或切換上限的瞬時過衝誤報）。
- `AppModel.swift`：新增 `isSystemOverrideActive`；校正開始／結束訊息支援行為型情況（「已暫停 80% 上限政策（目前電量 N%）」）；校正結束或拔電後，若保護上限生效中且電量仍高於上限，自動以 `reapply_limit` 重新套用一次（同一上限不重複、5 分鐘冷卻、不與出發前充滿／定時充滿競爭）。
- UI：總覽／保護頁／選單列／校正助手改用 `model.isSystemOverrideActive`；文案改為校正期間維持 100%、不會自動放電回 80%，校正結束後 App 自動重新套用上限並放電回 80%；`--dump` 新增 `charging_above_limit`，`calibration_active` 納入行為型判定。
- `--self-check` 新增 `override_detection_check`；版本 0.5.1（Build 7）。

**驗證**：
- `bash scripts/build-app.sh` exit 0；`--self-check` exit 0：`override_detection_check: passed`，其餘 5 項皆 passed。
- 既有 AppModel harness 以原始碼重編譯重跑：141 PASS / 0 FAIL。
- 新增 scratch harness：欄位型覆寫 → 結束後 100% > 80% 自動 `reapplyLimit(80)`、事件順序正確且不重複；暫時解除不誤報；等於上限不寫入；行為型（81% 充電、欄位仍 80/80）60 秒後判 active、訊息正確、100% 仍 active、拔電後 ended + reapply 80（14 PASS / 0 FAIL）。
- 部署：已以 `ditto` 更新 `/Applications/Ampera.app`（0.5.1 Build 7，codesign 驗證通過）並重啟；啟動後偵測到電量 100% > 上限 80%、無校正進行中，於 13:39:40 自動重新套用 80%（`reapply_limit` 事件成功、回讀 80%）。`build/Ampera-0.5.1.dmg` 已產生（1,693,893 bytes）。
- 限制：修正以 12/16 現場資料（powerd 日誌、SQLite、MCL 狀態）與 harness 驗證，未在實驗室重跑完整 4 小時充電；實際「接電後放電回 80%」需等下次接電時觀察（12/11 00:05–00:44 已觀察過政策生效時的正常放電行為）。

### M5.2 選單列修正、MIT 授權與首個公開發布（2026-12-17，0.5.2 / Build 8）

**問題**：點頂端電量圖示後，游標移到「設定充電上限」箭頭，80% 等選項只閃一下便消失。

**原因**：選單列原本由 SwiftUI `MenuBarExtra(.menu)` 管理，而 `AppModel.snapshot` 等 `@Published` 狀態每秒更新；SwiftUI 在子選單展開期間重建 `NSMenu`，正在追蹤的子選單因此被收掉。

**修正**：
- `Services/MenuBarController.swift`：改用原生 AppKit `NSStatusItem` + `NSMenu`；主選單只在開啟前重建，`menuWillOpen`～`menuDidClose` 期間不再變動選單結構，狀態列按鈕的電量／圖示刷新也延後到關閉後套用。
- `AmperaApp.swift`：移除 `MenuBarExtra`，由 `AppDelegate` 持有控制器；`RootContentView` 保留 onboarding sheet 對 model 的觀察。原有上限、出發前充滿、定時充滿、校正警告、開啟儀表板與結束動作全部保留。
- 版本更新為 0.5.2（Build 8），關於頁與 PDF 匯出版本同步更新。

**公開發布**：
- 新增 `LICENSE`（MIT License © 2026 Darren Tseng），README 補上下載安裝、ad-hoc 簽章注意事項與授權說明。
- 公開前清理：`docs/NAMES.md` 的個人絕對路徑改為 `~/Documents/...`；既有 Git commit 的作者／提交者 email 改寫為 GitHub noreply（保留原 commit 訊息與變更內容）。未在原始碼或文件中發現金鑰、密碼或個資。
- 發布位置：<https://github.com/Darren-Tseng/ampera>；`v0.5.2` Release 附件為 `Ampera-0.5.2.dmg`。

**驗證**：
- `bash scripts/build-app.sh` exit 0；bundle 版本 0.5.2（Build 8），`codesign --verify --deep --strict` 通過。
- `--self-check` exit 0：sqlite / schedule / calibration / charge_learning / override_detection / timed_charge 全部 passed。
- 原生選單以 preview model 診斷：`80%` 勾選、`85/90/95/100%`、回復 100%、暫時解除、出發前充滿、定時充滿、開啟儀表板、結束的標題／狀態／action selector 正確；模擬 `menuWillOpen` 後再呼叫 `menuNeedsUpdate`，子選單與選項的物件識別均未改變。
- `bash scripts/make-dmg.sh` exit 0；`build/Ampera-0.5.2.dmg` 1,688,775 bytes，SHA-256 `9486bb2fcc02754b169d5162cf17c632917c8ed804848ee7e0cc5755a522084a`；已上傳為 GitHub Release 附件。
- 限制：未由自動化實際移動滑鼠進行 hover／點擊實測；原生 NSMenu 的展開由 macOS 管理，程式結構已確保展開期間不再重建選單。

### M5.3 充電到 80% 提醒（2026-12-18，0.5.3 / Build 9）

**功能**：
- `Models/ChargeReminder.swift`：新增 `ChargeReminderDetector` 狀態機，只在「低於 80% → 充到 80% 以上且接著電源」時觸發一次；啟動時已在 80% 以上不補發，掉回 80% 以下才重新武裝；以接電判斷，涵蓋上限設在 80% 時到達門檻即停止充電的情況。
- `Services/AppModel.swift`：新增 `charge80ReminderEnabled`（`UserDefaults` 鍵 `charge80ReminderEnabled`，預設開啟），每次讀取 snapshot 更新偵測器；條件成立且系統通知與提醒開關都開啟時，發送系統通知、頁內訊息，寫入 `charge_reminder` 事件，並在開啟設定時請求通知權限。
- `Views/SettingsView.swift`：「設定 → 通知」新增「充電到 80% 時彈出提醒」開關；系統通知關閉時停用並提示需先開啟上方通知。
- `HistoryStore.swift`、`ChargeProtectionView.swift`、`HistoryView.swift`：事件標題、時間軸文字與圖示支援 `charge_reminder`。
- 版本更新為 0.5.3（Build 9），關於頁、設定頁與 PDF 匯出版本同步更新；README、CHANGELOG、DEVELOPMENT、PLAN 更新。

**驗證**：
- `bash scripts/build-app.sh` exit 0；bundle 版本 0.5.3（Build 9），`codesign --verify --deep --strict` 通過。
- `--self-check` exit 0：新增 `charge_reminder_check: passed`，其餘 sqlite / schedule / calibration / charge_learning / timed_charge / override_detection 全部 passed。
- 設定頁 `--render-preview` 離屏渲染確認新開關排版正常。
- `bash scripts/make-dmg.sh` exit 0；`build/Ampera-0.5.3.dmg` 1,688,367 bytes，SHA-256 `9da97e8efa59caad50cb09bf6a6df6db17f81c35f2fac2036298ec69fe2a5e88`；`hdiutil verify` 通過；Release 附件為 `Ampera-0.5.3.dmg`。
- 限制：未實機等待電池實際充到 80% 觀察系統通知；通知權限需使用者授權，且 ad-hoc 簽章 App 的通知行為可能因系統版本而異，失敗時仍有頁內訊息與事件紀錄。

## 目前未做

- 低於 80% 的自訂上限（需 SMC，本機 SIP enabled 下不可行）。
- 每程式耗電排行（需 root，P2）。
- 排程 / 每週充滿 / 定時充滿在 App 未執行時不會觸發（登入時啟動可降低影響）。
- 充電時間估計目前只用歷史平均／中位數，尚未納入溫度、負載或充電功率的即時修正。
- 真正的 App Store 簽章 / 公證（本機自用，ad-hoc 簽章）。

## 下一步（使用回饋）

1. 已安裝到 /Applications 並開啟登入時啟動；實際使用 1–2 天收集回饋。
2. 收集排程、每週校準充滿、定時充滿與介面回饋；必要時調整預設時間 / 視窗長度。
3. 可選：歷史資料保留策略、PowerLog 匯入、報告更多圖表、選單列顯示下次充滿。
4. 實際使用數天後檢視學到的兩段時間是否合理；待 12/16 舊充電段完成 80→100 後確認樣本數更新為 2 筆中位數，並在實機觀察 30 秒 timer 與通知行為。

## 已知注意事項

- macOS 只支援 80 / 85 / 90 / 95 / 100；低於 80 需要 SMC（本專案不做）。
- 設定 100% 後系統回報 mcl_enabled=false 是正常的（等於關閉限制）。
- **macOS 電池校正無法由 App 指定或關閉**：powerd 會暫停上限政策直接充到 100%；校正期間（mitigation）即使上限顯示 80% 也會充到 100% 並維持 100%，第三方 App 無法強制放電回 80%，只能拔電停止充電。App 會偵測（欄位型 + 行為型）、提示、提前安排充滿；校正結束或拔電後自動重新套用保護上限，之後接電時會放電回上限。
- 排程、出發前充滿、每週校準充滿由 App 端邏輯執行；App 結束時系統保留最後上限，重新開啟後會重新評估。
- 若出發前充滿期間 App 結束，系統會維持解除狀態；下次開啟 Ampera 會自動恢復並記錄。
- 定時充滿由 App 端邏輯執行：等待期間 App 未執行不會解除上限；解除後若 App 結束，系統會維持最後上限，需等下次開啟 Ampera 處理（比照出發前充滿）。
- 定時充滿的時間估計受溫度與負載影響；80% → 100% 需有近 60 天內完整的歷史充電段（80% 以上一路充到 100%，且未被睡眠／中斷切開），資料不足時使用預設 1.5 分/% 與 70 分。
- 時間不足時定時充滿會晚於目標時間；目標後最多寬限 20 分鐘。
- 電池已滿 100%、MCL 不支援或已有其他充滿（出發前充滿／每週自動充滿／定時充滿）進行中時，無法排程定時充滿。
- 系統通知需使用者授權；未授權時 App 仍會顯示頁內提示。
- 充電到 80% 提醒預設開啟，需系統通知未關閉且使用者授權通知；App 啟動時已在 80% 以上不補發，掉回 80% 以下後下一次充電才會再提醒。
- 私有 API 可能在系統更新後失效；程式已做能力偵測與唯讀降級。
- 舊的充電限制軟體（AlDente 1.40.3）helper 未執行；建議之後移除或停用，避免搶設定。
- 常駐 UI 每秒輪詢（含 SMC），約 0.5–3% CPU；在意耗電可再調整為視窗隱藏時降頻。
