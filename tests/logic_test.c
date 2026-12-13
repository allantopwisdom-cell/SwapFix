/*
 * logic_test.c — swapfix_logic 单元测试（主机可跑）
 * 构建：gcc -std=c11 -Wall -Wextra -I../daemon logic_test.c ../daemon/swapfix_logic.c -lm -o logic_test
 */
#include <stdio.h>
#include <string.h>
#include "swapfix_logic.h"

static int g_fail = 0, g_pass = 0;
#define CHECK(cond, fmt, ...) do { \
    if (cond) { g_pass++; } else { g_fail++; printf("  FAIL: " fmt "\n", ##__VA_ARGS__); } \
} while (0)

#define CONFIG_BASE 0x33d7180LL
#define FREEZE_BASE 0x33b97a8LL

int main(void)
{
    size_t n = 0;
    const sf_patch *t = sf_patches(&n);

    printf("== 1. 容量换算 ==\n");
    CHECK(sf_files_for_gb(2.0) == 16, "2GB -> %u", sf_files_for_gb(2.0));
    CHECK(sf_files_for_gb(1.0) == 8,  "1GB -> %u", sf_files_for_gb(1.0));
    CHECK(sf_files_for_gb(0.625) == 5, "0.625GB -> %u", sf_files_for_gb(0.625));
    CHECK(sf_files_for_gb(4.0) == 32, "4GB -> %u", sf_files_for_gb(4.0));
    CHECK(sf_files_for_gb(0.1) == 16, "越界回落 2GB");
    CHECK(sf_clamp_gb(3.0) == 3.0, "3GB 不裁剪");

    printf("== 2. 补丁表完整性 ==\n");
    CHECK(n == 12, "补丁项数 %zu（应为 12）", n);
    int dup = 0, badw = 0, badname = 0, badsym = 0;
    for (size_t i = 0; i < n; i++) {
        if (!t[i].name || !t[i].name[0]) badname++;
        if (!t[i].symbol || !t[i].symbol[0]) badsym++;
        if (t[i].width != 4 && t[i].width != 8) badw++;
        for (size_t j = i + 1; j < n; j++) if (t[i].off == t[j].off) dup++;
    }
    CHECK(!dup, "重复偏移 %d 处", dup);
    CHECK(!badw, "非法位宽 %d 处", badw);
    CHECK(!badname, "空变量名 %d 处", badname);
    CHECK(!badsym, "空符号名 %d 处（symbol 模式会失效）", badsym);

    printf("== 3. 锚点与相对偏移自洽（防手抄错位）==\n");
    int badanchor = 0;
    for (size_t i = 0; i < n; i++) {
        int64_t want = 0;
        if (t[i].anchor == SF_ANCHOR_CONFIG) want = t[i].off - CONFIG_BASE;
        else if (t[i].anchor == SF_ANCHOR_FREEZE) want = t[i].off - FREEZE_BASE;
        else continue;
        if (want != t[i].rel) {
            badanchor++;
            printf("  错位：%s anchor=%s rel=0x%llx 应为 0x%llx\n", t[i].name,
                   sf_anchor_name(t[i].anchor), (long long)t[i].rel, (long long)want);
        }
    }
    CHECK(!badanchor, "%d 项的 rel 与 off 不一致", badanchor);
    CHECK(t[1].rel == 0x98, "reclaim rel");
    CHECK(t[2].rel == 0xa0, "reclam_min rel");
    CHECK(t[3].rel == (FREEZE_BASE ? 0x5b220 : 0), "swap_all rel");
    CHECK(t[10].rel == 0x238, "candidate_band rel");
    CHECK(t[11].rel == -0x10, "min_processes rel");

    printf("== 4. 锚点名 ==\n");
    CHECK(!strcmp(sf_anchor_name(SF_ANCHOR_CONFIG), "config"), "config");
    CHECK(!strcmp(sf_anchor_name(SF_ANCHOR_FREEZE), "freeze"), "freeze");
    CHECK(!strcmp(sf_anchor_name(SF_ANCHOR_ABS), "abs"), "abs");

    printf("== 5. 写入值 ==\n");
    CHECK(sf_patch_value(0, 16, 1) == 16, "files 写入值");
    CHECK(sf_patch_value(3, 16, 1) == 1, "swap_all=1");
    CHECK(sf_patch_value(3, 16, 0) == 0, "swap_all=0");
    CHECK(sf_patch_value(1, 16, 1) == 0xffffffffffffffffULL, "reclaim=MAX");
    CHECK(sf_patch_value(11, 16, 1) == 0, "min_processes=0");

    printf("== 6. 写前校验（防 panic）==\n");
    CHECK(sf_patch_sane(0, 5) == 1, "config 原值 5 合理");
    CHECK(sf_patch_sane(0, 0) == 0, "config 读回 0 可疑");
    CHECK(sf_patch_sane(0, 1000) == 0, "config 读回 1000 可疑");
    CHECK(sf_patch_sane(3, 1) == 1, "swap_all 原值 1 合理");
    CHECK(sf_patch_sane(3, 2) == 0, "swap_all 读回 2 可疑");
    CHECK(sf_patch_sane(5, 0xdeadbeef) == 1, "动态变量不设界");
    CHECK(sf_patch_sane(9, 2) == 1, "ratio 原值 2 合理");
    CHECK(sf_patch_sane(9, 77) == 0, "ratio 读回 77 可疑");
    CHECK(sf_patch_sane(99, 0) == 0, "越界索引");

    printf("== 7. kernel base 合法性 ==\n");
    CHECK(sf_base_ok(0) == 0, "base=0 拒");
    CHECK(sf_base_ok(0xfffffff007004000ULL) == 1, "正常 base");
    CHECK(sf_base_ok(0xfffffff007004123ULL) == 0, "未页对齐 拒");
    CHECK(sf_base_ok(0x1000) == 0, "低地址 拒");

    printf("== 8. band 决策 ==\n");
    CHECK(sf_band_action(95, 1, 0, 0) == SF_ACT_NONE, "保护且已 95");
    CHECK(sf_band_action(40, 1, 0, 0) == SF_ACT_PROTECT, "保护 抬 95");
    CHECK(sf_band_action(100, 1, 0, 1) == SF_ACT_NONE, "前台不动");
    CHECK(sf_band_action(20, 0, 1, 0) == SF_ACT_NONE, "已冻结不处理");
    CHECK(sf_band_action(0, 0, 0, 0) == SF_ACT_BASELINE, "0 档抬回 20");
    CHECK(sf_band_action(30, 0, 0, 0) == SF_ACT_NONE, "30 档保留");
    CHECK(sf_band_action(40, 0, 0, 0) == SF_ACT_NONE, "40 档保留");
    CHECK(sf_band_action(95, 0, 0, 0) == SF_ACT_BASELINE, "未保护的 95 压回 20");

    printf("\n结果：%d 通过 / %d 失败\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
