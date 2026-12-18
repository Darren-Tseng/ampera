# Ampera（安培拉）— macOS 充電保護與電池診斷 App 規劃書

> 版本 v0.2（規劃定稿候審）· 2026-12-10 · 目標機：MacBook Air Mac15,12（Apple M3）/ macOS 27.2.1
> 本版重點：**架構大轉向** — 實測確認 macOS 的「原生充電上限」私有 API 可以從一般（非 root、未簽章）程序呼叫，因此**不需要 root helper、不需要寫 SMC、不需要關 SIP**。

---

## 0. 摘要（先看這段）

**要做什麼**：一個常駐選單列的 macOS 原生 App。

1. **充電保護**：把充電上限設在 80%（或 85 / 90 / 95 / 100%），支援排程切換、出發前充滿、臨時解除上限。
2. **電池診斷儀表板**：健康度、循環、容量、電壓 / 電流 / 功率、電池溫度、充電與耗電趨勢、事件時間軸，可匯出報告。

**三個已實測確認的關鍵事實（2026-12-10，本機）：**

| # | 事實 | 意義 |
| --- | --- | --- |
| 1 | 一般程序（非 root、無簽章）可載入 PowerUI 私有框架並呼叫 PowerUISmartChargeClient：isMCLSupported = 1、可用上限 = 80/85/90/95/100、目前 = 100 | **充電控制不需要 root、不需要 SMC** |
| 2 | SMC 讀取（電池溫度、電芯、電流電壓）免 root 可讀；SMC 寫入非 root 被拒（0xe00002c1） | 溫度等診斷資料可用；但控制不走 SMC |
| 3 | bclm 在 macOS 15+ 需關閉 SIP 才能寫 SMC（本機 SIP = enabled），且 M3 的舊鍵（BCLM / CHWA / CH0B / CH0I）不存在 | SMC 控制路線不可行，也非必要 |

**結論**：技術風險大幅下降。v1 可以做成「單一 App、無 daemon、無 root」，先做儀表板，再做上限控制。
**唯一風險**：私有 API 可能在 macOS 更新後失效 → 以「能力偵測 + 優雅降級」處理。

**建議名稱**：Ampera（安培拉）。其他候選見 docs/NAMES.md。

---

## 1. 目標與範圍

### 1.1 背景

- 本機電池 148 循環 / 91% 健康度，想延緩衰減（避免長期滿電、高溫充電）。
- macOS 原生只有固定上限（80–100）與最佳化充電，缺少：排程、趨勢分析、健康診斷、事件記錄、跨裝置的用電洞察。
- 想要一個「自己看得懂」的儀表板，而不是系統設定裡的一個百分比。

### 1.2 MVP（v1）定義

- 選單列常駐：電量、充電狀態、電池溫度、目前上限。
- 充電上限控制：80 / 85 / 90 / 95 / 100，支援排程（例：平日 80、週末 100）、出發前充滿、臨時解除。
- 儀表板：即時狀態、健康度、循環、容量、溫度、充放電功率、7 / 30 天趨勢、事件時間軸。
- 本機 SQLite 歷史資料，可匯出 CSV / JSON。
- 所有變更都有記錄，並提供「一鍵回到 100%」與「解除控制」。

### 1.3 非目標（v1 不做）

- 低於 80% 的自訂上限、區間巡航（75–80）、溫度暫停、強制放電 → 這些需要 SMC，本機 SIP enabled 下不可行（列研究性）。
- 每支程式的耗電排行 → 需要 root（powermetrics），列 P2 選配。
- 上架 App Store（私有 API + 需關沙盒）；以本機自用 / 開發者簽章發布為主。
- 跨平台、風扇控制、系統清理、改裝電池。

---

## 2. 本機基線（實測）

