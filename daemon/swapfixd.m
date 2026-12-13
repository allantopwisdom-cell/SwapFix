/*
 * swapfixd.m — SwapFix 原生守护进程 0.9.0（iPhone14 Pro Max / iOS 16.5 / rootHide 适配版）
 *
 * 0.9.0 相对 0.8.1 的关键改动：
 *   1) 地址解析三级回退：kallsyms 符号 → 两个可特征扫描的锚点 → 已知偏移。
 *      换机型/换小版本时，硬编码偏移失配不再等于「整机失效」。
 *   2) 数据路径全部改为绝对 /var/mobile/...，只有「可执行文件/库」才走 jbroot。
 *      rootHide 的 jbroot 里未必有 var 符号链接，前缀拼接会把偏好写到不存在的位置。
 *   3) 定位结果会落到 swapfix.profile.json，下次开机直接复用，省掉重复扫描。
 *   4) 状态 JSON 里带上每一项的地址、寻址模式、校验结果，方便远程排障。
 *   5) 机型门槛改为白名单：iPhone14,6/20B101（原作者）与 iPhone15,2/20F*（本次适配目标）。
 */

#import <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <dlfcn.h>
#include <sys/utsname.h>
#include <sys/sysctl.h>
#include <sys/stat.h>
#include <pthread.h>
#include <glob.h>
#include <signal.h>
#include <unistd.h>
#include <time.h>
#include <spawn.h>
#include <errno.h>
#include <string.h>

#include "swapfix_logic.h"
#include "swapfix_locate.h"

extern char **environ;
extern int proc_pidpath(int pid, void *buffer, uint32_t buffersize);
extern int memorystatus_control(uint32_t command, int32_t pid, uint32_t flags, void *buffer, size_t buffersize);

#define SF_VERSION "0.9.0"

#define MS_CMD_GET_PRIORITY_LIST 1
#define MS_CMD_SET_PRIORITY      2
#define MS_STATE_FROZEN          0x02
#define MS_STATE_FOREGROUND      0x40

#define SF_MAX_PATCH 12

struct ms_props { int32_t pid; uint32_t priority; uint64_t user_data; };
struct ms_entry {
    int32_t  pid;
    uint32_t priority;
    uint64_t user_data;
    uint32_t limit;
    uint32_t state;
};

typedef int      (*jb_init_t)(void);
typedef uint32_t (*kread32_t)(uint64_t);
typedef uint64_t (*kread64_t)(uint64_t);
typedef int      (*kreadbuf_t)(uint64_t, void *, size_t);
typedef int      (*kwrite32_t)(uint64_t, uint32_t);
typedef int      (*kwrite64_t)(uint64_t, uint64_t);
typedef uint64_t (*ksym_t)(const char *);

static jb_init_t  p_jb_init;
static kread32_t  p_kread32;
static kread64_t  p_kread64;
static kreadbuf_t p_kreadbuf;
static kwrite32_t p_kwrite32;
static kwrite64_t p_kwrite64;
static ksym_t     p_ksym;            /* kallsyms 解析（可选，rootHide 上未必导出） */

static uint64_t gBase = 0;
static NSString *gJbroot;
static NSString *gLogPath, *gStatusPath, *gRespringMark;
static NSString *gBackupPath, *gStablePath, *gProfilePath;
static volatile int gRun = 1;
static volatile int gPatchAbort = 0;
static pthread_mutex_t gKmLock = PTHREAD_MUTEX_INITIALIZER;
static NSString *const kDomain = @"com.gavin.swapfix";

/* 寻址结果 */
enum { SF_MODE_NONE = 0, SF_MODE_OFFSET = 1, SF_MODE_ANCHOR = 2, SF_MODE_SYMBOL = 3 };

typedef struct {
    uint64_t addr[SF_MAX_PATCH];
    int      ok[SF_MAX_PATCH];
    int      mode[SF_MAX_PATCH];
    uint64_t anchor_config, anchor_freeze;
    int      anchor_config_ok, anchor_freeze_ok;
    int      best_mode;              /* 全表最高可信度 */
} sf_resolve;

static NSString *mode_name(int m)
{
    switch (m) {
        case SF_MODE_SYMBOL: return @"symbol";
        case SF_MODE_ANCHOR: return @"anchor";
        case SF_MODE_OFFSET: return @"offset";
        default:             return @"none";
    }
}

#pragma mark - 路径（数据一律绝对路径，rootHide 也能命中）

