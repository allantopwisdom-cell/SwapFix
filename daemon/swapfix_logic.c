/*
 * swapfix_logic.c — SwapFix 纯逻辑实现（0.9.0）
 * 只依赖 libc，可在 macOS / Linux 主机直接编译测试。
 */
#include "swapfix_logic.h"
#include <math.h>

double sf_clamp_gb(double gb)
{
    if (!(gb >= SF_MIN_GB) || gb > SF_MAX_GB) return SF_DEFAULT_GB;
    return gb;
}

unsigned sf_files_for_gb(double gb)
{
    double g = sf_clamp_gb(gb);
    return (unsigned)llround(g * 8.0);   /* 128MB/文件 => GB*8 */
}

/*
 * 补丁表。rel 全部来自 docs/参数与内核修改说明.md 已记录的相对地址：
 *
 *   config 块：A = config，A+0x90 hiwater，A+0x98 reclaim_threshold，A+0xa0 reclam_min
 *   freezer 块：R = ratio，R-0x10 min_processes，R+0x238 max_candidate_band
 *   swap_all = R + (0x34149c8-0x33b97a8)，freezer 其余项再相对 swap_all 偏移
 *
 * 注意：跨大版本时「块内相对偏移」也可能变，所以每项写入前仍要做区间校验，
 * 校验通过才算命中；校验失败只跳过该项。
 */
static const sf_patch k_patches[] = {
    /* 0  config */
    { "vm_num_swap_files_config", "vm_num_swap_files_config",
      0x33d7180, SF_ANCHOR_CONFIG, 0,
      4, 1, 64, 0, 1 },

    /* 1  reclaim threshold：A + 0x98 */
    { "swapfile_reclaim_threshold_segs",
      "swapfile_reclaim_threshold_segs|vm_swapfile_reclaim_threshold_segs",
      0x33d7210 + 8, SF_ANCHOR_CONFIG, 0x98,
      8, 0, 0, 0xffffffffffffffffULL, 0 },

    /* 2  reclaim minimum：A + 0xa0 */
    { "swapfile_reclam_minimum_segs",
      "swapfile_reclam_minimum_segs|vm_swapfile_reclam_minimum_segs",
      0x33d7210 + 16, SF_ANCHOR_CONFIG, 0xa0,
      8, 0, 0, 0xffffffffffffffffULL, 0 },

    /* 3  swap_all_apps：R + (swapall-ratio) */
    { "memorystatus_swap_all_apps", "memorystatus_swap_all_apps",
      0x34149c8, SF_ANCHOR_FREEZE, (0x34149c8 - 0x33b97a8),
      4, 0, 1, 0, 1 },

    /* 4  freeze_pages_max */
    { "memorystatus_freeze_pages_max", "memorystatus_freeze_pages_max",
      0x34149c8 - 0x13c, SF_ANCHOR_FREEZE, (0x34149c8 - 0x33b97a8) - 0x13c,
      4, 1, 0x7fffffff, 0x7fffffff, 0 },

    /* 5  freeze budget（内核会重算，写它只为对齐作者行为） */
    { "memorystatus_freeze_budget_pages_remaining", "memorystatus_freeze_budget_pages_remaining",
      0x34149c8 - 0x138, SF_ANCHOR_FREEZE, (0x34149c8 - 0x33b97a8) - 0x138,
      4, 0, 0, 0xffffffffULL, 0 },

    /* 6  demotions daily */
    { "memorystatus_max_freeze_demotions_daily", "memorystatus_max_freeze_demotions_daily",
      0x34149c8 - 0x12c, SF_ANCHOR_FREEZE, (0x34149c8 - 0x33b97a8) - 0x12c,
      4, 0, 256, 4, 0 },

    /* 7  freeze_pages_min */
    { "memorystatus_freeze_pages_min", "memorystatus_freeze_pages_min",
      0x34149c8 + 0xe8, SF_ANCHOR_FREEZE, (0x34149c8 - 0x33b97a8) + 0xe8,
      4, 0, 0x10000, 64, 0 },

    /* 8  freeze_processes_max */
    { "memorystatus_freeze_processes_max", "memorystatus_freeze_processes_max",
      0x34149c8 + 0xf4, SF_ANCHOR_FREEZE, (0x34149c8 - 0x33b97a8) + 0xf4,
      4, 0, 1024, 32, 0 },

    /* 9  private_shared_pages_ratio（锚点自身） */
    { "memorystatus_freeze_private_shared_pages_ratio",
      "memorystatus_freeze_private_shared_pages_ratio",
      0x33b97a8, SF_ANCHOR_FREEZE, 0,
      4, 0, 16, 0, 0 },

    /* 10 max_candidate_band：R + 0x238 */
    { "memorystatus_freeze_max_candidate_band", "memorystatus_freeze_max_candidate_band",
      0x33b99e0, SF_ANCHOR_FREEZE, 0x238,
      4, 0, 100, 40, 0 },

    /* 11 min_processes：R - 0x10 */
    { "memorystatus_freeze_min_processes",
      "memorystatus_freeze_min_processes|memorystatus_freeze_suspended_threshold",
      0x33b9798, SF_ANCHOR_FREEZE, -0x10,
      4, 0, 64, 0, 0 },
};

const sf_patch *sf_patches(size_t *count)
{
    if (count) *count = sizeof(k_patches) / sizeof(k_patches[0]);
    return k_patches;
}

const char *sf_anchor_name(sf_anchor a)
{
    switch (a) {
        case SF_ANCHOR_CONFIG: return "config";
        case SF_ANCHOR_FREEZE: return "freeze";
        case SF_ANCHOR_ABS:    return "abs";
        default:               return "?";
    }
}

uint64_t sf_patch_value(size_t i, unsigned files, int swap_all)
{
    size_t n = 0;
    const sf_patch *t = sf_patches(&n);
    if (i >= n) return 0;
    if (i == 0) return files;
    if (i == 3) return swap_all ? 1 : 0;
    return t[i].value;
}

int sf_patch_sane(size_t i, uint64_t current)
{
    size_t n = 0;
    const sf_patch *t = sf_patches(&n);
    if (i >= n) return 0;
    if (t[i].hi == 0) return 1;
    return (current >= t[i].lo && current <= t[i].hi) ? 1 : 0;
}

int sf_base_ok(uint64_t base)
{
    if (!base) return 0;
    if (base & 0xfffULL) return 0;
    if (base < 0xfffffff000000000ULL) return 0;
    return 1;
}

int sf_band_action(uint32_t cur_band, int is_protected, int is_frozen, int is_foreground)
{
    if (is_foreground) return SF_ACT_NONE;
    if (is_protected) {
        if (cur_band == SF_BAND_PROTECT) return SF_ACT_NONE;
        return SF_ACT_PROTECT;
    }
    if (is_frozen) return SF_ACT_NONE;
    if (cur_band < SF_BAND_BASELINE || cur_band == SF_BAND_PROTECT) return SF_ACT_BASELINE;
    return SF_ACT_NONE;
}