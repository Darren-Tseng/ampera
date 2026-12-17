# Ampera（安培拉）

> macOS 充電保護 + 電池診斷儀表板（個人專案）

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/overview-dark.png">
    <img src="docs/images/overview-light.png" width="960" alt="Ampera 總覽介面：目前電量 82%、原生充電上限 80%，以及電池溫度、功率、電壓、電流、循環次數、健康度與電源轉接器資訊。">
  </picture>
</p>

<p align="center"><sub><b>Ampera 總覽</b>：電量、原生充電上限與電池診斷，一眼掌握電池狀態。</sub></p>

**狀態：0.5.2（Build 8，首個公開發布，MIT 授權）；含 Liquid Glass、Onboarding、登入時啟動、定時充滿、每週校準充滿、排程、出發前充滿、歷史與匯出，並可打包成 DMG。0.5.0 新增依歷史充電資料學習兩段充電時間的「定時充滿」，指定外出時間後自動對準 100% 充滿，充滿後立刻恢復保護上限；0.5.1 修正 macOS 電池校正（mitigation）期間上限被暫停卻未偵測、以及校正結束後未自動重新套用上限的問題；0.5.2 將選單列改為原生 AppKit `NSStatusItem` / `NSMenu`，修正每秒更新時有箭頭的子選單（設定充電上限等）閃一下就消失。**

## 這是什麼

常駐 macOS 選單列的原生 App：

- **電池診斷儀表板**：電量、狀態、健康度、循環、容量、電壓 / 電流 / 功率、電池溫度、充電曲線、系統負載。
- **充電保護**：使用 macOS 原生充電上限（80 / 85 / 90 / 95 / 100），支援暫時解除、回復 100%、變更紀錄與通知。
- **自動化**：依星期 / 時間排程切換上限、出發前充滿（到期或充滿後自動恢復）、每週校準充滿（僅提醒或自動）。
- **電池校正助手**：偵測 macOS 電池校正造成的「有效上限被系統提高」，顯示警告、記錄事件，並可一鍵安排充滿。
- **系統整合**：登入時自動啟動、首次啟動導覽、設定頁、選單列常駐、DMG 打包。
- **歷史與匯出**：7 / 30 天趨勢、事件時間軸、CSV / JSON / 一頁式 PDF 健檢報告。
- **Liquid Glass**：macOS 26+ 原生玻璃，跟隨系統透明度 / 對比 / 動態 / 著色設定；舊系統自動退回材質。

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

## 目標機（已實測）

- MacBook Air Mac15,12（Apple M3, 16GB）· macOS 27.2.1（Build 26B131）
- 電池：bq40z651、148 循環、健康度約 90.6%

## 下載與安裝

