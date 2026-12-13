# XNU 内核参数定位方法（swap / memorystatus / freezer）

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
