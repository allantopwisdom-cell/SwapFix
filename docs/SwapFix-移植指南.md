# SwapFix 移植指南（给别人的 AI）

这份文档用于把 SwapFix 从作者的 iPhone14,6 / iOS 16.1.1（20B101）
移植到其他 **Dopamine / rootHide / iOS 15–16** 设备。

核心原则：

1. 作者的包里的内核偏移只适用于 `iPhone14,6 + 20B101`；
2. 其他机型必须重新定位内核变量；
3. 先只读探测、用 sysctl 当前值校验，校验不过绝不写；
4. 写错内核地址会 panic/重启，必须一台一台验证。

---

# 一、先确认设备和越狱

在设备上（NewTerm 或 SSH）：

```sh
uname -m
sysctl -n kern.osversion
sysctl -n hw.machine
```

记录：

```
hw.machine = iPhone14,6
kern.osversion = 20B101
```

只有 Dopamine（rootHide）iOS 15–16 才适用；其他越狱不要直接套。

检查：

```sh
ls -l /var/jb/usr/lib/libjailbreak.dylib
ls -d /var/jb
```

没有 `libjailbreak` 就不要继续。

---

# 二、SSH 怎么弄

## 1. 设备端

Sileo 安装：

- `openssh`
- `preferenceloader`
- `ellekit`（如果 Dopamine 已自带就不用）

设置 root 密码：

```sh
passwd
```

查 IP：

```sh
ifconfig en0 | grep "inet "
```

热点直连时 iPhone 常见 IP 是 `172.20.10.1`。

## 2. 电脑端连接

```sh
ssh root@<设备IP>
```

第一次会提示 host key，输入 `yes`。

## 3. 加公钥（推荐）

电脑上：

```sh
cat ~/.ssh/id_ed25519.pub
```

设备上：

```sh
mkdir -p /var/root/.ssh
echo 'ssh-ed25519 AAAA...你的公钥...' >> /var/root/.ssh/authorized_keys
chmod 700 /var/root/.ssh
chmod 600 /var/root/.ssh/authorized_keys
```

之后可关闭密码登录：

```sh
# /etc/ssh/sshd_config
PasswordAuthentication no
PermitRootLogin prohibit-password
```

重启 sshd：

```sh
killall sshd
```

## 4. 重新越狱后

- host key 会变：电脑执行 `ssh-keygen -R <IP>`；
- `/var/root/.ssh/authorized_keys` 可能被清空，需要重新加；
- 设备 IP 可能变（热点/家里 Wi-Fi），重新查。

---

# 三、需要定位/修改的内核参数（别漏）

移植时必须逐项确认。作者的“目标值”如下，其他机型可按需调整。

| 参数 | sysctl 名 | 目标值 | 说明 |
|---|---|---|---|
| swap 文件数 | 无（`vm_num_swap_files_config`） | GB×8 | 640MB=5, 1GB=8, 2GB=16, 4GB=32 |
| reclaim 阈值 | 无（`swapfile_reclaim_threshold_segs`） | `UINT64_MAX` | 禁止 GC 删 swapfile |
| reclaim 最小值 | 无（`swapfile_reclam_minimum_segs`） | `UINT64_MAX` | 同上 |
| App swap | `kern.memorystatus_swap_all_apps` | 1 | iPad 式整 App 换出 |
| shared ratio | `kern.memorystatus_freeze_private_shared_pages_ratio` | 0 | 不因共享内存跳过冻结 |
| freezer 页上限 | `kern.memorystatus_freeze_pages_max` | `INT_MAX` | 单进程可冻页上限 |
| freezer 页下限 | `kern.memorystatus_freeze_pages_min` | 64 | 太小的进程不冻 |
| freezer 进程上限 | `kern.memorystatus_freeze_processes_max` | 32 | 最多同时冻 32 个 |
| 每日降级 | `kern.memorystatus_max_freeze_demotions_daily` | 4 | 解除冻结/降级上限 |
| 候选 band | `kern.memorystatus_freeze_max_candidate_band` | 40 | 20/30/40 档都可冻 |
| 最小挂起数 | `kern.memorystatus_freeze_min_processes` | 0 | 挂起数 > 冻结数就能冻 |
| App idle | `kern.memorystatus_apps_idle_delay_time` | 0 | 切后台立刻 idle |
| 系统进程 idle | `kern.memorystatus_sysprocs_idle_delay_time` | 0 | 同上 |
| workqueue 线程上限 | `kern.wq_max_threads` | 1024 | 内核异步工作线程上限 |
| vnode 上限 | `kern.maxvnodes` | 20000 | 文件/inode 缓存上限，按需增长 |
| 预算 | `kern.memorystatus_freeze_budget_pages_remaining` | 尽量大 | 会被内核重算，不能真正固定 |
| 页面目标 | `vm.vm_page_free_target` | 2000 | 默认值，建议不动 |
| ripe age | `vm.vm_ripe_target_age_in_secs` | 172800 | 默认值，建议不动 |

