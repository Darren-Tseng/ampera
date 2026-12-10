# Ampera（安培拉）

> macOS 充電保護 + 電池診斷儀表板（個人專案）

**狀態：M3 自動化與歷史完成，可執行；含 Liquid Glass 介面、App Icon、排程、出發前充滿、歷史趨勢與匯出。**

## 這是什麼

常駐 macOS 選單列的原生 App：

- **電池診斷儀表板**：電量、狀態、健康度、循環、容量、電壓 / 電流 / 功率、電池溫度、充電曲線、系統負載。
- **充電保護**：使用 macOS 原生充電上限（80 / 85 / 90 / 95 / 100），支援暫時解除、回復 100%、變更紀錄與通知。
- **自動化**：依星期 / 時間排程切換上限、出發前充滿（到期或充滿後自動恢復）。
- **歷史與匯出**：7 / 30 天趨勢、事件時間軸、CSV / JSON / 一頁式 PDF 健檢報告。
- **Liquid Glass**：macOS 26+ 原生玻璃，跟隨系統透明度 / 對比 / 動態 / 著色設定；舊系統自動退回材質。

## 目標機（已實測）

- MacBook Air Mac15,12（Apple M3, 16GB）· macOS 27.2.1（Build 26B131）
- 電池：bq40z651、148 循環、健康度約 90.6%

## 建置與執行

    bash scripts/build-app.sh
    open build/Ampera.app

需求：Xcode 27 / Swift 6.4（本機已具備）。不需要 root、不需要關 SIP、不需要安裝 helper。

### App Icon

App Icon 由程式繪製、可重現產生（藍綠漸層 + 電池 + 閃電）：

    bash scripts/make-icon.sh      # 產生 Resources/AppIcon.icns

scripts/build-app.sh 會自動把 icon 放進 App bundle。

### 指令列（驗收 / 除錯用）

    .build/release/Ampera --dump            # 電池即時資料 JSON（唯讀）
    .build/release/Ampera --mcl-status      # 原生充電上限狀態
    .build/release/Ampera --set-limit 80    # 設定上限（會先驗證再回讀；會改變系統設定）
    .build/release/Ampera --temporarily-disable  # 暫時解除上限
    .build/release/Ampera --restore-limit   # 回復 100%
    .build/release/Ampera --self-check      # SQLite + 排程引擎自我檢查（不碰系統設定）
    .build/release/Ampera --export-demo DIR # 用預覽資料輸出 CSV / JSON / PDF 範例
    .build/release/Ampera --render-preview DIR   # 離屏渲染各頁 PNG（開發用）

> 注意：--set-limit / --temporarily-disable 會直接寫入 macOS 原生充電上限，請在了解影響後使用。

## 目前功能（M3）

- **選單列**：電量圖示與百分比；快速設定上限、暫時解除、恢復上限、回復 100%、出發前充滿。
- **總覽**：Liquid Glass 主面板、六張即時資料卡、充電上限摘要、轉接器資訊。
- **充電保護**：上限選擇（玻璃膠囊）、暫時解除、回復 100%、出發前充滿、最近變更、安全說明。
- **排程**：多條規則（星期 + 時間範圍 + 上限）、跨午夜、其他時間預設上限；每 30 秒檢查、自動切換並回讀驗證。
- **歷史**：7 / 30 天電量區間與溫度趨勢（Swift Charts）、事件時間軸、匯出 CSV / JSON / PDF。
- **健康 / 充電 / 關於**：維持 M1–M2 內容並更新版本資訊。
- **紀錄**：每 10 秒寫入 SQLite；上限 / 排程 / 充滿 / 插拔電事件寫入 charge_events。

## Liquid Glass 設計

- 玻璃只用於「浮動控制」：主面板、上限膠囊、主要按鈕；內容卡片維持材質，避免玻璃疊玻璃。
- 跟隨 macOS 設定：減少透明度 → 材質 / 實色；提高對比 → 強化邊框；減少動態 → 關閉縮放與脈動；Liquid Glass 著色量 → 自動調整 tint 強度；深色 / 淺色與強調色皆使用語意色。
- 詳細設計、適應矩陣與自動化流程見 [設計說明](docs/DESIGN.md)。

## 文件

- [規劃書](docs/PLAN.md)
- [設計說明：Liquid Glass / M2 控制 / M3 自動化](docs/DESIGN.md)
- [可行性實測](docs/FEASIBILITY.md)
- [相容性說明：為什麼舊的充電限制 App 會失效](docs/COMPATIBILITY.md)
- [專案狀態](docs/STATUS.md)
- [名稱候選](docs/NAMES.md)

## 技術重點

- 資料來源：IOKit AppleSmartBattery、IOKit AppleSMC（唯讀）、PowerUI 原生充電上限（私有 API）。
- 無 root helper、無 daemon、無網路；所有資料只留在本機。
- 私有 API 隔離在 Sources/CAmperaBridge；UI 只呼叫自家 ChargingController。
- 每次上限變更都會回讀驗證，失敗會顯示原因並記錄。
- 排程與出發前充滿由 App 端邏輯控制；App 未執行時不會切換上限（系統保留最後設定）。