static void init_paths(void)
{
    const char *env = getenv("JB_ROOT_PATH");
    if (env && env[0]) gJbroot = [NSString stringWithUTF8String:env];

    if (!gJbroot) {
        const char *h = getenv("CFFIXED_USER_HOME");
        if (h) {
            NSString *home = [NSString stringWithUTF8String:h];
            NSRange r = [home rangeOfString:@"/var/root"];
            if (r.location != NSNotFound) gJbroot = [home substringToIndex:r.location];
        }
    }
    if (!gJbroot) {
        glob_t gl;
        if (glob("/var/containers/Bundle/Application/.jbroot-*", 0, NULL, &gl) == 0 && gl.gl_pathc > 0)
            gJbroot = [NSString stringWithUTF8String:gl.gl_pathv[0]];
        globfree(&gl);
    }
    if (!gJbroot) gJbroot = @"/var/jb";

    /* 数据路径：rootless / rootHide 下都是这个绝对路径，不要拼 jbroot */
    gBackupPath   = @"/var/mobile/swapfix.backup.json";
    gLogPath      = @"/var/mobile/Library/Logs/swapfixd.log";
    gStatusPath   = @"/var/mobile/Library/Preferences/swapfix.status.json";
    gProfilePath  = @"/var/mobile/Library/Preferences/swapfix.profile.json";
    gRespringMark = @"/var/mobile/swapfix.respring";

    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *c in @[@"/rootfs/private/var/mobile/Containers/Shared/AppGroup/swapfix.backup.json",
                          @"/private/var/mobile/Containers/Shared/AppGroup/swapfix.backup.json"]) {
        BOOL isDir = NO;
        NSString *dir = [c stringByDeletingLastPathComponent];
        if ([fm fileExistsAtPath:dir isDirectory:&isDir] && isDir) { gStablePath = c; break; }
    }
}

static void logmsg(NSString *fmt, ...)
{
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    time_t t = time(NULL);
    struct tm tmv; localtime_r(&t, &tmv);
    fprintf(stderr, "[%02d:%02d:%02d] %s\n", tmv.tm_hour, tmv.tm_min, tmv.tm_sec, [s UTF8String]);
}

#pragma mark - 内核读写（串行化）

static uint32_t km_read32(uint64_t a)
{
    if (!a || !p_kread32) return 0;
    pthread_mutex_lock(&gKmLock);
    uint32_t v = p_kread32(a);
    pthread_mutex_unlock(&gKmLock);
    return v;
}

static uint64_t km_read64(uint64_t a)
{
    if (!a || !p_kread64) return 0;
    pthread_mutex_lock(&gKmLock);
    uint64_t v = p_kread64(a);
    pthread_mutex_unlock(&gKmLock);
    return v;
}

static int km_readbuf(uint64_t a, void *buf, size_t len)
{
    if (!a || !buf || !len) return -1;
    pthread_mutex_lock(&gKmLock);
    int r = -1;
    if (p_kreadbuf) {
        r = p_kreadbuf(a, buf, len);
    } else if (p_kread64) {
        uint64_t *p = (uint64_t *)buf;
        size_t n = len / 8;
        for (size_t i = 0; i < n; i++) p[i] = p_kread64(a + i * 8);
        r = 0;
    }
    pthread_mutex_unlock(&gKmLock);
    return r;
}

static int km_write32(uint64_t a, uint32_t v)
{
    if (!a || !p_kwrite32) return -1;
    pthread_mutex_lock(&gKmLock);
    int r = p_kwrite32(a, v);
    pthread_mutex_unlock(&gKmLock);
    return r;
}

static int km_write64(uint64_t a, uint64_t v)
{
    if (!a || !p_kwrite64) return -1;
    pthread_mutex_lock(&gKmLock);
    int r = p_kwrite64(a, v);
    pthread_mutex_unlock(&gKmLock);
    return r;
}

#pragma mark - 载入 libjailbreak

static void *dlopen_jailbreak(void)
{
    NSMutableArray *cands = [NSMutableArray arrayWithObjects:
                             @"/var/jb/basebin/libjailbreak.dylib",
                             @"/var/jb/usr/lib/libjailbreak.dylib",
                             @"/basebin/libjailbreak.dylib",
                             @"libjailbreak.dylib", nil];
    if (gJbroot) {
        [cands insertObject:[gJbroot stringByAppendingString:@"/basebin/libjailbreak.dylib"] atIndex:0];
        [cands insertObject:[gJbroot stringByAppendingString:@"/usr/lib/libjailbreak.dylib"] atIndex:1];
    }

    void *h = NULL;
    for (NSString *p in cands) {
        h = dlopen([p UTF8String], RTLD_NOW);
        if (h) { logmsg(@"libjailbreak 来自 %@", p); return h; }
    }

    glob_t gl;
    if (glob("/var/containers/Bundle/Application/.jbroot-*/basebin/libjailbreak.dylib",
             0, NULL, &gl) == 0) {
        for (size_t i = 0; i < gl.gl_pathc && !h; i++) {
            h = dlopen(gl.gl_pathv[i], RTLD_LAZY);
            if (h) logmsg(@"libjailbreak 来自 %s", gl.gl_pathv[i]);
        }
    }
    globfree(&gl);
    return h;
}