保护逻辑不写内核参数，靠：

```
保护 App -> band 95
其他 App -> 20/30/40
压力下 freezer -> 75
```

---

# 四、定位方法（AI 必须按这个顺序）

详细代码/结构见 `本文档`，这里给执行顺序。

## 1. 拿 kernel base

用 `libjailbreak`：

```python
lib = ctypes.CDLL("/var/jb/usr/lib/libjailbreak.dylib")
lib.jbclient_initialize_primitives()
si = addressof((c_char*128).in_dll(lib, "gSystemInfo"))
slide, sbase, base, vbase = unpack("<QQQQ", string_at(si, 32))
if base == 0:
    base = (sbase + slide) & 0xffffffffffffffff
```

所有 offset 存成 `addr - base`。

## 2. 有 sysctl 名字的参数

流程：

```
找 name 字符串
-> 找指向它的 qword（OID name 字段）
-> 解析 sysctl_oid
-> 读 arg1
-> 若 arg1 指向 tunable：q0 = kread64(arg1)
-> 用当前 sysctl 值校验 kread32(cand) == want
```

本机经验：

- `swap_all_apps`：实际变量 = `arg1`
- `ratio`：实际变量 = `q0`
- `cand_band`：实际变量 = `q0`
- `min_processes`：实际变量 = `q0`

**不要**默认所有参数都是 `arg1` 或 `q0`，必须用 sysctl 值验证。

## 3. 无 sysctl 名字的参数

### swap triple

扫 `__DATA/__DATA_CONST` 连续 3 个 uint64：

```
[256, 870, 665]
a 是 16..65536 的 2 的幂
b == 34*a/10
c == 26*a/10
```

### config

在 triple 附近（本机 -0x90，范围 ±0x2000）扫 `(config, files)`：

```
1 <= config <= 64
files == 当前磁盘 swapfile 数
files <= config
```

## 4. 有 kernelcache 时

从 IPSW 提取 kernelcache，找符号/字符串，算相对 base 的 offset；
按 `hw.machine + kern.osversion` 建表，这是最稳方案。

---

# 五、作者的已知偏移（仅参考，不能直接用）

iPhone14,6 / 20B101：

```
config          0x33d7180
triple          0x33d7210
swapall         0x34149c8
ratio           0x33b97a8
cand_band       0x33b99e0
min_processes   0x33b9798
```

freezer 相对 swapall：

```
pages_max   -0x13c
budget      -0x138
demotions   -0x12c
pages_min   +0xe8
proc_max    +0xf4
```

换机型必须重新定位，不能只改设备字符串。

---

# 六、代码里要改哪里

## 1. Python 版（如果保留）

`daemon/swapfix_lib.py`：

- `KNOWN` 字典：替换成自己的 offset；
- `_known_ok()`：把 `hw.machine/osversion` 改成目标设备；
- 设备不匹配时走动态扫描或拒绝写入。

## 2. 原生版

`daemon/native/swapfixd.m`：

- `apply_kernel()` 里的：
  - `0x33d7180`
  - `0x33d7210`
  - `0x34149c8`
  - `0x33b97a8`
  - `0x33b99e0`
  - `0x33b9798`
  - freezer 相对 swapall 的 `-0x13c / -0x138 / -0x12c / +0xe8 / +0xf4`
- `device_ok()` 里的 `iPhone14,6` / `20B101`；
- 如果 offset 不同，必须重新编译 + 签名。

## 3. rootHide 路径

原生 daemon 里用 `CFFIXED_USER_HOME` 推导 jbroot：

```
/var/containers/Bundle/Application/.jbroot-*/var/mobile/...
```

不要假设 `/var/mobile` 一定可写；rootHide 会做路径重定向。

## 4. 签名

原生二进制需要 entitlements：

```
platform-application
com.apple.private.security.no-container
com.apple.private.skip-library-validation
com.apple.private.security.storage.AppBundles
com.apple.private.security.storage.AppDataContainers
com.apple.private.security.no-sandbox
```

