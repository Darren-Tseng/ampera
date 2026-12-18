# Ampera（安培拉）

> macOS 充電保護 + 電池診斷儀表板（個人專案）

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/overview-dark.png">
    <img src="docs/images/overview-light.png" width="960" alt="Ampera 總覽介面：目前電量 82%、原生充電上限 80%，以及電池溫度、功率、電壓、電流、循環次數、健康度與電源轉接器資訊。">
  </picture>
</p>

<p align="center"><sub><b>Ampera 總覽</b>：電量、原生充電上限與電池診斷，一眼掌握電池狀態。</sub></p>

<p align="center">
  <b>保護 Mac 電池：設定充電上限、需要時再充滿，並一眼掌握健康度、溫度、功率與充電紀錄。</b><br>
  <a href="https://github.com/Darren-Tseng/ampera/releases/latest"><b>下載最新版 DMG</b></a> · <a href="CHANGELOG.md">變更紀錄</a><br>
  <sub>最新版本 0.5.3（Build 9）· macOS 14+ · MIT 授權</sub>
</p>

## 這是什麼

Ampera 是常駐 macOS 選單列的原生 App，把「保護電池」與「看懂電池」放在同一個地方：

- **充電保護**：選用 macOS 原生充電上限（80 / 85 / 90 / 95 / 100%），避免電池長時間維持 100%；可隨時暫時解除或回復 100%，每次變更都有紀錄與通知；也可在設定頁開啟或關閉「充電到 80% 時彈出提醒」。
- **需要時再充滿**：出門前用「出發前充滿」、指定時間用「定時充滿」，或安排「每週校準充滿」（僅提醒 / 自動）；自動模式會在充滿或到期後回到保護上限，避免長時間滿電。
- **自動化排程**：依星期與時間範圍自動切換上限，支援跨午夜與其他時間的預設上限。
- **電池診斷儀表板**：電量、健康度、循環次數、容量、電壓、電流、功率、電池溫度、充電曲線、系統負載與電源轉接器資訊。
- **電池校正助手**：macOS 校正期間若系統暫時忽略上限，會在總覽、充電保護頁與選單列發出警告、記錄事件，並於校正結束或拔電後自動恢復保護。
- **歷史與匯出**：7 / 30 天電量與溫度趨勢、事件時間軸，並可匯出 CSV / JSON 或一頁式 PDF 健檢報告。
- **原生體驗**：常駐選單列、登入時自動啟動、首次啟用導覽，以及 macOS 26+ 的 Liquid Glass（舊系統自動退回材質）。

## 產品預覽

<table width="100%">
  <tr>
    <td align="center" valign="top" width="50%">
      <img src="docs/images/charging-protection.png" width="350" alt="Ampera 充電保護頁：目前上限 80%，可選擇 80、85、90、95 或 100%，並檢視出發前充滿、定時充滿、電池校正助手與最近變更。">
      <br><br>
      <sub><b>充電保護</b>：以 macOS 原生上限在 80 / 85 / 90 / 95 / 100% 間選擇，可暫時解除或回復 100%；下方集中顯示出發前充滿、定時充滿、電池校正助手與最近變更。</sub>
    </td>
    <td align="center" valign="top" width="50%">
      <img src="docs/images/history-trends.png" width="400" alt="Ampera 歷史與趨勢頁：7 天電池趨勢、每日電量區間、每日溫度、事件時間軸，以及 CSV、JSON、PDF 匯出按鈕。">
      <br><br>
      <sub><b>歷史與趨勢</b>：7 / 30 天電量區間與溫度趨勢、事件時間軸，並可將本機紀錄匯出為 CSV / JSON / PDF。</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" width="50%">
      <img src="docs/images/timed-charge.png" width="320" alt="Ampera 設定定時充滿視窗：指定目標時間與緩衝分鐘數，即時預覽最晚開始充電、解除上限與預計充滿時間。">
      <br><br>
      <sub><b>定時充滿</b>：指定外出時間與緩衝分鐘數，App 依歷史充電時間預估最晚何時開始充電，對準 100% 充滿後立刻恢復保護上限。</sub>
    </td>
    <td align="center" valign="top" width="50%">
      <img src="docs/images/schedule.png" width="440" alt="Ampera 排程頁：可新增多條依星期與時間範圍切換充電上限的規則，並設定其他時間的預設上限。">
      <br><br>
      <sub><b>排程</b>：以星期與時間範圍設定多條充電上限規則，也支援跨午夜與其他時間的預設上限。</sub>
    </td>
  </tr>
</table>

<sub>以上畫面由 App 內建的預覽渲染器以離屏模式與示範資料產生；Liquid Glass 顯示效果與即時數據請以實際開啟 App 為準。</sub>

## 下載與安裝