static BOOL load_jailbreak(void)
{
    void *h = dlopen_jailbreak();
    if (!h) { logmsg(@"libjailbreak 加载失败：%s", dlerror()); return NO; }

    p_jb_init  = (jb_init_t)dlsym(h, "jbclient_initialize_primitives");
    p_kread32  = (kread32_t)dlsym(h, "kread32");
    p_kread64  = (kread64_t)dlsym(h, "kread64");
    p_kreadbuf = (kreadbuf_t)dlsym(h, "kreadbuf");
    p_kwrite32 = (kwrite32_t)dlsym(h, "kwrite32");
    p_kwrite64 = (kwrite64_t)dlsym(h, "kwrite64");
    uint64_t *si = (uint64_t *)dlsym(h, "gSystemInfo");

    /* kallsyms 解析器：不同越狱/版本导出名不一样，逐个试 */
    const char *symNames[] = { "kallsyms_lookup_name", "jbclient_kallsyms_lookup_name",
                               "ksym_lookup_name", "kernel_symbol_by_name" };
    for (size_t i = 0; i < sizeof(symNames)/sizeof(symNames[0]) && !p_ksym; i++)
        p_ksym = (ksym_t)dlsym(h, symNames[i]);
    logmsg(@"原语：kread=%d kreadbuf=%d kwrite=%d kallsyms=%d",
           p_kread32 && p_kread64, p_kreadbuf != NULL,
           p_kwrite32 && p_kwrite64, p_ksym != NULL);

    if (!p_jb_init || !p_kread32 || !p_kread64 || !p_kwrite32 || !p_kwrite64 || !si) {
        logmsg(@"libjailbreak 符号缺失（该版本导出接口不一致）");
        return NO;
    }
    if (p_jb_init() != 0) { logmsg(@"jbclient 初始化失败"); return NO; }

    uint64_t slide = si[0], sbase = si[1], base = si[2];
    if (!base) base = sbase + slide;
    if (!sf_base_ok(base)) { logmsg(@"kernel base 不合理：0x%llx", base); return NO; }
    gBase = base;
    return YES;
}

#pragma mark - 机型门槛

static BOOL device_supported(char *os_out, size_t os_len)
{
    struct utsname u;
    if (uname(&u) != 0) return NO;
    sysctlbyname("kern.osversion", os_out, &os_len, NULL, 0);
    logmsg(@"设备 %s / %s", u.machine, os_out);

    if (strcmp(u.machine, "iPhone14,6") == 0 && strcmp(os_out, "20B101") == 0) return YES;  /* 原作者 */
    if (strcmp(u.machine, "iPhone15,2") == 0 && strncmp(os_out, "20F", 3) == 0) return YES;  /* 本次适配 */

    if (getenv("SWAPFIX_ALLOW_UNSUPPORTED")) {
        logmsg(@"机型未在清单内，按 SWAPFIX_ALLOW_UNSUPPORTED 继续（写前校验仍生效）");
        return YES;
    }
    logmsg(@"机型/系统不在已验证清单，转只读模式");
    return NO;
}

static void sysctl_set_int(NSString *name, int v)
{
    int x = v, back = 0;
    size_t sz = sizeof(back);
    if (sysctlbyname([name UTF8String], NULL, NULL, &x, sizeof(x)) != 0) {
        logmsg(@"sysctl 写失败 %@ errno=%d", name, errno);
        return;
    }
    if (sysctlbyname([name UTF8String], &back, &sz, NULL, 0) == 0 && back != v)
        logmsg(@"sysctl 回读不符 %@ 期望 %d 实得 %d", name, v, back);
}

#pragma mark - 偏好

static id pref_mobile(NSString *key)
{
    CFPropertyListRef v = CFPreferencesCopyValue((__bridge CFStringRef)key,
                                                 (__bridge CFStringRef)kDomain,
                                                 CFSTR("mobile"), kCFPreferencesAnyHost);
    return v ? CFBridgingRelease(v) : nil;
}

static void pref_mobile_set(NSString *key, id value)
{
    CFPreferencesSetValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value,
                          (__bridge CFStringRef)kDomain, CFSTR("mobile"),
                          kCFPreferencesAnyHost);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
}

static NSDictionary *read_json(NSString *path)
{
    NSData *d = [NSData dataWithContentsOfFile:path];
    if (!d) return nil;
    id b = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
    return [b isKindOfClass:[NSDictionary class]] ? b : nil;
}

static NSDictionary *load_prefs(void)
{
    NSMutableDictionary *m = [NSMutableDictionary dictionary];
    for (NSString *k in @[@"protect_bids", @"swap_gb", @"protect_mode", @"swap_all_apps",
                          @"locate_enable"]) {
        id v = pref_mobile(k);
        if (v) m[k] = v;
    }
    if (!m.count) {
        NSDictionary *f = [NSDictionary dictionaryWithContentsOfFile:
                           @"/var/mobile/Library/Preferences/com.gavin.swapfix.plist"];
        if (f) [m addEntriesFromDictionary:f];
    }
    if (!m[@"protect_bids"] || !m[@"swap_gb"] || !m[@"protect_mode"]) {
        NSDictionary *b = read_json(gBackupPath) ?: (gStablePath ? read_json(gStablePath) : nil);
        for (NSString *k in @[@"protect_bids", @"swap_gb", @"protect_mode", @"swap_all_apps"])
            if (!m[k] && b[k]) m[k] = b[k];
    }
    if (![m[@"protect_bids"] isKindOfClass:[NSArray class]]) m[@"protect_bids"] = @[];
    if (![m[@"swap_gb"] isKindOfClass:[NSString class]]) m[@"swap_gb"] = @"2";
    if (![m[@"protect_mode"] isKindOfClass:[NSString class]]) m[@"protect_mode"] = @"hybrid";
    if (!m[@"swap_all_apps"]) m[@"swap_all_apps"] = @YES;
    return m;
}

