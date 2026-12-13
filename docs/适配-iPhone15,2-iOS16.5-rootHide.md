# 适配说明：iPhone 14 Pro Max（iPhone15,2）/ iOS 16.5 / rootHide Dopamine

对应版本：SwapFix **0.9.0**

## 0. 一句话

0.9.0 把「内核偏移」从编译期常量改成了**运行期解析**：
先问 kallsyms 要符号地址，再用两个可扫描的锚点特征定位，最后才退回已知偏移；
每项写入前都读回校验。所以这次换机型不需要先知道你内核里那 12 个变量的绝对地址——
它自己找，找不到就跳过并且转只读，不会把机器写崩。

## 1. 你这台和原作者设备的差异

| 项 | 原作者设备 | 你这台 | 后果 |
|---|---|---|---|
| 机型 / SoC | iPhone14,6（SE3） | **iPhone15,2（14 Pro Max）** | 内核数据段布局不同，12 个绝对偏移**全部失效** |
| 系统 | 16.1.1 / `20B101` | **16.5 / `20F66`** | 同上；部分 `memorystatus_*` 变量可能已改名或合并 |
| 越狱 | Dopamine rootless | **rootHide** | jbroot 是随机隐藏目录，`/var/jb` 未必存在；daemon 启动路径必须按真实 jbroot 改写 |
| 架构 | arm64e | arm64e | 编译目标不用改 |

## 2. 三个失效点与对应改法

### 2.1 偏移失效 → 三级寻址（核心改动）

```
每次启动按可信度回退：

  ① symbol  kallsyms_lookup_name("vm_num_swap_files_config") → 直接拿地址
             （跨机型、跨小版本都成立，rootHide 上是否导出取决于越狱版本）

  ② profile /var/mobile/Library/Preferences/swapfix.profile.json
             上一次验证过的 config_off / freeze_off，直接 base + off（秒级，无扫描）

  ③ anchor  两个「多值相关」特征扫描：
               config 块：A+0x00∈[1,64] 且 A+0x90==256 且 A+0x98==870 且 A+0xa0==665
               freezer 块：R∈[0,16] 且 R-0x10∈[0,64] 且 R+0x238∈{20,30,40}
             命中后按块内相对偏移推出其余变量（swap_all、freeze_pages_max 等）

  ④ offset  0.7.1 的原始偏移，仅作最后兜底

  任何一项都不写前先 kread 回读，值落在文档记录的区间外 → 跳过该项，并计入可疑计数。
```

同一个 config 块里各变量的相对偏移（0.9.0 直接从 0.7.1 文档搬过来，并用单测锁死）：

```
A      = vm_num_swap_files_config
A+0x90 = vm_swapfile_hiwater_segs         （只读参照，不写）
A+0x98 = swapfile_reclaim_threshold_segs
A+0xa0 = swapfile_reclam_minimum_segs

R      = memorystatus_freeze_private_shared_pages_ratio
R-0x10 = memorystatus_freeze_min_processes
R+0x238= memorystatus_freeze_max_candidate_band
R+0x5b220 = memorystatus_swap_all_apps
            ├ -0x13c freeze_pages_max
            ├ -0x138 freeze_budget_pages_remaining
            ├ -0x12c max_freeze_demotions_daily
            ├ +0xe8  freeze_pages_min
            └ +0xf4  freeze_processes_max
```

### 2.2 rootHide 路径语义 → 数据路径全部绝对化

0.7.1/0.8.1 把 `/var/mobile/...` 拼在 jbroot 后面（`jbroot + "/var/mobile/..."`）。
rootless 上 `/var/jb/var → /var` 是符号链接，能歪打正着；**rootHide 的 jbroot 里未必有 `var` 这一层**，
拼出来的路径根本不存在，表现就是「设置改了，daemon 读不到」。

0.9.0 规则：

