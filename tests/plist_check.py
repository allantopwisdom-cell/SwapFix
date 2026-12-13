#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""plist_check.py — SwapFix 交付前的离线一致性校验（主机可跑，无需设备）

校验项：
  1. 所有 plist 能被 plistlib 正常解析
  2. control 必填字段齐全，Version 与 bundle Info.plist 同步
  3. LaunchDaemon 的程序路径与 build.sh 的安装路径一致
  4. PreferenceLoader 的 bundle / icon 指向真实存在的目标
  5. Root.plist 的 detail 类、get/set 选择器在源码里真实存在
  6. build.sh 里列出的源文件全部存在
  7. DEBIAN 脚本存在且可执行
  8. entitlements 覆盖 README 声明的关键权限
用法：python3 tests/plist_check.py        （在项目根目录执行）
"""
import os, plistlib, re, stat, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fails, passes = [], []

def check(cond, ok_msg, fail_msg):
    (passes if cond else fails).append(ok_msg if cond else fail_msg)

def load_plist(rel):
    p = os.path.join(ROOT, rel)
    with open(p, "rb") as f:
        return plistlib.load(f)

plists = []
for d, _, files in os.walk(ROOT):
    for fn in files:
        if fn.endswith(".plist"):
            plists.append(os.path.relpath(os.path.join(d, fn), ROOT))

print("== 1. plist 解析 ==")
parsed = {}
for rel in sorted(plists):
    try:
        parsed[rel] = load_plist(rel)
        check(True, "OK   " + rel, "")
    except Exception as e:
        check(False, "", "解析失败 %s: %s" % (rel, e))
print("  共 %d 个 plist" % len(parsed))

print("== 2. control 字段与版本同步 ==")
control = {}
with open(os.path.join(ROOT, "packaging/control"), encoding="utf-8") as f:
    for line in f:
        if ": " in line and not line.startswith(" "):
            k, v = line.split(": ", 1)
            control[k.strip()] = v.strip()
for k in ("Package", "Name", "Version", "Architecture", "Maintainer", "Author", "Description"):
    check(k in control, "control 含 %s" % k, "control 缺字段 %s" % k)

info = parsed.get("plugin/Info.plist", {})
check(info.get("CFBundleShortVersionString") == control.get("Version"),
      "bundle 版本与 control 一致（%s）" % control.get("Version"),
      "版本不一致：bundle=%s control=%s" % (info.get("CFBundleShortVersionString"), control.get("Version")))
check(info.get("CFBundleIdentifier") == control.get("Package"),
      "bundle id 与包名一致",
      "bundle id（%s）与包名（%s）不一致" % (info.get("CFBundleIdentifier"), control.get("Package")))
check(info.get("CFBundleExecutable") == "SwapFix",
      "CFBundleExecutable = SwapFix", "CFBundleExecutable 异常")
check("NSPrincipalClass" in info, "声明了 NSPrincipalClass", "缺 NSPrincipalClass，偏好面板会白屏")

print("== 3. LaunchDaemon 路径与 build.sh 一致 ==")
daemon_plist = parsed.get("packaging/LaunchDaemons/com.gavin.swapfixd.plist", {})
args = daemon_plist.get("ProgramArguments", [])
prog = args[0] if args else ""
build_sh = open(os.path.join(ROOT, "build.sh"), encoding="utf-8").read()
check(prog.endswith("/usr/local/bin/swapfixd.native"),
      "daemon 安装路径 = /var/jb/usr/local/bin/swapfixd.native", "daemon 路径异常：%s" % prog)
check("/usr/local/bin" in build_sh and "swapfixd.native" in build_sh,
      "build.sh 与 plist 路径对齐", "build.sh 里找不到 daemon 安装路径")
check(daemon_plist.get("Label") == "com.gavin.swapfixd", "Label 正确", "Label 异常")
check("StandardErrorPath" in daemon_plist, "配置了日志落盘", "缺 StandardErrorPath（日志会丢）")

print("== 4. PreferenceLoader 指向 ==")
ploader = parsed.get("packaging/PreferenceLoader/SwapFix.plist", {}).get("entry", {})
check(ploader.get("bundle") == "SwapFix", "bundle 名 = SwapFix", "bundle 名不匹配 bundle 目录")
icon = ploader.get("icon", "")
check(os.path.exists(os.path.join(ROOT, "plugin", icon)), "icon 存在：%s" % icon, "缺图标 %s" % icon)

print("== 5. Root.plist 引用与源码一致 ==")
root_plist = parsed.get("plugin/Root.plist", {})
src_all = ""
for d, _, files in os.walk(os.path.join(ROOT, "plugin")):
    for fn in files:
        if fn.endswith(".m"):
            src_all += open(os.path.join(d, fn), encoding="utf-8", errors="ignore").read()
for item in root_plist.get("items", []):
    detail = item.get("detail")
    if detail:
        check(("@implementation " + detail) in src_all,
              "detail 类存在：%s" % detail, "detail 类缺实现：%s" % detail)
    for sel_key in ("get", "set"):
        sel = item.get(sel_key)
        if sel:
            name = sel.split(":")[0]
            check(name + ":" in src_all, "选择器存在：%s" % sel, "选择器缺实现：%s" % sel)

print("== 6. build.sh 源文件清单 ==")
for m in re.findall(r'\$ROOT/([\w./-]+\.(?:m|c))', build_sh):
    check(os.path.exists(os.path.join(ROOT, m)), "存在 %s" % m, "build.sh 引用但缺少 %s" % m)
check("daemon/swapfix_logic.c" in build_sh, "daemon 编译包含逻辑层", "build.sh 漏掉 swapfix_logic.c")

print("== 7. DEBIAN 脚本 ==")
for s in ("postinst", "prerm", "postrm"):
    p = os.path.join(ROOT, "packaging", s)
    ok = os.path.exists(p)
    check(ok, "%s 存在" % s, "缺 %s" % s)
    if ok:
        mode = os.stat(p).st_mode
        check(bool(mode & stat.S_IXUSR), "%s 可执行" % s, "%s 没有执行位" % s)

print("== 8. entitlements 覆盖 ==")
ent = parsed.get("packaging/swapfixd.entitlements.plist", {})
for k in ("platform-application", "com.apple.private.security.no-sandbox",
          "com.apple.private.skip-library-validation", "com.apple.private.memorystatus"):
    check(k in ent, "含 %s" % k, "entitlements 缺 %s" % k)

print("== 9. 0.9.0 适配相关 ==")
# 状态页入口与实现
root_items = root_plist.get("items", [])
details = [i.get("detail") for i in root_items if i.get("detail")]
check("SwapFixStatus" in details, "Root.plist 挂了运行状态页", "Root.plist 缺 SwapFixStatus 入口")
check("@implementation SwapFixStatus" in src_all, "状态页有实现", "缺 SwapFixStatus 实现")
# 构建清单
check("swapfix_locate.c" in build_sh, "build.sh 编译锚点扫描模块", "build.sh 漏 swapfix_locate.c")
check("SwapFixStatus.m" in build_sh, "build.sh 编译状态页", "build.sh 漏 SwapFixStatus.m")
# 包元数据
check(control.get("Architecture") == "iphoneos-arm64",
      "架构 = iphoneos-arm64（rootless/rootHide 通用）", "架构应改为 iphoneos-arm64")
check("firmware (<< 16.6.2)" in control.get("Depends", ""),
      "依赖上限锁定 16.6.1", "依赖缺 firmware (<< 16.6.2)")
# rootHide 安装路径改写
postinst_src = open(os.path.join(ROOT, "packaging/postinst"), encoding="utf-8").read()
check("plutil -replace ProgramArguments.0" in postinst_src,
      "postinst 会按真实 jbroot 改写启动路径", "postinst 未改写 ProgramArguments（rootHide 会起不来）")
# 寻址能力落地
daemon_src = open(os.path.join(ROOT, "daemon/swapfixd.m"), encoding="utf-8").read()
check("kallsyms_lookup_name" in daemon_src, "daemon 具备符号解析", "daemon 缺符号解析")
check("sf_scan_swap_config" in daemon_src and "sf_scan_freeze_ratio" in daemon_src,
      "daemon 接入两个锚点扫描", "daemon 未接入锚点扫描")
# 数据路径必须是绝对 /var/mobile（rootHide 下 jbroot 里未必有 var）
check('@"/var/mobile/Library/Preferences/swapfix.status.json"' in daemon_src,
      "状态路径为绝对路径", "状态路径仍拼 jbroot，rootHide 上会写错位置")
check("stringByAppendingString:@\"/var/mobile" not in daemon_src,
      "数据路径没有拼 jbroot 前缀", "存在 jbroot 前缀拼接数据路径的写法")
# 状态页与 daemon 用同一份 JSON
status_src = open(os.path.join(ROOT, "plugin/SwapFixStatus.m"), encoding="utf-8").read()
check("swapfix.status.json" in status_src, "状态页读同一份 JSON", "状态页路径不一致")

print("== 10. 打包与出包链路 ==")
ctl_raw = open(os.path.join(ROOT, "packaging/control"), "rb").read()
check(ctl_raw.endswith(b"\n"), "control 以换行结尾", "control 缺结尾换行（dpkg-deb 会拒绝打包）")
for sc in ("scripts/install-device.sh", "scripts/verify-deb.sh", "tests/run_all.sh", "build.sh"):
    pth = os.path.join(ROOT, sc)
    ok = os.path.exists(pth)
    check(ok, "%s 存在" % sc, "缺 %s" % sc)
    if ok:
        check(bool(os.stat(pth).st_mode & stat.S_IXUSR), "%s 可执行" % sc, "%s 缺执行位" % sc)
wf = os.path.join(ROOT, ".github/workflows/build-deb.yml")
check(os.path.exists(wf), "CI 工作流存在（免 Mac 出包）", "缺 CI 工作流")
if os.path.exists(wf):
    w = open(wf, encoding="utf-8").read()
    check("macos-14" in w and "upload-artifact" in w, "CI 含 macOS 构建与产物上传", "CI 缺构建/上传步骤")
check("swapfixd.native" in postinst_src and "-x" in postinst_src,
      "postinst 会校验二进制再注册服务", "postinst 未校验二进制，可能注册半残服务")
check("lipo -archs" in build_sh and "ldid -e" in build_sh,
      "build.sh 自检架构与签名", "build.sh 缺二进制自检")
check("dpkg-deb -c" in build_sh, "build.sh 自检 deb 结构", "build.sh 缺 deb 结构自检")

print("\n结果：%d 通过 / %d 失败" % (len(passes), len(fails)))
if fails:
    for f in fails:
        print("  FAIL:", f)
    sys.exit(1)