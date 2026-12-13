#!/bin/sh
# verify-deb.sh — 在 Mac/Linux 上检查 deb 是否「装得上、起得来」
set -eu
DEB=${1:-}
[ -n "$DEB" ] && [ -f "$DEB" ] || { echo "用法：sh verify-deb.sh <deb>"; exit 1; }
fail=0
chk() { if eval "$2"; then echo "  OK   $1"; else echo "  FAIL $1"; fail=1; fi; }

echo "== 控制信息 =="
dpkg-deb -f "$DEB" Package Version Architecture Depends
chk "架构为 iphoneos-arm64" "dpkg-deb -f '$DEB' Architecture | grep -q iphoneos-arm64"
chk "依赖锁定 16.x 上限"     "dpkg-deb -f '$DEB' Depends | grep -q 'firmware (<< 16.6.2)'"

echo "== 载荷 =="
for p in usr/local/bin/swapfixd.native \
         Library/PreferenceBundles/SwapFix.bundle/SwapFix \
         Library/PreferenceBundles/SwapFix.bundle/Root.plist \
         Library/PreferenceLoader/Preferences/SwapFix.plist \
         Library/LaunchDaemons/com.gavin.swapfixd.plist; do
    chk "$p" "dpkg-deb -c '$DEB' | grep -q '$p'"
done

echo "== 维护脚本 =="
for s in postinst prerm postrm; do
    chk "$s 存在且可执行" "dpkg-deb -e '$DEB' /tmp/sfctl.$$ >/dev/null 2>&1 && [ -x /tmp/sfctl.$$/$s ]"
done
chk "postinst 改写启动路径" "dpkg-deb -e '$DEB' /tmp/sfctl.$$ >/dev/null 2>&1 && grep -q 'plutil -replace ProgramArguments' /tmp/sfctl.$$/postinst"
chk "postinst 会校验二进制"  "grep -q 'swapfixd.native' /tmp/sfctl.$$/postinst"
rm -rf /tmp/sfctl.$$

echo "== 二进制 =="
TMP=$(mktemp -d)
dpkg-deb -x "$DEB" "$TMP"
for b in "$TMP/usr/local/bin/swapfixd.native" "$TMP/Library/PreferenceBundles/SwapFix.bundle/SwapFix"; do
    if [ -f "$b" ]; then
        chk "架构 $(basename "$b")" "file -b '$b' | grep -q arm64"
        chk "已签名 $(basename "$b")" "ldid -e '$b' >/dev/null 2>&1 || codesign -dv '$b' 2>/dev/null"
    fi
done
rm -rf "$TMP"

echo
[ "$fail" = 0 ] && echo "全部通过，可以安装。" || { echo "有项目未通过，先修再装。"; exit 1; }
