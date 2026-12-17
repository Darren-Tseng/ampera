#ifndef AMPERA_BRIDGE_H
#define AMPERA_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    bool supported;
    bool mcl_enabled;
    bool smart_charging_enabled;
    int current_limit;
    int limits[8];
    int limit_count;
    /* 0 = 停用, 1 = 啟用, 3 = 暫時解除（實測值）。 */
    uint64_t enabled_state;
    bool supports_temporary_disable;
    /* PowerUI currentChargeLimit：舊的「有效上限」欄位。實測 macOS 電池校正結束後
       這個值不一定會回落（會殘留 100），只能當後備，不可單獨用來判斷校正。 */
    uint64_t effective_limit;
    bool supports_effective_limit;
    /* PowerUI powerLogStatus 的 chargeLimitTargetSoC：系統實際套用的充電目標 SoC。
       校正期間會暫時變成 100，結束後回到使用者設定值；用來判斷校正比 currentChargeLimit 可靠。 */
    uint64_t target_limit;
    bool supports_target_limit;
} ampera_mcl_state;

typedef struct {
    bool ok;
    double temperature_c;
    double cpu_temperature_c;
    uint16_t voltage_mv;
    int16_t amperage_ma;
    uint16_t remaining_mah;
    uint16_t full_charge_mah;
} ampera_smc_readings;

bool ampera_mcl_read(ampera_mcl_state *out);
void ampera_mcl_limits(const ampera_mcl_state *state, int *out, int capacity);
bool ampera_smc_read(ampera_smc_readings *out);

/* 寫入。成功回傳 true；失敗回傳 false 並把 UTF-8 錯誤訊息寫入 error_out。 */
bool ampera_mcl_set_limit(int limit, char *error_out, size_t error_len);
bool ampera_mcl_temporarily_disable(char *error_out, size_t error_len);

#ifdef __cplusplus
}
#endif

#endif