如果要逐 App 统计 swap，再加：

```
task_for_pid-allow
com.apple.system-task-ports
get-task-allow
```

签名：

```sh
ldid -S<entitlements> swapfixd.native
```

---

# 七、编译/打包

## 1. 设置 bundle

```sh
clang -target arm64e-apple-ios16.0 -isysroot <SDK> -fobjc-arc -bundle \
  -framework UIKit -framework Foundation -Wl,-undefined,dynamic_lookup \
  -o SwapFix SwapFixController.m SwapFixAppPicker.m SwapFixCapacityPicker.m
ldid -S SwapFix
```

## 2. 原生 daemon

```sh
clang -target arm64e-apple-ios16.0 -isysroot <SDK> -fobjc-arc \
  -framework Foundation -o swapfixd.native swapfixd.m \
  -Wl,-undefined,dynamic_lookup
ldid -S<entitlements> swapfixd.native
```

## 3. 安装位置

```
/Library/PreferenceBundles/SwapFix.bundle/
/Library/PreferenceLoader/Preferences/SwapFix.plist
/var/jb/usr/local/bin/swapfixd.native
/Library/LaunchDaemons/com.gavin.swapfixd.plist
```

LaunchDaemon 的 `ProgramArguments` 指向 native 二进制。

## 4. 安装

```sh
dpkg -i swapfix.deb
```

如果 `preferenceloader` 缺失，`dpkg` 会报依赖错误；需要先装 PreferenceLoader，或 `--force-depends`（设置入口可能不显示）。

---

# 八、验证清单

装完必须逐项确认：

```sh
sysctl vm.swapusage
sysctl kern.memorystatus_swap_all_apps
sysctl kern.memorystatus_freeze_private_shared_pages_ratio
sysctl kern.memorystatus_apps_idle_delay_time
sysctl kern.memorystatus_sysprocs_idle_delay_time
sysctl kern.memorystatus_freeze_pages_max
sysctl kern.memorystatus_freeze_pages_min
sysctl kern.memorystatus_freeze_processes_max
sysctl kern.memorystatus_max_freeze_demotions_daily
sysctl kern.memorystatus_freeze_max_candidate_band
sysctl kern.memorystatus_freeze_min_processes
```

还要确认：

- config/files 是否等于目标容量（用 base+offset 读）；
- reclaim 是否 `UINT64_MAX`；
- daemon 是否 running；
- 保护 App 是否 95；
- 其他 App 是否 20/30/40，压力下 75；
- 重启一次，确认自动启动；
- 没有 Python 常驻（如果用原生版）。

示例读 config：

```python
c = base + 0x33d7180
print(kread32(c), kread32(c+4))   # config, files
```

---

# 九、给朋友 AI 的提示词（可直接复制）

```
你是一个 iOS 越狱内核调试助手。我要把一个 SwapFix 插件移植到我的设备。

我的环境：
- hw.machine = <填写>
- kern.osversion = <填写>
- Dopamine / rootHide，iOS <版本>
- 有 libjailbreak、OpenSSH、PreferenceLoader

请阅读本文档，然后：

1. 帮我确认 kernel base 和 __DATA 段；
2. 按文档定位这些参数：
   vm_num_swap_files_config, swapfile_reclaim_threshold_segs,
   swapfile_reclam_minimum_segs, memorystatus_swap_all_apps,
   memorystatus_freeze_private_shared_pages_ratio,
   memorystatus_freeze_pages_max/min,
   memorystatus_freeze_processes_max,
   memorystatus_max_freeze_demotions_daily,
   memorystatus_freeze_max_candidate_band,
   memorystatus_freeze_min_processes,
   memorystatus_apps_idle_delay_time,
   memorystatus_sysprocs_idle_delay_time；
3. 每个地址都要用 sysctl 当前值/磁盘文件数/行为交叉校验；
4. 校验通过后再改源码里的 offset 和设备 gate；
5. 给出编译、签名、打包、安装步骤；
6. 不要盲写；不确定就只读并告诉我。

先只做只读探测，把结果给我确认后再写内核。
```

---

# 十、千万别漏 / 别乱写