| 类别 | 路径 |
|---|---|
| 偏好 / 备份 / 日志 / 状态 / profile / 注销标记 | 一律绝对 `/var/mobile/...` |
| libjailbreak、`killall` 等可执行文件 | 走 jbroot（`JB_ROOT_PATH` 环境变量 → `CFFIXED_USER_HOME` → glob `.jbroot-*` → `/var/jb` 四级探测） |

### 2.3 安装路径 → postinst 按真实 jbroot 改写

`packaging/LaunchDaemons/com.gavin.swapfixd.plist` 里的 `ProgramArguments` 只是占位，
`postinst` 会这样改写：

```sh
plutil -replace ProgramArguments.0 -string "$JBROOT/usr/local/bin/swapfixd.native" "$PLIST"
```

这样 rootHide（随机 jbroot）与 rootless（`/var/jb`）都能正常起服务。

## 3. 构建与安装

```sh
unzip SwapFix-0.9.0-*.zip && cd swapfix-0.9.0
sh tests/run_all.sh          # 主机侧四项自检
./build.sh                   # macOS：编译 + ldid 签名 + layout + deb
# 产物：build/com.gavin.swapfix_0.9.0_iphoneos-arm64.deb
```

装（任选一种）：

```sh
scp build/com.gavin.swapfix_0.9.0_iphoneos-arm64.deb root@iphone:/var/mobile/
ssh root@iphone 'dpkg -i /var/mobile/com.gavin.swapfix_0.9.0_iphoneos-arm64.deb'
```

或在设备上用 Sileo/Filza 装本地 deb。

## 4. 首启验证（三步，按顺序看）

**① 服务是否在跑**

```sh
launchctl print system/com.gavin.swapfixd | grep -E "state|pid|program"
```

**② 日志里关键五行**

```sh
tail -30 /var/mobile/Library/Logs/swapfixd.log
```

期望形态：

```
原语：kread=1 kreadbuf=1 kwrite=1 kallsyms=1
地址解析：可用 12/12 项
（或）锚点命中：config=0xfffffff00a1d7180 freeze=0xfffffff009fb97a8
apply gb=2 files=16 swap_all=1 改写=12 跳过=0 失败=0
```

**③ 状态 JSON / 设置里的「运行状态」页**

```sh
plutil -p /var/mobile/Library/Preferences/swapfix.status.json
```

重点看三个字段：`"mode"`（symbol/anchor/offset）、`"patch_mode"`（active/readonly）、
`"resolve"` 里每一项的 `ok` 与 `addr`。

## 5. 结果分支怎么处理

| 日志/状态 | 含义 | 下一步 |
|---|---|---|
| `mode = symbol`，可用 12/12 | kallsyms 直接命中，最理想 | 无需干预；profile 已自动固化 |
| `mode = anchor`，可用 ≥ 10 | 特征扫描命中你的内核 | 无需干预；建议备份 profile |
| 可用 6–9 | 部分变量在 16.5 上改名/合并 | 状态页看哪些 ✗，对应项不写，功能降级（例如 freezer 调节失效但 swap 扩容仍生效） |
| 可用 < 6 或 `锚点扫描未得到唯一命中` | 窗口内没有可辨识特征 | 见下两条 |

**C1：放宽扫描窗口后重扫**

```c
/* daemon/swapfixd.m */
#define SF_SCAN_LO   0x2f00000ULL   /* 默认从 base + 47MB 起 */
#define SF_SCAN_HI   0x3e00000ULL   /* 扫到 base + 62MB */
```

16.5 的内核数据段如果整体后移，把 `LO/HI` 各加 0x1000000 重编即可；
代价是每次启动多扫约 15MB 内核只读快照（分块 256KB，实际几秒）。

**C2：直接算死偏移（最省事、最稳）**

把你这台机器的 kernelcache（`/System/Library/Caches/com.apple.kernelcaches/kernelcache`
或 IPSW 里的 `kernelcache.release.iPhone15,2`）发我，我离线把 12 个符号的偏移算出来，
写进 `swapfix.profile.json`，然后 `locate_enable` 关掉——启动零扫描、零风险。

