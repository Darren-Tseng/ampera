# 探針（spikes）

M0 前期驗證用的獨立小工具，不屬於正式 App。

## smc-probe/（C / IOKit）

- smc_probe.c：最小 SMC 讀取探針。
- smc_probe2.c：鍵列舉、型別 / 大小 / 權限、數值解碼。
- 結果：免 root 可讀溫度量測；CH0J / CHLS 被權限阻擋；寫入需 root。

## mcl-probe/（ObjC / PowerUI 私有框架）

- mcl_read.m：載入 PowerUI、呼叫 PowerUISmartChargeClient 讀取 MCL 狀態。
- 結果：非 root、未簽章程序可成功呼叫；支援上限 80/85/90/95/100，目前 100。
- TODO（M0）：加入 setMCLLimit / temporarilyEnableCharging 等寫入與回讀驗證。