static void write_backup(NSDictionary *p)
{
    NSData *data = [NSJSONSerialization dataWithJSONObject:
                    @{@"protect_bids": p[@"protect_bids"] ?: @[],
                      @"protect_mode": p[@"protect_mode"] ?: @"hybrid",
                      @"swap_gb": p[@"swap_gb"] ?: @"2",
                      @"swap_all_apps": p[@"swap_all_apps"] ?: @YES}
                                                   options:0 error:nil];
    if (!data) return;
    [data writeToFile:gBackupPath atomically:YES];
    if (gStablePath) [data writeToFile:gStablePath atomically:YES];
}

#pragma mark - 地址解析

/* 从 "a|b|c" 里逐个试符号名 */
static uint64_t ksym_any(const char *symbols)
{
    if (!p_ksym || !symbols) return 0;
    NSString *s = [NSString stringWithUTF8String:symbols];
    for (NSString *name in [s componentsSeparatedByString:@"|"]) {
        if (!name.length) continue;
        uint64_t a = p_ksym([name UTF8String]);
        if (a) return a;
    }
    return 0;
}

static void resolve_by_symbol(sf_resolve *r)
{
    size_t n = 0;
    const sf_patch *t = sf_patches(&n);
    for (size_t i = 0; i < n && i < SF_MAX_PATCH; i++) {
        uint64_t a = ksym_any(t[i].symbol);
        if (a) { r->addr[i] = a; r->ok[i] = 1; r->mode[i] = SF_MODE_SYMBOL; }
    }
}

/*
 * 扫描窗口：kernel base + [0x2f00000, 0x3e00000)。
 * 0.7.1 基准偏移落在 0x33b97a8 / 0x33d7180 / 0x34149c8，16.5 同构内核的数据段仍在此邻域。
 * 分块读 + 0x248 重叠，避免特征跨块断开。
 */
#define SF_SCAN_LO   0x2f00000ULL
#define SF_SCAN_HI   0x3e00000ULL
#define SF_SCAN_CHUNK (256 * 1024)
#define SF_SCAN_OVERLAP 0x248

static BOOL locate_anchors(uint64_t *cfg, uint64_t *fz)
{
    if (gBase + SF_SCAN_HI <= gBase) return NO;
    uint8_t *buf = malloc(SF_SCAN_CHUNK);
    if (!buf) return NO;

    sf_locate_result best_cfg, best_fz;
    memset(&best_cfg, 0, sizeof(best_cfg));
    memset(&best_fz, 0, sizeof(best_fz));

    uint64_t addr = gBase + SF_SCAN_LO;
    const uint64_t end = gBase + SF_SCAN_HI;
    int zero_streak = 0;

    while (addr < end && gRun) {
        @autoreleasepool {
            size_t len = SF_SCAN_CHUNK;
            if (addr + len > end) len = (size_t)(end - addr);
            memset(buf, 0, len);
            int rc = km_readbuf(addr, buf, len);
            if (rc != 0) {
                logmsg(@"定位读取失败 @0x%llx rc=%d，跳过该块", addr, rc);
            } else {
                /* 连续全零块通常意味着越界映射，连出 3 块就停，别把整段遍历变成赌命 */
                int all_zero = 1;
                for (size_t i = 0; i + 16 < len && all_zero; i += 4096)
                    if (buf[i] || buf[i + 8] || buf[i + 16]) all_zero = 0;
                zero_streak = all_zero ? zero_streak + 1 : 0;

                sf_locate_result c, f;
                if (sf_scan_swap_config(buf, len, addr, &c) == 0 && c.count &&
                    (!best_cfg.count || c.items[0].score > best_cfg.items[0].score))
                    best_cfg = c;
                if (sf_scan_freeze_ratio(buf, len, addr, &f) == 0 && f.count &&
                    (!best_fz.count || f.items[0].score > best_fz.items[0].score))
                    best_fz = f;

                if (zero_streak >= 3) {
                    logmsg(@"连续 3 块全零，停止扫描 @0x%llx", addr);
                    break;
                }
            }
            addr += (SF_SCAN_CHUNK - SF_SCAN_OVERLAP);
        }
    }

    free(buf);
    BOOL got = NO;
    if (best_cfg.count && !best_cfg.ambiguous) { *cfg = best_cfg.items[0].addr; got = YES; }
    if (best_fz.count && !best_fz.ambiguous) { *fz = best_fz.items[0].addr; got = YES; }
    if (!got) logmsg(@"锚点扫描未得到唯一命中（config=%d freeze=%d）",
                     best_cfg.count, best_fz.count);
    return got;
}

