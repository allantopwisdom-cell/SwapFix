/*
 * locate_test.c — 锚点扫描的合成数据测试（主机可跑）
 * 构建：gcc -std=c11 -Wall -Wextra -I../daemon locate_test.c ../daemon/swapfix_locate.c -o locate_test
 */
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include "swapfix_locate.h"

static int g_pass = 0, g_fail = 0;
#define CHECK(c, fmt, ...) do { if (c) g_pass++; else { g_fail++; printf("  FAIL: " fmt "\n", ##__VA_ARGS__); } } while (0)

static void put32(uint8_t *b, size_t o, uint32_t v)
{ b[o] = v & 0xff; b[o+1] = (v>>8)&0xff; b[o+2] = (v>>16)&0xff; b[o+3] = (v>>24)&0xff; }
static void put64(uint8_t *b, size_t o, uint64_t v)
{ for (int i = 0; i < 8; i++) b[o+i] = (uint8_t)((v >> (8*i)) & 0xff); }

static void plant_config(uint8_t *b, size_t a, uint32_t files)
{
    put32(b, a, files);
    put64(b, a + 0x90, 256);
    put64(b, a + 0x98, 870);
    put64(b, a + 0xa0, 665);
}
static void plant_freeze(uint8_t *b, size_t r, uint32_t ratio, uint32_t minp, uint32_t band)
{
    put32(b, r, ratio);
    put32(b, r - 0x10, minp);
    put32(b, r + 0x238, band);
}

int main(void)
{
    const size_t LEN = 1 << 20;
    static uint8_t buf[1 << 20];
    const uint64_t BASE = 0xfffffff007004000ULL;
    sf_locate_result r;

    printf("== 1. config 锚点：命中唯一候选 ==\n");
    memset(buf, 0, LEN);
    plant_config(buf, 0x12340, 5);
    put32(buf, 0x50000, 5);                 /* 诱饵：只有首字段 */
    put64(buf, 0x50000 + 0x90, 256);
    put64(buf, 0x50000 + 0x98, 999);        /* reclaim 不符 */
    sf_scan_swap_config(buf, LEN, BASE, &r);
    CHECK(r.count == 1, "候选数 %d（应为 1）", r.count);
    CHECK(r.items[0].addr == BASE + 0x12340, "命中地址 0x%llx（应为 0x%llx）",
          (unsigned long long)r.items[0].addr, (unsigned long long)(BASE + 0x12340));
    CHECK(r.ambiguous == 0, "无歧义");

    printf("== 2. config 锚点：已扩容机器（files=32）仍能命中 ==\n");
    memset(buf, 0, LEN);
    plant_config(buf, 0x20000, 32);
    sf_scan_swap_config(buf, LEN, BASE, &r);
    CHECK(r.count == 1 && r.items[0].addr == BASE + 0x20000, "命中 4GB 档");

    printf("== 3. config 锚点：双命中应标歧义 ==\n");
    memset(buf, 0, LEN);
    plant_config(buf, 0x40000, 5);
    plant_config(buf, 0x60000, 5);
    sf_scan_swap_config(buf, LEN, BASE, &r);
    CHECK(r.count == 2, "候选数 %d（应为 2）", r.count);
    CHECK(r.ambiguous == 1, "应标记 ambiguous");

    printf("== 4. freezer 锚点：命中唯一候选 ==\n");
    memset(buf, 0, LEN);
    plant_freeze(buf, 0x80000, 2, 4, 20);
    put32(buf, 0x90000, 2);                 /* 诱饵：band 不符 */
    put32(buf, 0x90000 - 0x10, 4);
    put32(buf, 0x90000 + 0x238, 60);
    sf_scan_freeze_ratio(buf, LEN, BASE, &r);
    CHECK(r.count == 1, "候选数 %d（应为 1）", r.count);
    CHECK(r.items[0].addr == BASE + 0x80000, "命中地址 0x%llx",
          (unsigned long long)r.items[0].addr);

    printf("== 5. freezer 锚点：band=40 变体也能命中 ==\n");
    memset(buf, 0, LEN);
    plant_freeze(buf, 0x10000, 0, 8, 40);
    sf_scan_freeze_ratio(buf, LEN, BASE, &r);
    CHECK(r.count == 1 && r.items[0].addr == BASE + 0x10000, "band=40 命中");

    printf("== 6. 边界：过短缓冲区 ==\n");
    CHECK(sf_scan_swap_config(buf, 64, BASE, &r) == -1, "过短应拒绝");
    CHECK(sf_scan_freeze_ratio(buf, 64, BASE, &r) == -1, "过短应拒绝");
    CHECK(sf_scan_swap_config(NULL, LEN, BASE, &r) == -1, "空指针应拒绝");

    printf("== 7. 空缓冲区：零候选 ==\n");
    memset(buf, 0, LEN);
    sf_scan_swap_config(buf, LEN, BASE, &r);
    sf_scan_freeze_ratio(buf, LEN, BASE, &r);
    CHECK(r.count == 0, "零候选");

    printf("\n结果：%d 通过 / %d 失败\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
