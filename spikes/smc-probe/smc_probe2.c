#include <stdio.h>
#include <string.h>
#include <IOKit/IOKitLib.h>

typedef struct { char major; char minor; char build; char reserved; unsigned short release; } SMCVers;
typedef struct { unsigned short version; unsigned short length; unsigned int cpuPLimit; unsigned int gpuPLimit; unsigned int memPLimit; } SMCPLimit;
typedef struct { unsigned int dataSize; unsigned int dataType; char dataAttributes; } SMCKeyInfo;
typedef struct {
    unsigned int key; SMCVers vers; SMCPLimit pLimitData; SMCKeyInfo keyInfo;
    unsigned char result, status, data8; unsigned int data32; unsigned char bytes[32];
} SMCKeyData;

static io_connect_t gConn = 0;
static kern_return_t smcCall(SMCKeyData *in, SMCKeyData *out) {
    size_t outSize = sizeof(SMCKeyData);
    return IOConnectCallStructMethod(gConn, 2, in, sizeof(SMCKeyData), out, &outSize);
}
static unsigned int fourCC(const char *s) {
    return ((unsigned)(unsigned char)s[0] << 24) | ((unsigned)(unsigned char)s[1] << 16) |
           ((unsigned)(unsigned char)s[2] << 8) | (unsigned)(unsigned char)s[3];
}
static void typeStr(unsigned t, char out[5]) {
    out[0]=(char)(t>>24); out[1]=(char)(t>>16); out[2]=(char)(t>>8); out[3]=(char)t; out[4]=0;
}
/* returns kern err; fills keyinfo + result code */
static kern_return_t keyInfo(const char *key, unsigned *size, unsigned *type, unsigned char *attrs, unsigned char *result) {
    SMCKeyData in, out; memset(&in,0,sizeof in); memset(&out,0,sizeof out);
    in.key = fourCC(key); in.data8 = 9;
    kern_return_t kr = smcCall(&in, &out);
    if (kr == KERN_SUCCESS) { *size = out.keyInfo.dataSize; *type = out.keyInfo.dataType; *attrs = (unsigned char)out.keyInfo.dataAttributes; *result = out.result; }
    return kr;
}
static kern_return_t readBytes(const char *key, unsigned size, unsigned char *bytes, unsigned *result) {
    SMCKeyData in, out; memset(&in,0,sizeof in); memset(&out,0,sizeof out);
    in.key = fourCC(key); in.keyInfo.dataSize = size; in.data8 = 5;
    kern_return_t kr = smcCall(&in, &out);
    if (kr == KERN_SUCCESS) { unsigned n = size > 32 ? 32 : size; memcpy(bytes, out.bytes, n); *result = out.result; }
    return kr;
}
/* write attempt: returns kern err + smc result */
static kern_return_t writeBytes(const char *key, const unsigned char *data, unsigned size, unsigned *result) {
    SMCKeyData in, out; memset(&in,0,sizeof in); memset(&out,0,sizeof out);
    in.key = fourCC(key); in.keyInfo.dataSize = size; in.data8 = 6;
    memcpy(in.bytes, data, size > 32 ? 32 : size);
    kern_return_t kr = smcCall(&in, &out);
    if (kr == KERN_SUCCESS) *result = out.result;
    return kr;
}
int main(void) {
    io_iterator_t iter = 0;
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSMC"), &iter);
    io_service_t dev = IOIteratorNext(iter);
    if (!dev) { printf("NO_SERVICE\n"); return 1; }
    kern_return_t kr = IOServiceOpen(dev, mach_task_self(), 0, &gConn);
    printf("open kr=0x%08x\n", kr);
    if (kr != KERN_SUCCESS) return 2;

    /* key count */
    unsigned sz=0, ty=0, res=0; unsigned char attrs=0;
    if (keyInfo("#KEY", &sz, &ty, &attrs, &res) == KERN_SUCCESS && sz == 4) {
        unsigned char b[32]; unsigned r2=0;
        if (readBytes("#KEY", 4, b, &r2) == KERN_SUCCESS && r2 == 0) {
            unsigned count = b[0] | (b[1]<<8) | (b[2]<<16) | (b[3]<<24);
            printf("keyCount=%u\n", count);
            int printed = 0;
            for (unsigned i = 0; i < count && i < 4000; i++) {
                SMCKeyData in, out; memset(&in,0,sizeof in); memset(&out,0,sizeof out);
                in.data8 = 8; in.data32 = i;
                if (smcCall(&in, &out) != KERN_SUCCESS || out.result != 0) continue;
                char k[5]; k[0]=(char)(out.key>>24); k[1]=(char)(out.key>>16); k[2]=(char)(out.key>>8); k[3]=(char)(out.key); k[4]=0;
                int printable = 1;
                for (int j=0;j<4;j++){ unsigned char c=(unsigned char)k[j]; if(c<0x20||c>0x7e) printable=0; }
                if (!printable) continue;
                if (strncmp(k,"BCLM",4)==0 || strncmp(k,"CH",2)==0 || strncmp(k,"AC",2)==0 || strncmp(k,"B0",2)==0 ||
                    strncmp(k,"BS",2)==0 || strncmp(k,"TB",2)==0 || strncmp(k,"TC",2)==0 || strncmp(k,"#",1)==0) {
                    unsigned s2=0,t2=0,r3=0; unsigned char a2=0; char ts[5]="";
                    kern_return_t k2 = keyInfo(k, &s2, &t2, &a2, &r3);
                    typeStr(t2, ts);
                    printf("%-4s type=%-4s size=%u attrs=0x%02x kr=0x%08x res=0x%02x\n", k, ts, s2, a2, k2, r3);
                    printed++;
                }
            }
            printf("matched=%d\n", printed);
        }
    }
    /* decode some values */
    struct { const char *k; const char *label; } vals[] = {{"TB0T","battery_temp_C"},{"TB1T","battery_temp2_C"},{"TB2T","battery_temp3_C"},
        {"B0AC","instant_amperage_mA"},{"B0AV","instant_voltage_mV"},{"B0FC","full_charge_cap_mAh"},{"B0RM","remaining_cap_mAh"},{"B0TE","?"}};
    for (int i=0;i<8;i++){
        unsigned s3=0,t3=0,r4=0; unsigned char a3=0; char ts2[5]="";
        if (keyInfo(vals[i].k,&s3,&t3,&a3,&r4)!=KERN_SUCCESS || r4!=0 || s3==0) continue;
        unsigned char b[32]; unsigned r5=0;
        if (readBytes(vals[i].k, s3, b, &r5)!=KERN_SUCCESS || r5!=0) continue;
        if (strcmp(ts2,"flt")==0 && s3==4) { float f; memcpy(&f,b,4); printf("%-4s %s = %.2f\n", vals[i].k, vals[i].label, f); }
        else if (s3==2) { int v=b[0]|(b[1]<<8); if(v>32767)v-=65536; printf("%-4s %s = %d\n", vals[i].k, vals[i].label, v); }
        else { printf("%-4s %s =", vals[i].k, vals[i].label); for(unsigned j=0;j<s3;j++) printf(" %02x", b[j]); printf("\n"); }
    }
    /* write privilege test on a harmless writable key? use unknown key to see error path */
    unsigned char test[4] = {0,0,0,0}; unsigned wr=0;
    kern_return_t wk = writeBytes("CHWA", test, 1, &wr);
    printf("write CHWA(size1) kr=0x%08x res=0x%02x\n", wk, wr);
    return 0;
}