| 項目 | 值 |
| --- | --- |
| 機型 | MacBook Air Mac15,12（Apple M3, 8 核, 16GB） |
| 系統 | macOS 27.2.1（Build 26B131），SIP enabled |
| 開發環境 | Xcode 27.2（27B52）、Swift 6.4.2；Homebrew；無 Apple 開發者簽章身分 |
| 電池 | bq40z651；148 循環；設計 4563 mAh；FCC 約 4132 mAh；健康度 91%；狀態 Normal |
| 即時狀態 | 80%、放電中、12.1V、-0.84A、電池溫度約 30°C |
| 原生 MCL | 支援（isMCLSupported = 1）；可用 80/85/90/95/100；目前值 100；isMCLCurrentlyEnabled = 1 |
| 其他 | isSmartChargingCurrentlyEnabled = 0；isOBCSupported = 1；isDEoCSupported = 0 |

---

## 3. 功能規劃

### 3.1 充電保護（v1，免 root）

| 功能 | 做法 | 可行性 | 說明 |
| --- | --- | --- | --- |
| 固定上限 | setMCLLimit（80/85/90/95/100） | ✅ 寫入待 M0 驗證 | 預設 80%，可調 5% 級距 |
| 上限狀態顯示 | getMCLLimit / isMCLCurrentlyEnabled / currentChargeLimit | ✅ 已驗證（讀） | 選單列與儀表板顯示「目前上限 80%」 |
| 排程切換 | 時間規則 → 切換 80 / 100 | ✅ | 例：平日 08:00–19:00 上限 80，其餘 100 |
| 出發前充滿 | temporarilyEnableCharging / fullChargeDeadline / engageFrom:until: | ✅ 待 M0 驗證 | 「明早 8 點前充滿」 |
| 臨時解除上限 | temporarilyDisableMCL / disableMCL | ✅ 待 M0 驗證 | 一鍵回到 100%，可設定自動恢復時間 |
| 充電暫停原因 | status（OBC 狀態）/ NotChargingReason | ✅ | 顯示「已達上限 / 溫度限制 / 系統最佳化」 |
| 通知 | 達上限、臨時解除到期、異常 | ✅ | UNUserNotificationCenter |
| 低於 80% 自訂上限 | SMC 寫入 | ❌ | SIP enabled 下不可行，v1 不做 |
| 區間巡航 / 溫度暫停 / 強制放電 | SMC 寫入 | ❌ | 列研究性，不納入 v1 |
| 一鍵復原 | 設回 100 + 解除所有排程 | ✅ | 移除 App 前也提供此按鈕 |

### 3.2 電池診斷儀表板（v1，免 root）

| 頁面 | 內容 | 資料來源 |
| --- | --- | --- |
| 總覽 | 大圓環電量、狀態、健康度、循環、溫度、電壓 / 電流 / 功率、預估剩餘時間、目前上限 | IOKit AppleSmartBattery + MCL API |
| 健康 | 設計容量 vs FCC、健康度趨勢（7/30/90/365 天）、每月衰減率、預估更換時點 | 自建歷史 + IOKit |
| 充電 | 充電區間分布、插電時長、上限觸發次數、高溫充電時數、功率 vs 電量曲線 | 自建歷史 |
| 功耗 | 系統即時功耗、平均瓦數、每小時耗電、轉接器 PD 資訊 | PowerTelemetryData / AdapterDetails（免 root） |
| 事件 | 插拔電、睡眠 / 喚醒、上限變更、異常、通知 | NSWorkspace + 自建事件 |
| 報告 | 匯出一頁式健檢報告（PDF / JSON / CSV） | 彙整上述 |

可選增強（P2）：每支程式耗電排行（需 root，powermetrics）、PowerLog 歷史資料匯入（schema 私有）。

### 3.3 系統整合

- MenuBarExtra：電量圓環 + 溫度 / 上限小字；點擊展開快捷操作（上限 80/100、暫時充滿、暫停排程）。
- 登入自動啟動（SMAppService.mainApp）。
- 快捷指令 / URL scheme：ampera://limit/80、ampera://topup、ampera://pause。
- CLI（選配）：ampera status / limit / history。

