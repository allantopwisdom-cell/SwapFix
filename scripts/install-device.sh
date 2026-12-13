#!/bin/sh
# install-device.sh — 在设备上跑（或从 Mac 用 ssh 远程跑）：安装 → 起服务 → 立刻判定是否真的对上
#
# 用法：
#   scp build/*.deb root@iphone:/var/mobile/
#   ssh root@iphone 'sh /var/mobile/install-device.sh /var/mobile/com.gavin.swapfix_0.9.0_iphoneos-arm64.deb'
set -eu

DEB=${1:-}
[ -n "$DEB" ] && [ -f "$DEB" ] || { echo "用法：sh install-device.sh <deb 路径>"; exit 1; }

say() { printf '\n=== %s ===\n' "$1"; }

say "1. 安装前环境"
uname -a
for p in /var/jb /var/containers/Bundle/Application/.jbroot-*; do
    [ -d "$p" ] && JBROOT="$p" && break
done
[ -n "${JBROOT:-}" ] && echo "jbroot = $JBROOT" || echo "jbroot 未探测到（按 rootless 处理）"

say "2. 旧版本处理"
launchctl bootout system/com.gavin.swapfixd 2>/dev/null || true
killall -9 swapfixd.native 2>/dev/null || true

say "3. 安装"
dpkg -i "$DEB" || { echo "dpkg 安装失败"; exit 1; }

say "4. 二进制与签名核查"
BIN="${JBROOT:-/var/jb}/usr/local/bin/swapfixd.native"
ls -l "$BIN"
file "$BIN"
ldid -e "$BIN" | head -12 || true

say "5. 启动服务"
launchctl bootout system/com.gavin.swapfixd 2>/dev/null || true
launchctl bootstrap system "${JBROOT:-/var/jb}/Library/LaunchDaemons/com.gavin.swapfixd.plist"
launchctl enable system/com.gavin.swapfixd 2>/dev/null || true
launchctl kickstart -k system/com.gavin.swapfixd 2>/dev/null || true
sleep 8
launchctl print system/com.gavin.swapfixd 2>/dev/null | grep -E "state|pid|program" || echo "（服务未注册成功）"

say "6. 日志关键行"
LOG=/var/mobile/Library/Logs/swapfixd.log
if [ -f "$LOG" ]; then
    grep -E "原语|地址解析|锚点|profile|apply gb|只读|校验" "$LOG" | tail -20
else
    echo "日志还没生成，稍后再看：tail -f $LOG"
fi

say "7. 状态判定"
ST=/var/mobile/Library/Preferences/swapfix.status.json
if [ -f "$ST" ]; then
    python3 - "$ST" <<'PY' 2>/dev/null || cat "$ST" | head -40
import json, sys
s = json.load(open(sys.argv[1]))
ok = sum(1 for r in s.get("resolve", []) if r.get("ok"))
print("模式        :", s.get("mode"), "/", s.get("patch_mode"))
print("内核变量命中 :", ok, "/", len(s.get("resolve", [])))
sw = s.get("swap", {})
print("swap        : 已用 %.0fM / 总 %.0fM" % (sw.get("used_mb", 0), sw.get("total_mb", 0)))
print("冻结进程数   :", s.get("freeze_count"))
miss = [r["name"] for r in s.get("resolve", []) if not r.get("ok")]
if miss:
    print("未命中      :", ", ".join(miss))
if ok >= 10:
    print("\n结论：适配成功，可以进设置调容量。")
elif ok >= 6:
    print("\n结论：部分命中，swap 扩容可用；未命中项见上。")
else:
    print("\n结论：命中不足，daemon 处于只读保护。"
          "\n      处理：1) 设置里打开「允许运行时扫描内核」并 reboot；"
          "\n             2) 或把 kernelcache 交给维护者算死偏移。")
PY
else
    echo "状态文件未生成：确认 daemon 在跑，或等 5 秒再看"
fi

say "完成"
echo "调容量：设置 → SwapFix → swap 容量；调完点一次「注销」让 daemon 重新应用。"
