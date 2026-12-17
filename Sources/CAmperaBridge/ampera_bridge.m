#import "ampera_bridge.h"
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import <IOKit/IOKitLib.h>
#include <stdio.h>
#include <string.h>

#pragma mark - SMC (IOKit AppleSMC)

typedef struct { char major, minor, build, reserved; unsigned short release; } SMCVers;
typedef struct { unsigned short version, length; unsigned int cpuPLimit, gpuPLimit, memPLimit; } SMCPLimit;
typedef struct { unsigned int dataSize, dataType; char dataAttributes; } SMCKeyInfo;
typedef struct {
    unsigned int key;
    SMCVers vers;
    SMCPLimit pLimitData;
    SMCKeyInfo keyInfo;
    unsigned char result, status, data8;
    unsigned int data32;
    unsigned char bytes[32];
} SMCKeyData;

static io_connect_t gSMCConn = 0;
static int gSMCOpenTried = 0;

static unsigned int ampera_fourcc(const char *s) {
    return ((unsigned int)(unsigned char)s[0] << 24) | ((unsigned int)(unsigned char)s[1] << 16) |
           ((unsigned int)(unsigned char)s[2] << 8) | (unsigned int)(unsigned char)s[3];
}

static kern_return_t ampera_smc_call(SMCKeyData *in, SMCKeyData *out) {
    size_t outSize = sizeof(SMCKeyData);
    return IOConnectCallStructMethod(gSMCConn, 2, in, sizeof(SMCKeyData), out, &outSize);
}

static int ampera_smc_open(void) {
    if (gSMCConn) return 1;
    if (gSMCOpenTried) return 0;
    gSMCOpenTried = 1;
    io_iterator_t iter = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSMC"), &iter) != KERN_SUCCESS) return 0;
    io_service_t dev = IOIteratorNext(iter);
    IOObjectRelease(iter);
    if (!dev) return 0;
    kern_return_t kr = IOServiceOpen(dev, mach_task_self(), 0, &gSMCConn);
    IOObjectRelease(dev);
    if (kr != KERN_SUCCESS) { gSMCConn = 0; return 0; }
    return 1;
}

static int ampera_smc_read_raw(const char *key, unsigned char *buf, unsigned int *size, unsigned int *type) {
    if (!ampera_smc_open()) return 0;
    SMCKeyData in, out;
    memset(&in, 0, sizeof in);
    memset(&out, 0, sizeof out);
    in.key = ampera_fourcc(key);
    in.data8 = 9;
    if (ampera_smc_call(&in, &out) != KERN_SUCCESS || out.result != 0) return 0;
    unsigned int dataSize = out.keyInfo.dataSize;
    if (dataSize == 0 || dataSize > 32) return 0;
    unsigned int dataType = out.keyInfo.dataType;
    memset(&in, 0, sizeof in);
    memset(&out, 0, sizeof out);
    in.key = ampera_fourcc(key);
    in.keyInfo.dataSize = dataSize;
    in.data8 = 5;
    if (ampera_smc_call(&in, &out) != KERN_SUCCESS || out.result != 0) return 0;
    memcpy(buf, out.bytes, dataSize);
    if (size) *size = dataSize;
    if (type) *type = dataType;
    return 1;
}

static int ampera_smc_read_float(const char *key, float *out) {
    unsigned char b[32]; unsigned int size = 0, type = 0;
    if (!ampera_smc_read_raw(key, b, &size, &type) || size != 4) return 0;
    unsigned int u = ((unsigned int)b[3] << 24) | ((unsigned int)b[2] << 16) | ((unsigned int)b[1] << 8) | b[0];
    float f; memcpy(&f, &u, 4); *out = f; return 1;
}

static int ampera_smc_read_u16(const char *key, unsigned short *out) {
    unsigned char b[32]; unsigned int size = 0, type = 0;
    if (!ampera_smc_read_raw(key, b, &size, &type) || size != 2) return 0;
    *out = (unsigned short)(((unsigned short)b[1] << 8) | b[0]);
    return 1;
}

