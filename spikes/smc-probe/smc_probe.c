#include <stdio.h>
#include <string.h>
#include <IOKit/IOKitLib.h>

typedef struct { char major; char minor; char build; char reserved; unsigned short release; } SMCVers;
typedef struct { unsigned short version; unsigned short length; unsigned int cpuPLimit; unsigned int gpuPLimit; unsigned int memPLimit; } SMCPLimit;
typedef struct { unsigned int dataSize; unsigned int dataType; char dataAttributes; } SMCKeyInfo;
typedef struct {
    unsigned int key;
    SMCVers vers;
    SMCPLimit pLimitData;
    SMCKeyInfo keyInfo;
    unsigned char result;
    unsigned char status;
    unsigned char data8;
    unsigned int data32;
    unsigned char bytes[32];
} SMCKeyData;

static io_connect_t gConn = 0;
static kern_return_t smcCall(SMCKeyData *in, SMCKeyData *out) {
    size_t outSize = sizeof(SMCKeyData);
    return IOConnectCallStructMethod(gConn, 2 /*KERNEL_INDEX_SMC*/, in, sizeof(SMCKeyData), out, &outSize);
}
static unsigned int fourCC(const char *s) {
    return ((unsigned int)(unsigned char)s[0] << 24) | ((unsigned int)(unsigned char)s[1] << 16) |
           ((unsigned int)(unsigned char)s[2] << 8) | (unsigned int)(unsigned char)s[3];
}
static void typeStr(unsigned int t, char out[5]) {
    out[0] = (char)((t >> 24) & 0xff); out[1] = (char)((t >> 16) & 0xff);
    out[2] = (char)((t >> 8) & 0xff); out[3] = (char)(t & 0xff); out[4] = 0;
}
static int readKey(const char *key, unsigned char *bytes, unsigned int *size, unsigned int *type, char infoType[5]) {
    SMCKeyData in, out;
    memset(&in, 0, sizeof in); memset(&out, 0, sizeof out);
    in.key = fourCC(key);
    in.data8 = 9; /* READ_KEYINFO */
    kern_return_t kr = smcCall(&in, &out);
    if (kr != KERN_SUCCESS) return (int)kr;
    *size = out.keyInfo.dataSize; *type = out.keyInfo.dataType;
    typeStr(*type, infoType);
    memset(&in, 0, sizeof in); memset(&out, 0, sizeof out);
    in.key = fourCC(key); in.keyInfo.dataSize = *size; in.data8 = 5; /* READ_BYTES */
    kr = smcCall(&in, &out);
    if (kr != KERN_SUCCESS) return (int)kr;
    unsigned int n = *size > 32 ? 32 : *size;
    memcpy(bytes, out.bytes, n);
    return 0;
}
int main(void) {
    io_iterator_t iter = 0;
    kern_return_t kr = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSMC"), &iter);
    printf("match kr=0x%08x\n", kr);
    io_service_t dev = IOIteratorNext(iter);
    printf("device=%u\n", (unsigned)dev);
    if (!dev) { printf("NO_APPLE_SMC_SERVICE\n"); return 1; }
    kr = IOServiceOpen(dev, mach_task_self(), 0, &gConn);
    printf("IOServiceOpen kr=0x%08x (0 = success, 0xe00002c1 = not privileged)\n", kr);
    if (kr != KERN_SUCCESS) return 2;
    const char *keys[] = {"BCLM","CHWA","CH0B","CH0I","CH0J","CH0K","CHLC","CHLS","ACEN","TB0T","TC0P","B0AC","B0AV","B0FC","B0RM","BSIn"};
    for (int i = 0; i < (int)(sizeof keys / sizeof keys[0]); i++) {
        unsigned char bytes[32]; unsigned int size = 0, type = 0; char ts[5];
        int rc = readKey(keys[i], bytes, &size, &type, ts);
        if (rc != 0) { printf("%-4s ERR 0x%08x\n", keys[i], rc); continue; }
        printf("%-4s type=%-4s size=%u raw=", keys[i], ts, size);
        for (unsigned int j = 0; j < size && j < 8; j++) printf("%02x", bytes[j]);
        printf("\n");
    }
    return 0;
}
