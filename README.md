# SwapFix 0.9.0（iPhone15,2 / iOS 16.5 / rootHide 适配版）

在原作 0.7.1 上先做了工程化修复（0.8.1），再把内核寻址改成**运行期解析**（0.9.0），
使移植到 iPhone14 Pro Max + iOS 16.5 + rootHide Dopamine 不再依赖「硬编码偏移正好命中」。

- 原作者基准：`iPhone14,6 / iOS 16.1.1 (20B101)`
- 本次适配目标：`iPhone15,2（14 Pro Max）/ iOS 16.x（20F*）/ rootHide`
- 寻址策略：kallsyms 符号 → profile 偏移 → 两个锚点特征扫描 → 已知偏移兜底
- 安全边界：每项写入前读回校验，越界只跳过该项；关键项全失败则全局只读

## 目录

```
daemon/
  swapfixd.m              守护进程（三级寻址、状态上报、注销落地、band 守护）
  swapfix_logic.c/.h      纯逻辑：容量换算、补丁表（含符号名与锚点相对偏移）、写前校验、band 决策
  swapfix_locate.c/.h     锚点特征扫描（合成数据可测）
plugin/
  SwapFixController.m     主面板
  SwapFixAppPicker.m      保护 App 选择器（异步加载）
  SwapFixCapacityPicker.m 容量选择
  SwapFixStatus.m         运行状态页（寻址模式 / 命中表 / swap / 冻结数）
  Root.plist, Info.plist, SwapFix.plist, icon@2x.png
  unused/                 0.7.1 起已弃用的三个页面（不参与构建）
packaging/
  control / postinst / prerm / postrm         安装卸载脚本（jbroot 自动探测 + 改写启动路径）
  LaunchDaemons/com.gavin.swapfixd.plist      含日志落盘
  PreferenceLoader/SwapFix.plist
  swapfixd.entitlements.plist
tests/
  logic_test.c            46 项逻辑单测（含锚点-偏移自洽校验）
  locate_test.c           13 项锚点扫描测试（合成内核快照）
  plist_check.py          74 项一致性校验（含打包链路）
  run_all.sh              一键全跑
  stubs/                  主机侧语法检查用的最小头文件桩
docs/
  SwapFix-移植指南.md                       原作者版
  KERNEL_PARAMS.md / 参数与内核修改说明.md   原作者版
  适配-iPhone15,2-iOS16.5-rootHide.md       本次适配说明（重点看这篇）
build.sh                  macOS 一键编译 + 签名 + layout + deb（含产物与 deb 自检）
scripts/
  verify-deb.sh           在 Mac/Linux 上验 deb 结构、脚本、架构、签名
  install-device.sh       在设备上装 → 起 → 判（打印命中数与结论）
.github/workflows/build-deb.yml   CI 免 Mac 出 deb
Makefile                  Theos 路线（可选）
审查报告.md               0.7.1 逐条问题与证据
适配报告.md               0.9.0 的改动理由与验证记录
```

## 出 deb 的三条路线

| 路线 | 前提 | 命令 |
|---|---|---|
| A. 本机 macOS | Xcode 命令行工具 | `./build.sh` → `build/com.gavin.swapfix_0.9.0_iphoneos-arm64.deb` |
| B. GitHub Actions（**免 Mac**） | 把本目录推到私有仓库 | 仓库 → Actions → `build-deb` → 下载 `SwapFix-deb` 产物 |
| C. Theos | `$THEOS` 已安装 | `make package THEOS_PACKAGE_SCHEME=rootless` |

路线 B 的工作流已经写好：`.github/workflows/build-deb.yml`（macos-14 runner，
自动装 ldid/dpkg → 跑自检 → 构建 → `scripts/verify-deb.sh` 校验 → 上传 deb）。

产物落地后，装之前先验、装之后立刻判：

```sh
sh scripts/verify-deb.sh build/*.deb          # 结构/脚本/架构/签名逐项
scp build/*.deb root@iphone:/var/mobile/
ssh root@iphone 'sh /var/mobile/install-device.sh /var/mobile/com.gavin.swapfix_0.9.0_iphoneos-arm64.deb'
```

`install-device.sh` 会自己 bootout → dpkg -i → 校验二进制与签名 → bootstrap →
打印日志关键行 → 读状态 JSON 给出「命中 n/12」的结论。

## 快速开始（自检）

```sh
sh tests/run_all.sh     # 46 + 13 + 74 项 + clang 语法检查
```

装完看三处：

```sh
launchctl print system/com.gavin.swapfixd | grep -E "state|pid"
tail -30 /var/mobile/Library/Logs/swapfixd.log          # 看「地址解析：可用 n/12」
plutil -p /var/mobile/Library/Preferences/swapfix.status.json
```

设置 → SwapFix → **运行状态**，一屏看到 12 个变量各自命中没有、用的是哪种寻址。

## 验证与排障速查

| 现象 | 看哪里 | 处理 |
|---|---|---|
| 设置改了没反应 | `swapfix.status.json` 的 `ts` 是否在走 | cfprefsd：`killall -9 cfprefsd` |
| 日志出现「校验不通过」 | 该项 `addr` 与读回值 | 说明偏移不对，该项被跳过（不会 panic），可把 `locate_enable` 打开重扫 |
| `patch_mode: readonly` | 启动日志 | 机型不在清单或关键项全失败；确认机型/系统或给 kernelcache 算死偏移 |
| 注销按钮没动静 | 日志有无「收到注销请求」 | 无则看 respring 标记文件与偏好键是否写入 |
| 后台还是被杀 | 状态页 band 是否稳定 95 | per-App footprint 上限仍在，属系统行为 |

## 回滚

```sh
dpkg -r com.gavin.swapfix
```

所有内核改动都是运行时的，重启即恢复；swap 文件回收也需重启。

## 已知限制

- `20F66` 的 12 个绝对偏移需要 kernelcache 才能算死；当前版本用自定位 + 写前校验保证安全。
- 扫描窗口固定 `base + [0x2f00000, 0x3e00000)`，换更大版本可能要调整 `SF_SCAN_LO/HI`。
- 保护档 95 只抬优先级，不免疫 per-App jetsam 上限。
- 4GB 档 NAND 写放大明显高于 2GB。
- 缩容需重启；扩容即时生效。