- 不要直接把作者的 20B101 偏移用到别的机型；
- 不要写 `ratio` 的 `arg1+0x18`，本机实际变量是 `q0`，写错会挂；
- 不要试图“固定” `freeze_budget_pages_remaining`，内核会重算；
- 不要为了冻更多去写 `freeze_threshold` 的猜测地址；
- 不要改 `vm_page_free_target` / `ripe_age`，默认值更稳；
- 缩容必须重启手机，注销不够；
- 95 只防 freezer/jetsam，不阻止普通页级 swap；
- 每次重越狱后：
  - SSH host key 会变；
  - `authorized_keys` 可能丢；
  - jbroot 路径会变；
  - 保护列表可能丢（本包有 JSON 备份，但 jbroot 变了要重新放）。

---

# 附录：内核参数定位详解（OID / 模式扫描 / 校验）

> 目标：在不同 iPhone / iOS 版本上找到内核全局变量的地址。
> 原则：先只读探测、用 sysctl 当前值交叉校验；校验不通过绝不写。

## 0. 准备

- 越狱环境提供 `libjailbreak`：`/var/jb/usr/lib/libjailbreak.dylib`
- 符号：
  - `jbclient_initialize_primitives()`
  - `kread32(addr)` / `kread64(addr)`
  - `kwrite32(addr,val)` / `kwrite64(addr,val)`
  - `gSystemInfo`（内核 slide/base）
- 先初始化：

```python
lib = ctypes.CDLL("/var/jb/usr/lib/libjailbreak.dylib")
lib.jbclient_initialize_primitives()
si = addressof((c_char*128).in_dll(lib, "gSystemInfo"))
slide, sbase, base, vbase = unpack("<QQQQ", string_at(si, 32))
if base == 0:
    base = (sbase + slide) & 0xffffffffffffffff
```

之后所有偏移都存成 **相对 base 的 offset**，每次开机用 `base + offset` 还原并校验。

## 1. 有 sysctl 名字的参数（优先用这个）

适用于：

```
kern.memorystatus_swap_all_apps
kern.memorystatus_freeze_private_shared_pages_ratio
kern.memorystatus_freeze_processes_max
kern.memorystatus_freeze_pages_min
kern.memorystatus_max_freeze_demotions_daily
kern.memorystatus_freeze_min_processes
kern.memorystatus_freeze_max_candidate_band
```

### 1.1 找名字字符串

扫描 `__TEXT/__TEXT_EXEC/__DATA/__DATA_CONST` 的页，找 `b"name\x00"`。

### 1.2 找指向该字符串的指针

在 `__DATA/__DATA_CONST` 按 8 字节扫，找到等于该字符串地址（考虑 PAC mask）的 qword。这个 qword 就在 `struct sysctl_oid` 的 `name` 字段里。

### 1.3 解析 OID

不同 XNU 版本 `sysctl_oid` 布局不同，常见布局：

```
0x00 parent
0x08 children
0x18 number
0x1c kind
0x20 name
0x28 handler
0x30 arg1
0x38 arg2
0x40 format
0x48 desc
```

也有 `name @ 0x10` 的布局。不要硬编码，围绕 `name` 指针前后各读 0x40 字节，找：

- `number`（通常 <= 4096）
- `kind & 0xf`（INT/QUAD）
- `handler` 在 `__TEXT`
- `arg1` 在 `__DATA`

### 1.4 从 arg1 到实际变量

`arg1` 可能直接指向变量，也可能指向 tunable 结构：

```python
arg1 = kread64(name_ptr - 16)   # 本机经验：arg1 在 name 指针前 16 字节
q0 = kread64(arg1)              # tunable 结构里第一个 qword 常是实际变量
```

本机（16.1.1）实测：

- `memorystatus_swap_all_apps`：实际变量就是 `arg1`
- `memorystatus_freeze_private_shared_pages_ratio`：实际变量是 `q0 = kread64(arg1)`
- `memorystatus_freeze_max_candidate_band`：实际变量是 `q0`
- `memorystatus_freeze_min_processes`：实际变量是 `q0`

**关键：** 用 sysctl 当前值验证：

```python
want = int(sysctl -n kern.<name>)
for cand in (arg1, q0, arg1+0x18, q0+0x18):
    if kread32(cand) == want:
        return cand
```

校验通过才写；写后再读 sysctl 确认。

### 1.5 可写性

有些 sysctl 是 `CTLFLAG_RW`，有些是只读/实验因子。若 `sysctl -w` 返回 `Operation not permitted`，就必须走内核变量写入。

## 2. 没有 sysctl 名字的参数（模式扫描）

### 2.1 swap triple

XNU `vm_compressor_backing_store.c` 里三个连续 uint64：