static int ampera_smc_read_s16(const char *key, short *out) {
    unsigned short u = 0;
    if (!ampera_smc_read_u16(key, &u)) return 0;
    *out = (short)u;
    return 1;
}

bool ampera_smc_read(ampera_smc_readings *out) {
    memset(out, 0, sizeof *out);
    float t = 0, cpu = 0;
    unsigned short v = 0, rem = 0, full = 0;
    short a = 0;
    bool any = false;
    if (ampera_smc_read_float("TB0T", &t)) { out->temperature_c = t; any = true; }
    if (ampera_smc_read_float("TCHP", &cpu)) { out->cpu_temperature_c = cpu; any = true; }
    if (ampera_smc_read_u16("B0AV", &v)) { out->voltage_mv = v; any = true; }
    if (ampera_smc_read_s16("B0AC", &a)) { out->amperage_ma = a; any = true; }
    if (ampera_smc_read_u16("B0RM", &rem)) { out->remaining_mah = rem; any = true; }
    if (ampera_smc_read_u16("B0FC", &full)) { out->full_charge_mah = full; any = true; }
    out->ok = any;
    return any;
}

#pragma mark - Native Manual Charging Limit (PowerUI private framework)

@interface PowerUISmartChargeClient : NSObject
- (instancetype)initWithClientName:(NSString *)name;
- (BOOL)isMCLSupported;
- (unsigned char)getMCLLimitWithError:(NSError **)err;
- (NSArray *)availableChargeLimitsWithError:(NSError **)err;
- (unsigned long long)isMCLCurrentlyEnabled:(NSError **)err;
- (unsigned long long)isSmartChargingCurrentlyEnabled:(NSError **)err;
- (BOOL)setMCLLimit:(unsigned char)limit error:(NSError **)err;
- (BOOL)temporarilyDisableMCL:(NSError **)err;
- (unsigned long long)currentChargeLimit:(NSError **)err;
- (id)powerLogStatus;
@end

#pragma mark - MCL write helpers

static void ampera_mcl_write_error(char *error_out, size_t error_len, NSString *message) {
    if (!error_out || error_len == 0) return;
    const char *utf8 = message.length > 0 ? [message UTF8String] : "unknown error";
    snprintf(error_out, error_len, "%s", utf8 ?: "unknown error");
}

/// 每次寫入都重新建立 client：實測安全，且避免跨執行緒共用 XPC 連線。
static bool ampera_mcl_perform(NSString *operation, char *error_out, size_t error_len,
                               BOOL (^block)(id client, NSError **error)) {
    void *handle = dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        ampera_mcl_write_error(error_out, error_len, @"無法載入 PowerUI 私有框架");
        return false;
    }
    Class cls = objc_getClass("PowerUISmartChargeClient");
    if (!cls) {
        ampera_mcl_write_error(error_out, error_len, @"找不到 PowerUISmartChargeClient");
        return false;
    }
    id client = [[cls alloc] initWithClientName:@"com.cengyoulun.ampera"];
    if (!client) {
        ampera_mcl_write_error(error_out, error_len, @"無法建立 PowerUI 用戶端");
        return false;
    }
    NSError *error = nil;
    BOOL ok = block(client, &error);
    if (!ok) {
        NSString *detail = error
            ? [NSString stringWithFormat:@"%@ (%@ %ld)", [error localizedDescription] ?: @"未提供原因", [error domain], (long)[error code]]
            : @"系統未回報原因";
        ampera_mcl_write_error(error_out, error_len, [NSString stringWithFormat:@"%@失敗：%@", operation, detail]);
        return false;
    }
    return true;
}