### 3.4 資料與隱私

- 全部本機處理，預設不聯網。
- 歷史資料存 SQLite（可選加密）；匯出由使用者手動觸發。

---

## 4. 技術設計

### 4.1 架構（單一 App，無 daemon）

    ┌────────────────────────────────────────────┐
    │              Ampera.app（SwiftUI）         │
    │  ├ MenuBarExtra（電量 / 上限 / 溫度）        │
    │  ├ Dashboard（Swift Charts）                │
    │  ├ ChargingController ──► MCLClient         │
    │  ├ BatteryMonitor（IOKit + SMC 讀取）        │
    │  ├ HistoryStore（SQLite）                   │
    │  └ Scheduler / Notifier                     │
    └────────────────────────────────────────────┘

- **無 root helper、無 LaunchDaemon、無 XPC**：v0.1 規劃的 root helper 路線已取消。
- 私有 API 以小型 ObjC shim（dlopen + class-dump 已確認的方法）包裝，Swift 端只呼叫自家 protocol。
- App Sandbox 關閉（私有框架 + IOKit），Hardened Runtime 關閉。

### 4.2 原生 MCL 私有 API（已實測）

框架：/System/Library/PrivateFrameworks/PowerUI.framework
類別：PowerUISmartChargeClient（NSObject，ObjC，可用 dlopen + objc_getClass 取得）

已實測可用的讀取方法：

| 方法 | 回傳 | 實測值 |
| --- | --- | --- |
| initWithClientName: | 實例 | 建立成功 |
| isMCLSupported | BOOL | 1 |
| availableChargeLimitsWithError: | NSArray | (80, 85, 90, 95, 100) |
| getMCLLimitWithError: | uint8 | 100 |
| currentChargeLimit: | uint64 | 100 |
| isMCLCurrentlyEnabled: | uint64 | 1 |
| isSmartChargingCurrentlyEnabled: | uint64 | 0 |
| isOBCSupported | BOOL | 1 |
| isDEoCSupported | BOOL | 0 |
| isDEoCCurrentlyEnabled: | uint64 | 1 |
| status | NSDictionary | OBC 狀態、Timeline（含 batteryLevel 80 / EligibleForIdle）等 |

待 M0 驗證的寫入方法：setMCLLimit:error:、enableMCL: / disableMCL:、temporarilyDisableMCL:、temporarilyEnableCharging:、fullChargeDeadline:、engageFrom:until:repeatUntil:overrideAllSignals:。

**重要限制**：MCL 只接受 80 / 85 / 90 / 95 / 100，不能低於 80 → 產品定位是「80% 以上守門員 + 診斷儀表板」，不是完整充電控制（如 60%）。

### 4.3 診斷資料來源（免 root）

| 資料 | 來源 | 狀態 |
| --- | --- | --- |
| 電量、狀態、電壓、電流、循環、設計 / 最大容量、剩餘時間 | IOKit AppleSmartBattery | ✅ 實測 |
| 健康度 | DesignCapacity / AppleRawMaxCapacity 計算；system_profiler 對照 | ✅ |
| 電池溫度 | SMC TB0T / TB1T / TB2T（flt）或 BatteryData.Temperature | ✅ 實測可讀 |
| 系統功耗 | AppleSmartBattery PowerTelemetryData（SystemLoad / SystemPowerIn） | ✅ 觀察到欄位 |
| 轉接器 | AdapterDetails / AppleRawAdapterDetails；SMC ACPW / ACLM | ✅ 插電時取得 |
| 電芯電壓 | SMC B0R1–B0R3（hex 32 bytes） | ✅ 可讀，解碼待做 |
| 睡眠 / 喚醒、插拔電 | NSWorkspace + IOKit 電源通知 | ✅ |
| 每程式耗電 | powermetrics（root） | ⚠️ P2 選配 |

### 4.4 安全設計