```
vm_swapfile_hiwater_segs
swapfile_reclaim_threshold_segs
swapfile_reclam_minimum_segs
```

默认（本机）：

```
256, 870, 665
```

扫描 `__DATA/__DATA_CONST` 的连续 3 个 uint64：

```python
a, b, c = unpack("<QQQ", buf, i)
a 是 16..65536 的 2 的幂
b == 34*a//10
c == 26*a//10
```

`a=256` 时得到 `870/665`。

### 2.2 config 对

`vm_num_swap_files_config` 和 `vm_num_swap_files` 是相邻 int：

```
(config, files)
```

在 triple 附近（本机 -0x90）扫描 `±0x2000`：

```python
a, b = unpack("<ii")
1 <= a <= 64 and b == 当前磁盘 swapfile 数 and b <= a
```

### 2.3 校验

- 写 config 后读回；
- 写 reclaim 阈值后确认 `VM_SWAP_SHOULD_RECLAIM` 失效；
- 不要只凭“看起来像”就写，必须有第二重校验（sysctl/磁盘文件数/行为）。

## 3. 有 kernelcache 的情况（最可靠）

从 IPSW 提取 kernelcache：

- `ipsw` / `jtool2` / `lzfse` / `img4` 工具；
- 找符号或字符串，计算 base-relative offset；
- 按 `hw.machine + kern.osversion` 建表；
- 运行时只做 `base + offset` 并校验。

这是跨版本最稳的方案，优先于盲扫。

## 4. 本机已验证偏移（iPhone14,6 / 20B101）

相对 kernel base：

```
config          0x33d7180
triple          0x33d7210
swapall         0x34149c8
ratio           0x33b97a8
cand_band       0x33b99e0
min_processes   0x33b9798
```

freezer 相对 swapall：

```
pages_max   -0x13c
budget      -0x138
demotions   -0x12c
pages_min   +0xe8
proc_max    +0xf4
```

**不要直接套到别的机型**，只作为结构参考。

## 5. 代码骨架

```python
def find_oid_var(name):
    want = sysctl_get(name)
    for saddr in find_strings(name):
        for p in find_ptrs(saddr):          # qword == saddr & mask
            arg1 = kread64(p - 16)
            q0 = kread64(arg1)
            for c in (arg1, q0, arg1 + 0x18, q0 + 0x18):
                if c and kread32(c) == want:
                    return c
    return None
```

```python
def find_triple():
    for addr, buf in pages("__DATA", "__DATA_CONST"):
        for i in range(0, len(buf) - 24, 8):
            a, b, c = unpack_from("<QQQ", buf, i)
            if 16 <= a <= 65536 and a & (a-1) == 0:
                if b == 34*a//10 and c == 26*a//10:
                    return addr + i
```

## 6. 安全规则

1. 先读后写；写前必须用 sysctl/磁盘/行为校验；
2. 一次只改一个参数；
3. 写后立刻读回；
4. 不确定的地址只读，不写；
5. 记录 `hw.machine + kern.osversion + base offset`，换系统重新探测；
6. 不要写会被内核重算的计数器（如 `freeze_budget_pages_remaining`），它会被覆盖；
7. 不要盲写 `ratio` 的 `arg1+0x18`（本机曾因此挂机），实际变量是 `q0`。

## 7. 逐 App swap 测量

Settings/mobile 没有 `memorystatus` 权限，必须由 root daemon/工具做：

- `memorystatus_control(1,...)` 拿进程列表；
- `proc_pidpath` + `Info.plist` 拿 bundle id；
- `task_for_pid` 需要额外 entitlements：
  - `task_for_pid-allow`
  - `com.apple.system-task-ports`
  - `get-task-allow`
- `vm_region_recurse_64` 累加 `pages_swapped_out`；
- `task_info(TASK_VM_INFO)` 取 `compressed` / `phys_footprint`。

注意：`pages_swapped_out` 包含压缩器/swap 页，不全是磁盘 swap；iOS 没有逐 App 磁盘 swap 的公开计数。

## 8. 推荐工具

- `swapfix_lib.py`（本项目）：kread/kwrite、OID、scanner 参考实现；
- `libjailbreak` + Python ctypes 做只读探测；
- native C/ObjC + `dlopen("libjailbreak.dylib")` 做常驻；
- `ipsw`/`jtool2` 处理 kernelcache；
- XNU 源码：`apple-oss-distributions/xnu` 的 `vm_compressor_backing_store.c`、`kern_memorystatus_freeze.c`。
