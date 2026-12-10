# Ampera（安培拉）

> macOS 充電保護 + 電池診斷儀表板（個人專案）

**狀態：M1 唯讀儀表板已完成，可執行；充電控制尚未啟用。**

## 這是什麼

常駐 macOS 選單列的原生 App：

- **電池診斷儀表板**：電量、狀態、健康度、循環、容量、電壓 / 電流 / 功率、電池溫度、充電曲線、系統負載。
- **充電保護（下一階段）**：使用 macOS 原生充電上限（80 / 85 / 90 / 95 / 100），支援排程與出發前充滿。

## 目標機（已實測）

- MacBook Air Mac15,12（Apple M3, 16GB）· macOS 27.2.1（Build 26B131）
- 電池：bq40z651、148 循環、健康度約 90.6%

## 建置與執行

    bash scripts/build-app.sh
    open build/Ampera.app

或直接看即時資料（不開 GUI）：

    .build/release/Ampera --dump

需求：Xcode 27 / Swift 6.4（本機已具備）。不需要 root、不需要關 SIP、不需要安裝 helper。

## 目前功能（M1）

- 選單列：電量百分比。
- 總覽：電量圓環、狀態、剩餘時間、電池溫度、功率、電壓、電流、循環、健康度、原生充電上限、轉接器資訊。
- 健康：健康度圓環、設計 / 滿充 / 目前容量、循環次數。
- 充電：近一小時電量曲線（Swift Charts）、充電狀態、系統負載。
- 歷史：每 10 秒寫入本機 SQLite。

## 文件

- [規劃書](docs/PLAN.md)
- [可行性實測](docs/FEASIBILITY.md)
- [相容性說明：為什麼舊的充電限制 App 會失效](docs/COMPATIBILITY.md)
- [專案狀態](docs/STATUS.md)
- [名稱候選](docs/NAMES.md)

## 技術重點

- 資料來源：IOKit AppleSmartBattery、IOKit AppleSMC（唯讀）、PowerUI 原生充電上限（唯讀）。
- 無 root helper、無 daemon、無網路。
- 私有 API 隔離在 Sources/CAmperaBridge，之後要換實作只需改這一層。