static void resolve_by_anchor(sf_resolve *r, uint64_t cfg, uint64_t fz)
{
    size_t n = 0;
    const sf_patch *t = sf_patches(&n);
    uint64_t anchors[SF_ANCHOR_COUNT];
    int anchor_ok[SF_ANCHOR_COUNT];
    memset(anchors, 0, sizeof(anchors));
    memset(anchor_ok, 0, sizeof(anchor_ok));
    if (cfg) { anchors[SF_ANCHOR_CONFIG] = cfg; anchor_ok[SF_ANCHOR_CONFIG] = 1; }
    if (fz)  { anchors[SF_ANCHOR_FREEZE] = fz;  anchor_ok[SF_ANCHOR_FREEZE] = 1; }

    for (size_t i = 0; i < n && i < SF_MAX_PATCH; i++) {
        if (r->ok[i]) continue;
        sf_anchor a = t[i].anchor;
        if (a >= SF_ANCHOR_COUNT || !anchor_ok[a]) continue;
        r->addr[i] = anchors[a] + (uint64_t)t[i].rel;
        r->ok[i] = 1;
        r->mode[i] = SF_MODE_ANCHOR;
    }
    r->anchor_config = cfg; r->anchor_freeze = fz;
    r->anchor_config_ok = anchor_ok[SF_ANCHOR_CONFIG];
    r->anchor_freeze_ok = anchor_ok[SF_ANCHOR_FREEZE];
}

static void resolve_by_profile(sf_resolve *r, uint64_t cfg_off, uint64_t fz_off)
{
    if (!cfg_off && !fz_off) return;
    resolve_by_anchor(r, cfg_off ? gBase + cfg_off : 0, fz_off ? gBase + fz_off : 0);
    /* 前面按锚点写入的，信任级别降一档，标记为 profile */
    size_t n = 0;
    sf_patches(&n);
    for (size_t i = 0; i < n && i < SF_MAX_PATCH; i++)
        if (r->ok[i] && r->mode[i] == SF_MODE_ANCHOR) r->mode[i] = SF_MODE_OFFSET;
}

static void resolve_by_offset(sf_resolve *r)
{
    size_t n = 0;
    const sf_patch *t = sf_patches(&n);
    for (size_t i = 0; i < n && i < SF_MAX_PATCH; i++) {
        if (r->ok[i]) continue;
        r->addr[i] = gBase + (uint64_t)t[i].off;
        r->ok[i] = 1;
        r->mode[i] = SF_MODE_OFFSET;
    }
}

/* 逐项读回校验；不合格的标记为不可用。返回可用项数量 */
static int verify_resolved(sf_resolve *r, int verbose)
{
    size_t n = 0;
    const sf_patch *t = sf_patches(&n);
    int good = 0;
    for (size_t i = 0; i < n && i < SF_MAX_PATCH; i++) {
        if (!r->ok[i]) continue;
        uint64_t cur = (t[i].width == 4) ? (uint64_t)km_read32(r->addr[i]) : km_read64(r->addr[i]);
        if (!sf_patch_sane(i, cur)) {
            if (verbose) logmsg(@"校验不通过 %s @0x%llx 读回 0x%llx（区间 0x%llx-0x%llx）",
                                t[i].name, r->addr[i], cur, t[i].lo, t[i].hi);
            r->ok[i] = 0;
            continue;
        }
        good++;
    }
    return good;
}

