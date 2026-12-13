/*
 * swapfix_locate.c — 内核锚点特征扫描（纯函数实现）
 * 只依赖 libc；主机上用合成缓冲区即可完整验证。
 */
#include "swapfix_locate.h"
#include <string.h>
#include <stdlib.h>

#define U64(b, o) ((uint64_t)(b)[(o)+0] | ((uint64_t)(b)[(o)+1] << 8) | \
                   ((uint64_t)(b)[(o)+2] << 16) | ((uint64_t)(b)[(o)+3] << 24) | \
                   ((uint64_t)(b)[(o)+4] << 32) | ((uint64_t)(b)[(o)+5] << 40) | \
                   ((uint64_t)(b)[(o)+6] << 48) | ((uint64_t)(b)[(o)+7] << 56))
#define U32(b, o) ((uint32_t)((b)[(o)+0] | ((uint32_t)(b)[(o)+1] << 8) | \
                   ((uint32_t)(b)[(o)+2] << 16) | ((uint32_t)(b)[(o)+3] << 24)))

static int cmp_candidate(const void *pa, const void *pb)
{
    const sf_candidate *a = (const sf_candidate *)pa, *b = (const sf_candidate *)pb;
    if (a->score != b->score) return (b->score - a->score);
    if (a->addr < b->addr) return -1;
    if (a->addr > b->addr) return 1;
    return 0;
}

static void finish(sf_locate_result *out, int n)
{
    out->count = n;
    out->ambiguous = (n > 1 && out->items[0].score == out->items[1].score) ? 1 : 0;
}

/* config 块：A 处 u32 文件数，A+0x90=256，A+0x98=870，A+0xa0=665 */
int sf_scan_swap_config(const uint8_t *buf, size_t len, uint64_t base_addr,
                        sf_locate_result *out)
{
    if (!buf || !out) return -1;
    memset(out, 0, sizeof(*out));
    const size_t need = 0xa0 + 8;
    if (len < need) return -1;

    int n = 0;
    for (size_t off = 0; off + need <= len; off += 8) {
        uint32_t files = U32(buf, off);
        if (files < 1 || files > 64) continue;          /* 5 = 640MB，32 = 4GB */
        if (U64(buf, off + 0x90) != 256) continue;      /* hiwater */
        if (U64(buf, off + 0x98) != 870) continue;      /* reclaim_threshold */
        if (U64(buf, off + 0xa0) != 665) continue;      /* reclam_minimum */

        if (n < SF_LOCATE_MAX_CANDIDATES) {
            out->items[n].addr = base_addr + off;
            /* 文件数为常见档位（5/8/16/24/32）时加权，便于多个候选中择一 */
            int score = 9;
            if (files == 5 || files == 8 || files == 16 || files == 24 || files == 32) score += 3;
            out->items[n].score = score;
            n++;
        }
    }
    qsort(out->items, (size_t)n, sizeof(out->items[0]), cmp_candidate);
    finish(out, n);
    return 0;
}

/* freezer 块：R 处 ratio，R-0x10 min_processes，R+0x238 max_candidate_band */
int sf_scan_freeze_ratio(const uint8_t *buf, size_t len, uint64_t base_addr,
                         sf_locate_result *out)
{
    if (!buf || !out) return -1;
    memset(out, 0, sizeof(*out));
    const size_t back = 0x10, fwd = 0x238 + 4;
    if (len < back + fwd + 8) return -1;

    int n = 0;
    for (size_t off = back; off + fwd <= len; off += 8) {
        uint32_t ratio = U32(buf, off);
        if (ratio > 16) continue;
        uint32_t minp = U32(buf, off - back);
        if (minp > 64) continue;
        uint32_t band = U32(buf, off + 0x238);
        if (band != 20 && band != 30 && band != 40) continue;

        if (n < SF_LOCATE_MAX_CANDIDATES) {
            int score = 6;
            if (ratio <= 3) score += 2;
            if (band == 20) score += 3;
            out->items[n].addr = base_addr + off;
            out->items[n].score = score;
            n++;
        }
    }
    qsort(out->items, (size_t)n, sizeof(out->items[0]), cmp_candidate);
    finish(out, n);
    return 0;
}