1. 前往 [GitHub Releases](https://github.com/Darren-Tseng/ampera/releases/latest) 下載最新的 `Ampera-0.5.3.dmg`。
2. 開啟 DMG，把 **Ampera** 拖到 **Applications**。
3. 從「應用程式」開啟 Ampera；首次啟動會引導你設定初始充電上限與登入時自動啟動。

> **首次開啟若被 Gatekeeper 阻擋**：此版本為 ad-hoc 簽章、未經 Apple 公證，請在 Finder 對 Ampera 按右鍵「打開」，或到「系統設定 → 隱私權與安全性」允許開啟。
>
> **「登入時自動啟動」**：需要 App 位於 `/Applications` 且簽章有效；直接從建置目錄執行時，系統可能拒絕註冊登入項目。

## 使用前請先了解

### 電池校正期間，上限可能暫時失效

macOS 會定期進行**電池校正（battery gauging）**，短暫暫停充電上限政策、把電池充到 100%。這段期間即使 Ampera 顯示上限 80%，系統仍可能繼續充電；這不是 App 設定失效，而是系統行為，第三方 App 無法指定、排程或關閉校正時機。

- **你會看到**：總覽、充電保護頁與選單列出現橘色警告，App 發出通知，時間軸記錄「系統校正」。校正期間若想立刻停止充電，只能拔掉電源。
- **Ampera 會怎麼做**：偵測到系統忽略上限時提醒你；校正結束或拔電後，自動重新套用原本的保護上限，之後接電時會放電回上限。
- **你可以先安排**：用「安排充滿（至 100%）」或「每週校準充滿」，在方便的時間先滿足校正條件，降低出門前突然被充到 100% 的機率；但無法保證完全不發生。
- **定時充滿不會跳過校正**：它只是短暫把上限設為 100%、充滿後立刻恢復，不會關閉或繞過 macOS 校正。

想了解 powerd 行為、實測數據與偵測原理，請見[技術與開發指南](docs/DEVELOPMENT.md)與[為什麼舊的充電限制軟體會失效](docs/COMPATIBILITY.md)。

### 其他使用須知

- **原生上限檔位**：macOS 原生充電上限僅支援 80 / 85 / 90 / 95 / 100%；選 100% 等於不限制，低於 80% 不在本專案範圍。
- **自動化需要 App 保持執行**：排程、出發前充滿、每週校準充滿、定時充滿由 App 端邏輯控制；Ampera 未執行時不會觸發切換或解除上限，系統只保留最後設定。可開啟「登入時自動啟動」。
- **定時充滿是估計值**：充電時間依歷史紀錄學習，實際會受溫度與負載影響；時間不足時可能晚於目標，目標後最多寬限 20 分鐘。等待期間維持保護上限，到預定時間才解除，充滿 100% 後立刻恢復。
- **通知需授權**：首次開啟時會詢問通知權限；未授權時 App 仍會顯示頁內提示，只是不會主動發送系統通知。
- **充電到 80% 提醒**：預設開啟，可在「設定 → 通知」關閉。接上電源首次充到 80% 時會發出系統通知、頁內訊息並記錄事件；每次充電只提醒一次，掉回 80% 以下後重新計算。
- **系統支援**：原生充電上限需 macOS 與機型支援（含私有 API）；本專案於 MacBook Air M3 / macOS 27.2.1 實測，系統不支援或未來更新導致失效時，App 會降級為唯讀模式。

## 隱私與安全

- **資料只留在本機**：沒有帳號、沒有網路功能、沒有遙測；電池資料只寫入本機 SQLite，匯出檔只在你手動操作時產生。
- **不需要 root、不必關 SIP**：沒有 root helper、沒有背景 daemon、不須安裝額外系統元件，也不需要降低 macOS 的安全性。
- **每次變更都回讀確認**：設定充電上限後會回讀系統值，失敗時顯示原因並記錄；需要時可在安全設定「一鍵解除所有控制」。
- **使用系統原生充電上限**：透過 macOS 原生機制控制，不繞過系統；App 結束後系統會保留最後一次上限。
- **開源透明**：採 MIT 授權，原始碼公開，可自行檢視、建置與貢獻。

## 開發與技術細節

以下給想建置、貢獻、驗收或深入理解實作的人；一般使用只需要上面的內容。完整流程整理在[技術與開發指南](docs/DEVELOPMENT.md)。

### 快速開始

需求：macOS 14+、Xcode 27 / Swift 6.4（本機實測環境）。不需要 root、不需要關 SIP、不需要安裝 helper。

```bash
git clone https://github.com/Darren-Tseng/ampera.git
cd ampera
bash scripts/build-app.sh
open build/Ampera.app
```

- 打包 DMG：`bash scripts/make-dmg.sh` → `build/Ampera-0.5.3.dmg`
- 產生 App Icon：`bash scripts/make-icon.sh` → `Resources/AppIcon.icns`
- 指令列查詢：`.build/release/Ampera --dump`（唯讀電池即時資料 JSON）；其他旗標與除錯指令見[技術與開發指南](docs/DEVELOPMENT.md)。

### 技術概覽

- **原生單一 App**：Swift / SwiftUI + AppKit，無 daemon、無 root helper、無網路；資料寫入本機 SQLite，Swift Charts 繪製趨勢。
- **資料來源**：IOKit `AppleSmartBattery`、IOKit `AppleSMC`（唯讀）、PowerUI 原生充電上限。私有 API 隔離在 `Sources/CAmperaBridge`，UI 只呼叫自家 `ChargingController`。
- **系統整合**：原生 `NSStatusItem` / `NSMenu` 選單列、`SMAppService.mainApp` 登入時啟動；`--render-preview` 可離屏渲染各頁 PNG，`--self-check` 檢查核心邏輯。
- **安全設計**：每次上限變更都回讀驗證；排程與充滿邏輯由 App 端控制，App 未執行時系統保留最後設定。

## 文件與變更紀錄

- [變更紀錄](CHANGELOG.md)：各版本新功能與修正
- [技術與開發指南](docs/DEVELOPMENT.md)：建置、打包、指令列、技術架構、電池校正偵測細節與實測環境
- [設計說明](docs/DESIGN.md)：Liquid Glass / 控制 / 自動化 / M4 打磨 / M5 定時充滿
- [相容性說明](docs/COMPATIBILITY.md)：為什麼舊的充電限制 App 會失效、macOS 校正實測
- [可行性實測](docs/FEASIBILITY.md)
- [規劃書](docs/PLAN.md)
- [專案狀態](docs/STATUS.md)：里程碑、驗收證據與已知限制
- [名稱候選](docs/NAMES.md)

## 授權

本專案採用 [MIT License](LICENSE) © 2026 Darren Tseng。
