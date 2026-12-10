#import "ampera_bridge.h"
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import <IOKit/IOKitLib.h>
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
@end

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
    out->mcl_enabled = ([client isMCLCurrentlyEnabled:&err] != 0);
    err = nil;
    out->smart_charging_enabled = ([client isSmartChargingCurrentlyEnabled:&err] != 0);
    return true;
}

void ampera_mcl_limits(const ampera_mcl_state *state, int *out, int capacity) {
    if (!state || !out) return;
    for (int i = 0; i < state->limit_count && i < capacity; i++) out[i] = state->limits[i];
}
