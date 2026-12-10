#ifndef AMPERA_BRIDGE_H
#define AMPERA_BRIDGE_H

#include <stdbool.h>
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

#ifdef __cplusplus
}
#endif

#endif