bool ampera_mcl_set_limit(int limit, char *error_out, size_t error_len) {
    if (limit < 0 || limit > 100) {
        ampera_mcl_write_error(error_out, error_len, @"充電上限必須介於 0 與 100 之間");
        return false;
    }
    return ampera_mcl_perform(@"設定充電上限", error_out, error_len, ^BOOL(id client, NSError **error) {
        if (![client respondsToSelector:@selector(setMCLLimit:error:)]) {
            if (error) {
                *error = [NSError errorWithDomain:@"com.cengyoulun.ampera.mcl"
                                             code:1
                                         userInfo:@{NSLocalizedDescriptionKey: @"此 macOS 版本不支援設定充電上限"}];
            }
            return NO;
        }
        return [client setMCLLimit:(unsigned char)limit error:error];
    });
}

bool ampera_mcl_temporarily_disable(char *error_out, size_t error_len) {
    return ampera_mcl_perform(@"暫時解除充電上限", error_out, error_len, ^BOOL(id client, NSError **error) {
        if (![client respondsToSelector:@selector(temporarilyDisableMCL:)]) {
            if (error) {
                *error = [NSError errorWithDomain:@"com.cengyoulun.ampera.mcl"
                                             code:2
                                         userInfo:@{NSLocalizedDescriptionKey: @"此 macOS 版本不支援暫時解除充電上限"}];
            }
            return NO;
        }
        return [client temporarilyDisableMCL:error];
    });
}

bool ampera_mcl_read(ampera_mcl_state *out) {
    memset(out, 0, sizeof *out);
    void *handle = dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_NOW | RTLD_LOCAL);
    if (!handle) return false;
    Class cls = objc_getClass("PowerUISmartChargeClient");
    if (!cls) return false;
    id client = [[cls alloc] initWithClientName:@"com.cengyoulun.ampera"];
    if (!client) return false;

    NSError *err = nil;
    out->supported = [client isMCLSupported] ? true : false;
    if (!out->supported) return true;

    err = nil;
    unsigned char limit = [client getMCLLimitWithError:&err];
    out->current_limit = (int)limit;

    err = nil;
    NSArray *limits = [client availableChargeLimitsWithError:&err];
    int n = 0;
    for (id value in limits) {
        if (n >= 8) break;
        if ([value isKindOfClass:[NSNumber class]]) {
            out->limits[n++] = [value intValue];
        }
    }
    out->limit_count = n;

    err = nil;
    out->enabled_state = [client isMCLCurrentlyEnabled:&err];
    out->mcl_enabled = (out->enabled_state != 0);
    out->supports_temporary_disable = [client respondsToSelector:@selector(temporarilyDisableMCL:)] ? true : false;
    out->supports_effective_limit = [client respondsToSelector:@selector(currentChargeLimit:)] ? true : false;
    if (out->supports_effective_limit) {
        err = nil;
        out->effective_limit = [client currentChargeLimit:&err];
    }

    // chargeLimitTargetSoC 才是系統實際套用的充電目標：校正期間為 100，校正結束會回到使用者設定值。
    // currentChargeLimit 在校正結束後實測會殘留 100，因此只當後備。
    out->supports_target_limit = [client respondsToSelector:@selector(powerLogStatus)] ? true : false;
    if (out->supports_target_limit) {
        id logStatus = nil;
        @try {
            logStatus = [client powerLogStatus];
        } @catch (__unused NSException *exception) {
            logStatus = nil;
        }
        if ([logStatus isKindOfClass:[NSDictionary class]]) {
            id value = [logStatus objectForKey:@"chargeLimitTargetSoC"];
            if ([value isKindOfClass:[NSNumber class]]) {
                out->target_limit = [value unsignedLongLongValue];
            }
        }
    }
    err = nil;
    out->smart_charging_enabled = ([client isSmartChargingCurrentlyEnabled:&err] != 0);
    return true;
}

void ampera_mcl_limits(const ampera_mcl_state *state, int *out, int capacity) {
    if (!state || !out) return;
    for (int i = 0; i < state->limit_count && i < capacity; i++) out[i] = state->limits[i];
}