- MCL 由系統（powerd）保管：即使 App 當掉，上限仍有效，**不會把機器鎖在異常狀態**。
- App 只做「設定上限 / 暫時解除 / 排程」，不直接碰硬體暫存器。
- 每次變更：寫入 → 回讀驗證 → 記錄（時間、舊值、新值、觸發來源）。
- 上限白名單：只允許 availableChargeLimits 回報的值。
- 離開 App / 解除安裝提供「回復 100% + 解除排程」按鈕。
- 若私有 API 消失（OS 更新）：自動降級為唯讀儀表板 + 顯示「此系統不支援控制」。

### 4.5 風險與對策

| 風險 | 影響 | 對策 |
| --- | --- | --- |
| 私有 API 於 macOS 更新後失效 | 控制功能消失 | 能力偵測、降級唯讀、README 標註相容版本 |
| 私有 API 方法簽章變動 | 呼叫崩潰 | 全部用 respondsToSelector 檢查；封裝在 shim 內 |
| 只用得到 80–100 | 無法做 60% / 區間巡航 | 明確定位；未來研究 SMC（需 SIP off，不建議） |
| 與系統設定 / 最佳化充電衝突 | 行為不一致 | 顯示系統目前狀態；改動前後比對；不強制覆蓋最佳化充電 |
| 無簽章憑證 | 只能本機執行、需手動開信任 | ad-hoc 簽章；提供 build 腳本；未來可考慮開發者帳號 |
| App Sandbox / Hardened Runtime | 私有框架不可用 | 關閉兩者（本機自用可接受） |
| 電池已用 148 循環 | 改善空間有限 | 定位為「延緩衰減 + 觀測」，不做誇大承諾 |

---

## 5. 專案結構（預定）

    ampera/
    ├── project.yml                 # XcodeGen 專案描述
    ├── Ampera/                    # App target（SwiftUI，MenuBarExtra）
    │   ├── App/
    │   ├── Features/
    │   │   ├── Dashboard/
    │   │   ├── Charging/
    │   │   ├── Health/
    │   │   ├── Power/
    │   │   ├── Events/
    │   │   └── Settings/
    │   ├── DesignSystem/
    │   └── Resources/
    ├── Packages/
    │   ├── AmperaCore/            # 模型、排程、歷史、匯出
    │   ├── AmperaPower/           # IOKit + SMC 讀取
    │   └── AmperaMCL/             # PowerUI 私有 API 的 ObjC shim（刻意隔離）
    ├── Tests/
    ├── docs/
    ├── spikes/                     # 已完成的 SMC / MCL 探針
    └── scripts/
        ├── build-app.sh
        └── make-dmg.sh（選配）

---

## 6. 里程碑（含驗收標準）

| 里程碑 | 內容 | 估時 | 驗收標準 |
| --- | --- | --- | --- |
| M0 控制 API Spike | 驗證 setMCLLimit / 暫時解除 / 出發前充滿 的寫入行為與持久性；記錄回讀結果 | 0.5 天 | 設 80% 後確實停充；設回 100% 恢復；睡眠 / 重開機後狀態正確 |
| M1 儀表板（唯讀） | 選單列 + 總覽 / 健康 / 充電三頁；Swift Charts | 1–2 天 | 資料與 system_profiler 一致；連續執行 1 小時無異常 |
| M2 上限控制 | 上限調整 UI、暫時解除、回復 100%、通知 | 1–2 天 | 每次變更都回讀成功並記錄；App 結束不影響上限 |
| M3 自動化與歷史 | 排程、出發前充滿、SQLite 歷史、事件、匯出 | 2 天 | 7 天資料無缺口；排程正確切換；報告可開啟 |
| M4 打磨 | onboarding、圖示、build 腳本、README | 1–2 天 | 可重現建置；一鍵解除所有控制 |

**中止 / 降級點**：若 M0 發現寫入被系統拒絕 → 專案降級為「唯讀儀表板 + 手動設定提醒」，仍可交付。