static void resolve_all(sf_resolve *r, NSDictionary *prefs)
{
    size_t n = 0;
    sf_patches(&n);
    memset(r, 0, sizeof(*r));

    /* 1) 符号 */
    resolve_by_symbol(r);

    /* 2) 上次定位结果 */
    NSDictionary *profile = read_json(gProfilePath);
    uint64_t cfg_off = [profile[@"config_off"] unsignedLongLongValue];
    uint64_t fz_off  = [profile[@"freeze_off"] unsignedLongLongValue];
    if (cfg_off || fz_off) {
        resolve_by_profile(r, cfg_off, fz_off);
        logmsg(@"套用 profile：config_off=0x%llx freeze_off=0x%llx", cfg_off, fz_off);
    }

    /* 3) 运行时扫描（偏慢，只在前面不够用时做） */
    int have = 0;
    for (size_t i = 0; i < n; i++) if (r->ok[i]) have++;
    BOOL allow = prefs[@"locate_enable"] ? [prefs[@"locate_enable"] boolValue] : YES;
    if (allow && !getenv("SWAPFIX_NO_LOCATE") && have < (int)n) {
        logmsg(@"已解析 %d/%zu 项，开始锚点扫描（约 15MB 内核只读快照）", have, n);
        uint64_t cfg = 0, fz = 0;
        if (locate_anchors(&cfg, &fz)) {
            resolve_by_anchor(r, cfg, fz);
            logmsg(@"锚点命中：config=0x%llx freeze=0x%llx", cfg, fz);
        }
    }

    /* 4) 兜底偏移（只对已验证机型组合有意义，靠写前校验兜底） */
    have = 0;
    for (size_t i = 0; i < n; i++) if (r->ok[i]) have++;
    if (have < (int)n) resolve_by_offset(r);

    /* 统一校验 */
    int good = verify_resolved(r, 1);
    logmsg(@"地址解析：可用 %d/%zu 项", good, n);

    /* 符号模式拿到的地址就是最权威的锚点，直接换算成「相对 base 偏移」存进 profile，
       下次开机走 profile 分支，连扫描都省了 */
    if (r->ok[0] && r->mode[0] == SF_MODE_SYMBOL) {
        r->anchor_config = r->addr[0]; r->anchor_config_ok = 1;
    }
    if (r->ok[9] && r->mode[9] == SF_MODE_SYMBOL) {
        r->anchor_freeze = r->addr[9]; r->anchor_freeze_ok = 1;
    }

    /* 最高可信度 */
    int best = SF_MODE_NONE;
    for (size_t i = 0; i < n; i++) if (r->ok[i] && r->mode[i] > best) best = r->mode[i];
    r->best_mode = best;

    /* 锚点有效期写入 profile，下次开机省掉扫描 */
    if (r->anchor_config_ok || r->anchor_freeze_ok) {
        NSData *d = [NSJSONSerialization dataWithJSONObject:
                     @{@"config_off": @(r->anchor_config_ok ? (r->anchor_config - gBase) : 0ULL),
                       @"freeze_off": @(r->anchor_freeze_ok ? (r->anchor_freeze - gBase) : 0ULL),
                       @"ts": @((long)time(NULL)),
                       @"source": mode_name(r->best_mode),
                       @"version": @SF_VERSION}
                                                   options:0 error:nil];
        if (d) [d writeToFile:gProfilePath atomically:YES];
    }
}

#pragma mark - 打补丁

static void apply_sysctls(void)
{
    sysctl_set_int(@"kern.memorystatus_apps_idle_delay_time", 0);
    sysctl_set_int(@"kern.memorystatus_sysprocs_idle_delay_time", 0);
    sysctl_set_int(@"kern.wq_max_threads", 1024);
    sysctl_set_int(@"kern.maxvnodes", 20000);
}

static void apply_kernel(sf_resolve *r, NSDictionary *p)
{
    if (gPatchAbort) return;

    int swapAll = [p[@"swap_all_apps"] boolValue] ? 1 : 0;
    unsigned files = sf_files_for_gb([p[@"swap_gb"] doubleValue]);
    size_t n = 0;
    const sf_patch *t = sf_patches(&n);

    int changed = 0, skipped = 0, failed = 0;
    for (size_t i = 0; i < n && i < SF_MAX_PATCH; i++) {
        if (!r->ok[i]) { skipped++; continue; }
        uint64_t val = sf_patch_value(i, files, swapAll);
        uint64_t cur = (t[i].width == 4) ? (uint64_t)km_read32(r->addr[i]) : km_read64(r->addr[i]);
        if (!sf_patch_sane(i, cur)) { r->ok[i] = 0; skipped++; continue; }
        if (cur == val) continue;

        int rc = (t[i].width == 4) ? km_write32(r->addr[i], (uint32_t)val)
                                   : km_write64(r->addr[i], val);
        if (rc != 0) { failed++; logmsg(@"写入失败 %s @0x%llx err=%d", t[i].name, r->addr[i], rc); }
        else changed++;
    }

    if (changed || failed)
        logmsg(@"apply gb=%.3g files=%u swap_all=%d 改写=%d 跳过=%d 失败=%d",
               [p[@"swap_gb"] doubleValue], files, swapAll, changed, skipped, failed);

    if (!r->ok[0] && !r->ok[3] && !r->ok[1] && !changed) {
        gPatchAbort = 1;
        logmsg(@"关键项全部无法定位，转只读模式");
    }
}

#pragma mark - 进程档位

static NSString *bundle_id_for_pid(int pid)
{
    char path[4096] = {0};
    if (proc_pidpath(pid, path, sizeof(path)) <= 0) return nil;
    NSString *s = [NSString stringWithUTF8String:path];
    NSRange r = [s rangeOfString:@".app/"];
    if (r.location == NSNotFound) return nil;
    NSString *app = [s substringToIndex:r.location + 4];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
                          [app stringByAppendingPathComponent:@"Info.plist"]];
    NSString *bid = info[@"CFBundleIdentifier"];
    return [bid isKindOfClass:[NSString class]] ? bid : nil;
}

static void set_band(int pid, uint32_t band)
{
    struct ms_props pr = { pid, band, 0 };
    int rc = memorystatus_control(MS_CMD_SET_PRIORITY, pid, 0, &pr, sizeof(pr));
    if (rc != 0) logmsg(@"set_band pid=%d band=%u 失败 errno=%d", pid, band, errno);
}

#pragma mark - 状态

