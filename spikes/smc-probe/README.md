# SMC 探針（spikes/smc-probe）

用途：驗證本機 SMC 讀取權限、列舉充電相關鍵、測試寫入權限。M0 可行性 spike 的基礎。

## 檔案

- smc_probe.c — 最小讀取探針（開 AppleSMC、讀 BCLM/CHWA/CH0*/TB0T 等）
- smc_probe2.c — 鍵列舉（#KEY）、型別 / 大小 / 權限、數值解碼（flt / si16 / ui16）

## 執行

    clang -O1 -w -o smc_probe2 smc_probe2.c -framework IOKit
    ./smc_probe2

## 已測結果（2026-12-10，macOS 27.2.1 / M3）

- AppleSMC 可免 root 開啟；多數鍵可讀。
- CH0J、CHLS 讀取回 0xe00002c1（not privileged）。
- 寫入 CHWA 回 0xe00002c1 → 寫入需 root。
- 本機不存在 BCLM / CHWA / CH0B / CH0I（鍵位與舊 Intel 教學不同）。

## 下一步

- root 版：加入寫入、回讀驗證與「系統設定切換上限前後 diff」腳本，反推 MCL 實際使用的鍵。