---

## 7. 測試策略

- 單元：SMC codec（big-endian / flt / si16 / ui16）、排程計算、歷史聚合、匯出格式。
- 整合（本機）：MCL 寫入 → 回讀 → 觀察充電；插入 / 拔出電源；睡眠 / 喚醒；重開機；App 崩潰重啟。
- 安全檢查清單：
  1. 每次設定後回讀值正確。
  2. 回復 100% 後可正常充到滿。
  3. 排程關閉後不再改動上限。
  4. 私有 API 缺失時不崩潰、顯示降級提示。
  5. 不修改系統最佳化充電設定。
- 資料正確性：與 system_profiler / ioreg / 系統設定對照，誤差 < 1%。

---

## 8. 決策清單（需要你確認）

1. **名稱**：Ampera（推薦）/ Eighty / VoltNest / 其他（見 docs/NAMES.md）。
2. **接受使用私有 API**（PowerUISmartChargeClient）？這是本專案能「免 root 控制充電」的關鍵；代價是 OS 更新可能失效、不上架 App Store。
3. **可接受的充電上限範圍**：只能 80 / 85 / 90 / 95 / 100（原生限制）。可以接受嗎？還是堅持要自訂 60–75%（那就必須回到 SMC + 關 SIP 的高風險路線）。
4. **UI 語言**：繁中 / 英文 / 雙語（建議繁中，技術名詞保留英文）。
5. **首發範圍**：先只做 M0 + M1（唯讀儀表板）再決定是否加控制，或直接做到 M2？
6. **歷史資料保留**：永久 / 1 年 / 90 天。
7. **是否要 Git / 開源**：建議私人 repo，之後再決定。
8. **是否要每程式耗電排行**（需 root 取樣，P2）。

---

## 9. 下一步

1. 你確認第 8 節的決策（尤其第 2、3 點）。
2. 我依定案名稱建立專案目錄與 XcodeGen 骨架。
3. 先做 M0 spike：把已寫好的 MCL 探針升級成會寫入 / 回讀的小工具，實測 80% 上限。
4. M0 通過後進 M1 儀表板。

> 目前狀態：**只有規劃與探針，尚未開始 App 實作。**

---

## 附錄 A：已完成的探針

- spikes/smc-probe/：SMC 讀取與權限測試（C，IOKit）。
- spikes/mcl-probe/：PowerUI 私有 API 讀取測試（ObjC），已確認非 root 可呼叫。

## 附錄 B：名詞

- **MCL**：Manual Charging Limit（macOS 的「充電上限」）。
- **OBC**：Optimized Battery Charging（最佳化電池充電）。
- **DEoC**：Desktop Energy Optimization（桌面模式用電優化）。
- **FCC**：Full Charge Capacity（滿充容量）。
- **SMC**：System Management Controller。

---

## 11. 決策與進度紀錄（2026-12-10）

- 專案定名 **Ampera（安培拉）**。
- 已確認接受私有 API、接受上限僅 80–100、UI 繁體中文、首發先做儀表板。
- M0 已完成：原生 MCL **讀取與寫入皆實測成功**（設 80 → 回讀 80 → 還原 100）。
- M1 第一版已完成：選單列 + 總覽 / 健康 / 充電 / 關於 + SQLite 歷史。
- 充電控制 UI 尚未實作，等儀表板回饋後進入 M2。
- **M2 已完成（2026-12-10）**：
  - 充電上限控制 UI（80/85/90/95/100）、暫時解除、恢復上限、回復 100%，全部經寫入 → 回讀驗證。
  - 每次變更寫入 SQLite `charge_events` 並可發系統通知；選單列提供快捷操作。
  - 介面改版為 macOS 原生 **Liquid Glass**，跟隨減少透明度 / 高對比 / 減少動態 / 著色量 / 深淺色，舊系統自動退回材質。設計細節見 docs/DESIGN.md。
  - 實測：85 → 暫時解除（state=3）→ 恢復 85 → 回復 100，跨行程持久；測試後已還原 100%。