static NSArray *resolve_snapshot(sf_resolve *r)
{
    size_t n = 0;
    const sf_patch *t = sf_patches(&n);
    NSMutableArray *a = [NSMutableArray array];
    for (size_t i = 0; i < n && i < SF_MAX_PATCH; i++) {
        [a addObject:@{@"name": @(t[i].name),
                       @"addr": @(r->addr[i]),
                       @"ok": @(r->ok[i]),
                       @"mode": mode_name(r->mode[i])}];
    }
    return a;
}

static void write_status(NSDictionary *p, NSArray *running, sf_resolve *r)
{
    NSMutableDictionary *byBid = [NSMutableDictionary dictionary];
    for (NSDictionary *x in running) if (x[@"bid"]) byBid[x[@"bid"]] = x;

    NSMutableArray *prot = [NSMutableArray array];
    for (NSString *b in p[@"protect_bids"]) {
        NSDictionary *x = byBid[b];
        [prot addObject:x ?: @{@"bid": b, @"name": b, @"running": @NO,
                               @"band": @0, @"frozen": @NO}];
    }

    struct { uint64_t total, avail, used; uint32_t pagesize; int32_t encrypted; } u;
    memset(&u, 0, sizeof(u)); size_t sz = sizeof(u);
    sysctlbyname("vm.swapusage", &u, &sz, NULL, 0);
    int fc = 0; sz = sizeof(fc);
    sysctlbyname("kern.memorystatus_freeze_count", &fc, &sz, NULL, 0);

    NSData *d = [NSJSONSerialization dataWithJSONObject:
                 @{@"ts": @((long)time(NULL)),
                   @"version": @SF_VERSION,
                   @"mode": mode_name(r && r->best_mode ? r->best_mode : SF_MODE_NONE),
                   @"patch_mode": gPatchAbort ? @"readonly" : @"active",
                   @"base": @(gBase),
                   @"swap": @{@"total_mb": @((double)u.total / 1048576.0),
                              @"used_mb": @((double)u.used / 1048576.0)},
                   @"freeze_count": @(fc),
                   @"protected": prot,
                   @"running": running,
                   @"resolve": resolve_snapshot(r)}
                                              options:0 error:nil];
    if (d) [d writeToFile:gStatusPath atomically:YES];
}

#pragma mark - 注销

static void handle_respring_request(NSDictionary *p)
{
    static double last_handled = 0;
    NSString *req = nil;

    (void)p;
    id v = pref_mobile(@"respring_request");
    if ([v isKindOfClass:[NSString class]] && [(NSString *)v length]) req = v;
    if (!req) {
        NSDictionary *f = [NSDictionary dictionaryWithContentsOfFile:
                           @"/var/mobile/Library/Preferences/com.gavin.swapfix.plist"];
        id fv = f[@"respring_request"];
        if ([fv isKindOfClass:[NSString class]] && [(NSString *)fv length]) req = fv;
    }
    if (!req && [[NSFileManager defaultManager] fileExistsAtPath:gRespringMark]) req = @"file";
    if (!req) return;

    double now = [[NSDate date] timeIntervalSince1970];
    if (last_handled && now - last_handled < 60) return;
    if ([req doubleValue] > 0 && [req doubleValue] < now - 300) {
        pref_mobile_set(@"respring_request", @"0");
        [[NSFileManager defaultManager] removeItemAtPath:gRespringMark error:nil];
        return;
    }

    last_handled = now;
    logmsg(@"收到注销请求 %@", req);
    pref_mobile_set(@"respring_request", @"0");
    [[NSFileManager defaultManager] removeItemAtPath:gRespringMark error:nil];

    NSString *killall = [gJbroot stringByAppendingString:@"/usr/bin/killall"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:killall]) killall = @"/usr/bin/killall";
    pid_t pid = 0;
    char *argv[] = { (char *)[killall UTF8String], "-9", "SpringBoard", NULL };
    int rc = posix_spawn(&pid, [killall UTF8String], NULL, NULL, argv, environ);
    if (rc != 0) logmsg(@"posix_spawn killall 失败 rc=%d", rc);
}

#pragma mark - 保护循环