- 從 [GitHub Releases](https://github.com/Darren-Tseng/ampera/releases/latest) 下載 `Ampera-0.5.2.dmg`。
- 開啟 DMG，把 Ampera 拖到 Applications。
- 此版本為 ad-hoc 簽章、未經 Apple 公證；首次開啟若被 Gatekeeper 阻擋，請在 Finder 對 Ampera 按右鍵「打開」，或到「系統設定 → 隱私權與安全性」允許開啟。

## 建置與執行

    bash scripts/build-app.sh
    open build/Ampera.app

需求：macOS 14+、Xcode 27 / Swift 6.4（本專案實測環境）。不需要 root、不需要關 SIP、不需要安裝 helper。

### 打包 DMG

    bash scripts/make-dmg.sh      # 產生 build/Ampera-0.5.2.dmg

安裝時把 Ampera 拖到 /Applications。**「登入時自動啟動」需要 App 位於 /Applications 且簽章有效**；直接從 build 目錄執行時，系統可能拒絕註冊登入項目。

### App Icon

App Icon 由程式繪製、可重現產生（藍綠漸層 + 電池 + 閃電）：

    bash scripts/make-icon.sh      # 產生 Resources/AppIcon.icns

scripts/build-app.sh 會自動把 icon 放進 App bundle。

### 指令列（驗收 / 除錯用）

    .build/release/Ampera --dump            # 電池即時資料 JSON（唯讀）
    .build/release/Ampera --mcl-status      # 原生充電上限狀態（含有效上限 / 是否被校正覆寫）
    .build/release/Ampera --set-limit 80    # 設定上限（會先驗證再回讀；會改變系統設定）
    .build/release/Ampera --temporarily-disable  # 暫時解除上限
    .build/release/Ampera --restore-limit   # 回復 100%
    .build/release/Ampera --self-check      # SQLite + 排程 + 每週充滿 + 充電學習 + 定時充滿邏輯自我檢查（不碰系統設定）
    .build/release/Ampera --charge-estimate # 依近 60 天歷史資料輸出兩段充電時間估計 JSON（唯讀）
    .build/release/Ampera --export-demo DIR # 用預覽資料輸出 CSV / JSON / PDF 範例
    .build/release/Ampera --render-preview DIR   # 離屏渲染各頁 PNG（開發用）

> 登入項目指令必須從 App bundle 內執行，系統才會指向正確的 App：
> `/Applications/Ampera.app/Contents/MacOS/Ampera --login-item-status`（或 --login-item-enable / --login-item-disable / --login-item-test）

> 注意：--set-limit / --temporarily-disable 會直接寫入 macOS 原生充電上限，請在了解影響後使用。

## 目前功能（M5）

- **選單列**：原生 AppKit 實作（`NSStatusItem` + `NSMenu`）；電量圖示與百分比、快速設定上限、暫時解除、恢復上限、回復 100%、出發前充滿、定時充滿；校正進行中會顯示警告。
- **總覽**：Liquid Glass 主面板、六張即時資料卡、充電上限摘要、校正警告、轉接器資訊。
- **充電保護**：上限選擇（玻璃膠囊）、暫時解除、回復 100%、出發前充滿、定時充滿、最近變更、安全說明、電池校正助手（距上次充滿、每週充滿設定、校正警告）。
- **系統校正偵測與自動恢復**：除了 `chargeLimitTargetSoC` 欄位，也會從「上限生效中但電量高於上限仍充電」的行為偵測 macOS mitigation；校正結束或拔電後自動重新套用保護上限，接電時放電回上限。
- **定時充滿**：依歷史學習「低於 80% → 80%」與「80% → 100%」兩段充電時間，指定外出時間後自動對準 100% 充滿；等待期間維持保護上限，到時才解除，充滿 100% 後立刻恢復；目標後最多寬限 20 分鐘。
- **排程**：多條規則（星期 + 時間範圍 + 上限）、跨午夜、其他時間預設上限；每 30 秒檢查、自動切換並回讀驗證。
- **每週校準充滿**：固定星期與時間，選擇「僅提醒」或「自動充滿」；自動模式會解除上限至 100%，到期或充滿後恢復，未接電源時只提醒。
- **歷史**：7 / 30 天電量區間與溫度趨勢（Swift Charts）、事件時間軸、匯出 CSV / JSON / PDF；近 60 天充電段也用於學習兩段充電時間。
- **設定**：登入時啟動、通知、排程、每週校準充滿、安全（一鍵解除所有控制）、關於與資料。
- **Onboarding**：首次啟動引導設定初始上限與登入時啟動。
- **紀錄**：每 10 秒寫入 SQLite；上限 / 排程 / 充滿 / 校正 / 插拔電事件寫入 charge_events。

## 電池校正與 80% 上限（重要）

macOS 的 powerd 會定期做**電池校正（battery gauging）**：為了校正電量計與 QMax，它會暫時**暫停充電上限政策**，直接充到 100%。這段期間即使 App 顯示上限 80%，系統的「有效上限」仍可能是 100%——這不是 App 設定失效，而是系統行為。

**第三方 App 無法指定、排程或關閉校正時機**（PowerUI 的強制上限 API 在校正期間也會被 powerd 忽略）。Ampera 的處理方式是：

1. **偵測**：讀取有效上限（優先 `powerLogStatus.chargeLimitTargetSoC`，取不到才退回 `currentChargeLimit`），大於設定上限即視為系統覆寫；另外 2026-12-16 實測 powerd 的 battery gauging 會以 mitigation 暫停 SOC limit policy，但 `chargeLimitTargetSoC` 仍維持設定上限（80），因此也從行為偵測：上限生效中（<100、未暫時解除）、接電、電量已高於上限且仍在充電（或 100% 時仍有微量充電）持續 60 秒，即視為系統校正。兩者都會在總覽 / 保護頁 / 選單列顯示橘色警告，寫入「系統校正」事件並發通知。
2. **提示與自動恢復**：校正進行中想立刻停止充電，只能拔掉電源；校正期間即使接電也會維持 100%，macOS 不會放電回 80%。校正結束或拔電後，App 會自動重新套用原本的保護上限（事件「恢復上限」），接電時電池就會放電回 80%，並記錄「校正結束」。
3. **主動安排**：提供「安排充滿（至 100%）」與可選的「每週校準充滿」，讓你在方便的時間先滿足校正條件，降低它在出門前突然發生的機率。
4. **不假裝能控制**：App 不會嘗試繞過系統校正，也不保證校正一定不會發生。

**與定時充滿的關係**：定時充滿只是把上限短暫設為 100%、充滿後立刻恢復，不會關閉或繞過 macOS 校正。它的「80% → 100%」估計需要完整的歷史充電段；每週校準充滿或系統校正造成的充滿，只要歷史中有連貫的 80% → 100% 充電段，同樣會成為學習樣本；停留在 80% 上限的期間會結束該段充電段，不會被誤算成 80% → 100% 的時間。

## Liquid Glass 設計

- 玻璃只用於「浮動控制」：主面板、上限膠囊、主要按鈕；內容卡片維持材質，避免玻璃疊玻璃。
- 跟隨 macOS 設定：減少透明度 → 材質 / 實色；提高對比 → 強化邊框；減少動態 → 關閉縮放與脈動；Liquid Glass 著色量 → 自動調整 tint 強度；深色 / 淺色與強調色皆使用語意色。
- 詳細設計、適應矩陣與自動化流程見 [設計說明](docs/DESIGN.md)。

## 文件

- [規劃書](docs/PLAN.md)
- [設計說明：Liquid Glass / 控制 / 自動化 / M4 打磨 / M5 定時充滿](docs/DESIGN.md)
- [可行性實測](docs/FEASIBILITY.md)
- [相容性說明：為什麼舊的充電限制 App 會失效](docs/COMPATIBILITY.md)
- [專案狀態](docs/STATUS.md)
- [名稱候選](docs/NAMES.md)

## 技術重點

- 資料來源：IOKit AppleSmartBattery、IOKit AppleSMC（唯讀）、PowerUI 原生充電上限（私有 API）。
- 無 root helper、無 daemon、無網路；所有資料只留在本機。
- 私有 API 隔離在 Sources/CAmperaBridge；UI 只呼叫自家 ChargingController。
- 每次上限變更都會回讀驗證，失敗會顯示原因並記錄。
- 排程、出發前充滿、每週校準充滿、定時充滿由 App 端邏輯控制；App 未執行時不會觸發切換或解除上限（系統保留最後設定）。
- 登入時啟動使用 SMAppService.mainApp；需要 App 在 /Applications 且簽章有效。

## 授權

本專案採用 [MIT License](LICENSE) © 2026 Darren Tseng。
