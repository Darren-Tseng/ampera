#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/runtime.h>

@interface PowerUISmartChargeClient : NSObject
- (instancetype)initWithClientName:(NSString *)name;
- (BOOL)isMCLSupported;
- (BOOL)isOBCSupported;
- (BOOL)isDEoCSupported;
- (id)status;
- (NSArray *)availableChargeLimitsWithError:(NSError **)err;
- (unsigned char)getMCLLimitWithError:(NSError **)err;
- (unsigned long long)isMCLCurrentlyEnabled:(NSError **)err;
- (unsigned long long)isSmartChargingCurrentlyEnabled:(NSError **)err;
- (unsigned long long)currentChargeLimit:(NSError **)err;
- (BOOL)isOBCEngaged:(BOOL *)engaged chargingOverrideAllowed:(BOOL *)allowed withError:(NSError **)err;
- (unsigned long long)isDEoCCurrentlyEnabled:(NSError **)err;
@end

static const char *S(id o) { return o ? [[o description] UTF8String] : "nil"; }

int main(void) {
    @autoreleasepool {
        void *h = dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_NOW | RTLD_LOCAL);
        printf("dlopen: %s\n", h ? "OK" : dlerror());
        Class c = objc_getClass("PowerUISmartChargeClient");
        if (!c) { printf("class not found\n"); return 1; }
        PowerUISmartChargeClient *client = [[c alloc] initWithClientName:@"com.ampera.probe"];
        printf("client: %s\n", client ? "created" : "nil");
        printf("isMCLSupported: %d\n", [client isMCLSupported]);
        printf("isOBCSupported: %d\n", [client isOBCSupported]);
        printf("isDEoCSupported: %d\n", [client isDEoCSupported]);
        printf("status: %s\n", S([client status]));
        fflush(stdout);
        NSError *e = nil;
        NSArray *limits = [client availableChargeLimitsWithError:&e];
        printf("availableChargeLimits: %s | err=%s\n", S(limits), S(e));
        e = nil;
        unsigned char lim = [client getMCLLimitWithError:&e];
        printf("getMCLLimit: %u | err=%s\n", lim, S(e));
        e = nil;
        unsigned long long mclOn = [client isMCLCurrentlyEnabled:&e];
        printf("isMCLCurrentlyEnabled: %llu | err=%s\n", mclOn, S(e));
        e = nil;
        unsigned long long sc = [client isSmartChargingCurrentlyEnabled:&e];
        printf("isSmartChargingCurrentlyEnabled: %llu | err=%s\n", sc, S(e));
        e = nil;
        unsigned long long cl = [client currentChargeLimit:&e];
        printf("currentChargeLimit: %llu | err=%s\n", cl, S(e));
        e = nil;
        unsigned long long deoc = [client isDEoCCurrentlyEnabled:&e];
        printf("isDEoCCurrentlyEnabled: %llu | err=%s\n", deoc, S(e));
        BOOL engaged = NO, override = NO;
        e = nil;
        BOOL ok = [client isOBCEngaged:&engaged chargingOverrideAllowed:&override withError:&e];
        printf("isOBCEngaged: ok=%d engaged=%d override=%d | err=%s\n", ok, engaged, override, S(e));
        fflush(stdout);
    }
    return 0;
}