static void *protect_loop(void *arg)
{
    sf_resolve *rs = (sf_resolve *)arg;
    uint8_t *buf = malloc(65536);
    time_t last_status = 0, cache_born = time(NULL);
    NSMutableDictionary *cooldown = [NSMutableDictionary dictionary];
    NSMutableDictionary *bidCache = [NSMutableDictionary dictionary];

    while (gRun) {
        @autoreleasepool {
            NSDictionary *p = load_prefs();
            NSSet *pset = [NSSet setWithArray:p[@"protect_bids"]];
            NSMutableArray *running = [NSMutableArray array];
            time_t now = time(NULL);

            if (now - cache_born >= 30) {
                [bidCache removeAllObjects];
                [cooldown removeAllObjects];
                cache_born = now;
            }

            if (buf) {
                int n = memorystatus_control(MS_CMD_GET_PRIORITY_LIST, 0, 0, buf, 65536);
                for (int i = 0; buf && i + (int)sizeof(struct ms_entry) <= n; i += sizeof(struct ms_entry)) {
                    struct ms_entry *e = (struct ms_entry *)(buf + i);
                    if (e->pid <= 0) continue;
                    int fg     = (e->state & MS_STATE_FOREGROUND) ? 1 : 0;
                    int frozen = (e->state & MS_STATE_FROZEN) ? 1 : 0;

                    NSString *pkey = [NSString stringWithFormat:@"%d", e->pid];
                    NSString *bid = bidCache[pkey];
                    if (!bid) { bid = bundle_id_for_pid(e->pid); if (bid) bidCache[pkey] = bid; }
                    if (!bid) continue;

                    char pbuf[4096] = {0};
                    NSString *name = bid;
                    if (proc_pidpath(e->pid, pbuf, sizeof(pbuf)) > 0) {
                        NSString *ap = [NSString stringWithUTF8String:pbuf];
                        NSRange r = [ap rangeOfString:@".app/"];
                        if (r.location != NSNotFound)
                            name = [[[ap substringToIndex:r.location + 4] lastPathComponent]
                                    stringByDeletingPathExtension];
                    }
                    [running addObject:@{@"bid": bid, @"name": name, @"pid": @(e->pid),
                                         @"band": @(e->priority), @"frozen": @(frozen),
                                         @"running": @YES}];

                    int act = sf_band_action(e->priority, [pset containsObject:bid] ? 1 : 0,
                                             frozen, fg);
                    if (act == SF_ACT_PROTECT) {
                        set_band(e->pid, SF_BAND_PROTECT);
                        logmsg(@"pid=%d %u->%d %@", e->pid, e->priority, SF_BAND_PROTECT, bid);
                    } else if (act == SF_ACT_BASELINE) {
                        double last = [cooldown[pkey] doubleValue];
                        if (!last || (double)now - last > SF_BAND_COOLDOWN) {
                            set_band(e->pid, SF_BAND_BASELINE);
                            cooldown[pkey] = @((double)now);
                            logmsg(@"pid=%d %u->%d %@", e->pid, e->priority, SF_BAND_BASELINE, bid);
                        }
                    }
                }
            }

            if (now - last_status >= 5) { last_status = now; write_status(p, running, rs); }
        }
        sleep(2);
    }

    free(buf);
    return NULL;
}

#pragma mark - 主循环

static void on_term(int sig) { (void)sig; gRun = 0; }

int main(int argc, char **argv)
{
    @autoreleasepool {
        (void)argc; (void)argv;
        signal(SIGTERM, on_term);
        signal(SIGINT, on_term);

        init_paths();
        logmsg(@"swapfixd %@ 启动（适配 iPhone15,2 / 16.x / rootHide），jbroot=%s",
               @SF_VERSION, [gJbroot UTF8String]);

        char osv[64] = {0};
        BOOL patchable = device_supported(osv, sizeof(osv) - 1);

        BOOL jb = NO;
        for (int i = 0; i < 30 && !jb; i++) {
            jb = load_jailbreak();
            if (!jb) sleep(2);
        }
        if (!jb) { logmsg(@"60 秒内拿不到内核读写原语，退出"); return 1; }
        if (!patchable) gPatchAbort = 1;

        NSDictionary *p = load_prefs();
        logmsg(@"偏好 swap_gb=%@ bids=%lu swap_all=%@",
               p[@"swap_gb"], (unsigned long)[p[@"protect_bids"] count], p[@"swap_all_apps"]);
        write_backup(p);

        static sf_resolve rs;
        resolve_all(&rs, p);

        /* profile 里补上设备信息，便于多设备区分 */
        NSDictionary *prof = read_json(gProfilePath);
        if (prof) {
            NSMutableDictionary *m = [prof mutableCopy];
            m[@"device"] = @"current";
            struct utsname u; uname(&u);
            m[@"machine"] = [NSString stringWithUTF8String:u.machine];
            m[@"osversion"] = [NSString stringWithUTF8String:osv];
            NSData *d = [NSJSONSerialization dataWithJSONObject:m options:0 error:nil];
            if (d) [d writeToFile:gProfilePath atomically:YES];
        }

        apply_kernel(&rs, p);
        apply_sysctls();

        pthread_t th;
        pthread_create(&th, NULL, protect_loop, &rs);

        NSDictionary *applied = p;
        time_t last_enforce = time(NULL);

        while (gRun) {
            @autoreleasepool {
                NSDictionary *np = load_prefs();
                if (![np isEqualToDictionary:applied]) {
                    logmsg(@"偏好已变更，重新应用");
                    applied = np;
                    write_backup(np);
                    apply_kernel(&rs, np);
                    apply_sysctls();
                }
                handle_respring_request(np);
                if (time(NULL) - last_enforce >= 30) {
                    last_enforce = time(NULL);
                    apply_kernel(&rs, applied);
                }
            }
            sleep(2);
        }
        logmsg(@"收到退出信号，收尾");
        pthread_join(th, NULL);
    }
    return 0;
}