## 6. 固化 profile（推荐做完）

`/var/mobile/Library/Preferences/swapfix.profile.json`：

```json
{
  "config_off": 526532032,
  "freeze_off": 520271144,
  "machine": "iPhone15,2",
  "osversion": "20F66",
  "source": "anchor",
  "version": "0.9.0",
  "ts": 1750000000
}
```

从状态 JSON 反推（设备上没 jq 就用 Python）：

```sh
python3 - <<'EOF'
import json
s = json.load(open('/var/mobile/Library/Preferences/swapfix.status.json'))
base = s['base']
get = lambda n: next(r['addr'] for r in s['resolve'] if r['name'] == n)
p = {'config_off': get('vm_num_swap_files_config') - base,
     'freeze_off': get('memorystatus_freeze_private_shared_pages_ratio') - base,
     'machine': 'iPhone15,2', 'source': s['mode'], 'version': s['version']}
json.dump(p, open('/var/mobile/Library/Preferences/swapfix.profile.json', 'w'))
print(p)
EOF
```

固化后把「允许运行时扫描内核」关掉（设置 → SwapFix → 内核定位），
下次开机直接走 profile，不扫内存。

## 7. rootHide 专属清单

- daemon 二进制落在 jbroot 内：`<jbroot>/usr/local/bin/swapfixd.native`（build.sh 已按此组装）
- LaunchDaemon 的 `ProgramArguments` 必须写真实 jbroot（postinst 已自动改写）
- 偏好/备份/日志/状态一律 `/var/mobile` 绝对路径（0.9.0 已改）
- 注销用 `<jbroot>/usr/bin/killall -9 SpringBoard`，找不到再退回 `/usr/bin/killall`
- 装完 `killall -9 cfprefsd`（postinst 已做），否则设置面板的写入要等落盘
- `launchctl bootstrap` 报 `Input/output error` 时，先 `bootout` 再 `bootstrap`（脚本已按这个顺序）

## 8. 回滚

```sh
dpkg -r com.gavin.swapfix
rm -f /var/mobile/Library/Preferences/swapfix.{profile,status}.json /var/mobile/swapfix.backup.json
# 所有内核改动都是运行时的，重启即恢复原值
```

swap 文件回收要等重启；把容量调小后重启才会真正删掉已建的 swapfile。

## 9. 风险与边界（照旧，但要知道）

- **4GB 档写放大**明显高于 2GB；14 Pro Max 的 NAND 寿命按你自己使用强度算
- 保护档 95 只抬高 jetsam 优先级，**per-App footprint 上限仍在**，超大 App 照样可能被杀
- 缩容需重启，扩容即时生效
- 扫描窗口固定 15MB：换更大的系统版本可能要按 C1 调整
- 定位失败时 daemon 转只读，只上报状态、不写内核（这是保护，不是故障）

## 10. 我这边没有验证的部分（必须真机确认）

| 项 | 原因 | 你那边怎么确认 |
|---|---|---|
| `20F66` 的 12 个绝对偏移 | 需要你这台机器的 kernelcache | 看日志「地址解析：可用 n/12」与状态页 |
| rootHide 下 `killall SpringBoard` 的实际权限 | 取决于越狱版本授权 | 点一次注销，看日志有没有「收到注销请求」且桌面重启 |
| arm64e 链接结果 | 本环境只有 clang 语法检查，没有 iPhoneOS SDK | `./build.sh` 能出 deb 即链接通过 |
| kallsyms 是否导出 | 各越狱版本不同 | 日志「原语：… kallsyms=1」 |

---

**给我 kernelcache，我就能把这 12 个偏移直接钉死**，这比任何运行时扫描都稳。
在此之前，0.9.0 的自定位 + 写前校验是你能安全上手的最短路径。