- 下一步：M3（排程、出發前充滿、事件時間軸、匯出）。
- **M3 已完成（2026-12-10）**：
  - 排程：多規則（星期 / 時間 / 上限）、跨午夜、其他時間預設上限，每 30 秒自動切換並回讀；手動調整後 10 分鐘不覆寫。
  - 出發前充滿：解除上限至 100%，到期或充滿後自動恢復原上限；選單列可快速啟動。
  - 歷史：7 / 30 天電量區間與溫度趨勢、事件時間軸（上限 / 排程 / 充滿 / 插拔電）。
  - 匯出：歷史 CSV、事件 CSV、摘要 JSON、一頁式 PDF 健檢報告。
  - App Icon 以程式繪製並打包；修正側邊欄圖示。
  - E2E 驗證：排程自動切換（80→85→還原 80）、出發前充滿到期自動恢復（100→80）、匯出格式與 PDF 版面。
- 下一步：M4 打磨（登入自動啟動、onboarding、DMG）與實際使用回饋。
- **M4 已完成（2026-12-10，0.4.0 Build 4）**：
  - 登入時自動啟動（SMAppService.mainApp）、設定頁（啟動 / 通知 / 自動化 / 每週校準充滿 / 安全 / 關於）、首次啟動 Onboarding。
  - 每週校準充滿：固定星期與時間，關閉 / 僅提醒 / 自動充滿三種模式；自動模式沿用出發前充滿機制，未接電源只提醒，6 小時寬限、不重複觸發。
  - 電池校正偵測：新增有效上限（currentChargeLimit）讀取；系統覆寫上限時顯示警告、寫入事件與通知，校正結束後記錄恢復。
  - 電池校正助手：距上次充滿天數、下次每週充滿、一鍵安排充滿。
  - DMG 打包（scripts/make-dmg.sh）；匯出 JSON 加入 calibration_plan；PDF 頁尾版本更新。
  - 驗收：release 建置成功；--self-check 的 sqlite / schedule / calibration 全部 passed；preview 18 張 light/dark 版面檢查；DMG 可掛載；登入項目註冊 / 取消測試後還原。
- 下一步：安裝到 /Applications 實際使用，收集排程與每週充滿回饋。
- **M5 已完成（2026-12-16，0.5.0 Build 6）**：定時充滿（依近 60 天歷史學習低於 80% 速率與 80%→100% 時間，指定目標時間與緩衝後反推最晚開始充電／解除上限時間；等待期間維持保護上限，充滿 100% 立刻恢復，目標後最多寬限 20 分）；UI 卡片與設定 sheet、4 種事件、選單列快捷、`--charge-estimate`、self-check 新檢查、JSON 匯出、DMG 與文件。驗收證據見 docs/STATUS.md。
- **M5.1 已完成（2026-12-16，0.5.1 Build 7）**：電池校正（mitigation）行為型偵測（電量高於上限仍充電 60 秒）、校正結束／拔電後自動重新套用保護上限、校正文案與 `--dump`／`--self-check` 更新。根因與驗證見 docs/STATUS.md。
- **M5.2 已完成（2026-12-17，0.5.2 Build 8）**：選單列由 SwiftUI `MenuBarExtra(.menu)` 改為原生 AppKit `NSStatusItem` + `NSMenu`，修正每秒更新導致「設定充電上限」等子選單閃一下就消失；加入 MIT 授權並公開發布原始碼與 DMG。
- **M5.3 已完成（2026-12-18，0.5.3 Build 9）**：新增「充電到 80% 時彈出提醒」設定（設定 → 通知，預設開啟），接電首次充到 80% 發送系統通知、頁內訊息並記錄事件；狀態機避免啟動補發與重複提醒，納入 `--self-check`；同步釋出 `Ampera-0.5.3.dmg`。
