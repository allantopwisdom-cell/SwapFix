/*
 * swapfix_locate.h — 内核锚点特征扫描（纯函数，主机可测）
 *
 * 设计依据来自 docs/参数与内核修改说明.md 记录的原值：
 *
 *   A = vm_num_swap_files_config（默认 5，即 640MB / 128MB）
 *     A + 0x90  = vm_swapfile_hiwater_segs           默认 256
 *     A + 0x98  = swapfile_reclaim_threshold_segs    默认 870
 *     A + 0xa0  = swapfile_reclam_minimum_segs       默认 665
 *
 *   R = memorystatus_freeze_private_shared_pages_ratio（默认 2）
 *     R - 0x10  = memorystatus_freeze_min_processes         默认 4
 *     R + 0x238 = memorystatus_freeze_max_candidate_band    默认 20
 *
 * 扫描只做「多值相关」匹配，命中后仍需调用方按写前校验再确认一次，
 * 因此误命中最多导致「跳过写入」，不会把随机地址当变量写。
 */
#ifndef SWAPFIX_LOCATE_H
#define SWAPFIX_LOCATE_H

#include <stdint.h>
#include <stddef.h>

#define SF_LOCATE_MAX_CANDIDATES 16

typedef struct {
    uint64_t addr;   /* 变量地址（已加回快照基址） */
    int32_t  score;  /* 命中字段权重之和 */
} sf_candidate;

typedef struct {
    sf_candidate items[SF_LOCATE_MAX_CANDIDATES];
    int count;
    int ambiguous;   /* 1 = 同分候选多于 1 个，调用方应放弃写入 */
} sf_locate_result;

/* 扫描 config 锚点。buf 是 base_addr 开始的只读快照。返回 0 成功。 */
int sf_scan_swap_config(const uint8_t *buf, size_t len, uint64_t base_addr,
                        sf_locate_result *out);

/* 扫描 freezer-ratio 锚点。 */
int sf_scan_freeze_ratio(const uint8_t *buf, size_t len, uint64_t base_addr,
                         sf_locate_result *out);

#endif /* SWAPFIX_LOCATE_H */