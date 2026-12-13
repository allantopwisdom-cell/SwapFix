/*
 * swapfix_logic.h — SwapFix 纯逻辑层（0.9.0 适配版）
 *
 * 0.9.0 的核心变化：补丁项不再只依赖「kernel base + 硬编码偏移」，
 * 而是支持三种寻址方式，按可信度顺序回退：
 *
 *   1) symbol : 用 kallsyms 把符号名解析成内核地址（跨机型/跨小版本都成立）
 *   2) anchor : 用两个可特征扫描的锚点（config 块 / freezer-ratio 块）+
 *               文档记录的同块内相对偏移，推出其余变量地址
 *   3) offset : 直接 base + 已知偏移（仅限已验证过的机型/系统组合）
 *
 * 任何一项都拿不到地址时，该项跳过而不是乱写。
 */
#ifndef SWAPFIX_LOGIC_H
#define SWAPFIX_LOGIC_H

#include <stdint.h>
#include <stddef.h>

/* ---- 容量常量 ---- */
#define SF_SWAPFILE_MB      128
#define SF_MIN_GB           0.625
#define SF_MAX_GB           4.0
#define SF_DEFAULT_GB       2.0

/* ---- jetsam band ---- */
#define SF_BAND_PROTECT     95
#define SF_BAND_FOREGROUND  100
#define SF_BAND_BASELINE    20
#define SF_BAND_COOLDOWN    15

enum { SF_ACT_NONE = 0, SF_ACT_PROTECT, SF_ACT_BASELINE };

double   sf_clamp_gb(double gb);
unsigned sf_files_for_gb(double gb);

/* 三种寻址锚点 */
typedef enum {
    SF_ANCHOR_CONFIG = 0,   /* vm_num_swap_files_config 所在块 */
    SF_ANCHOR_FREEZE = 1,   /* memorystatus_freeze_private_shared_pages_ratio 所在块 */
    SF_ANCHOR_ABS    = 2,   /* 只认 base + off，不做锚点推算 */
    SF_ANCHOR_COUNT
} sf_anchor;

typedef struct {
    const char *name;      /* 变量名（日志/状态输出用） */
    const char *symbol;    /* kallsyms 符号名；用 '|' 分隔备选名 */
    int64_t     off;       /* 0.7.1 基准：相对 kernel base 的偏移 */
    sf_anchor   anchor;    /* 该变量相对哪个锚点定位 */
    int64_t     rel;       /* 相对锚点的偏移 */
    uint8_t     width;     /* 4 = kwrite32, 8 = kwrite64 */
    uint64_t    lo, hi;    /* 写前校验区间；hi==0 表示不设界 */
    uint64_t    value;     /* 固定写入值 */
    int         dynamic;   /* 1 = 写入值由运行时参数决定 */
} sf_patch;

const sf_patch *sf_patches(size_t *count);
const char *sf_anchor_name(sf_anchor a);
uint64_t sf_patch_value(size_t i, unsigned files, int swap_all);
int sf_patch_sane(size_t i, uint64_t current);
int sf_base_ok(uint64_t base);
int sf_band_action(uint32_t cur_band, int is_protected, int is_frozen, int is_foreground);

#endif /* SWAPFIX_LOGIC_H */