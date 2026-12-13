#!/bin/sh
# build.sh — SwapFix 0.8.1 构建脚本（在 macOS + Xcode 命令行工具上跑）
#
# 用法：
#   ./build.sh                 # 自动找 SDK，产出 build/ 与 build/deb
#   SDK=/path/iPhoneOS16.5.sdk ./build.sh
#   NO_DEB=1 ./build.sh        # 只编译，不打包
#
# 依赖：clang（Xcode CLT）、ldid（brew install ldid 或 theos 自带）、
#      可选 dpkg-deb（brew install dpkg）用于出 deb。
set -eu

ROOT=$(cd "$(dirname "$0")" && pwd)
BUILD="$ROOT/build"
STAGE="$BUILD/layout"
VER=$(awk -F': ' '/^Version:/{print $2}' "$ROOT/packaging/control")
BUNDLE_ID=com.gavin.swapfix

log() { printf '[build] %s\n' "$*"; }
die() { printf '[build] 失败：%s\n' "$*" >&2; exit 1; }

# ---------- 1. 定位 SDK ----------
if [ -z "${SDK:-}" ]; then
    for d in "${THEOS:-/opt/theos}/sdks" "$HOME/theos/sdks" /opt/theos/sdks; do
        if [ -d "$d" ]; then
            cand=$(ls -d "$d"/iPhoneOS*.sdk 2>/dev/null | sort -V | tail -1 || true)
            [ -n "$cand" ] && SDK="$cand" && break
        fi
    done
fi
if [ -z "${SDK:-}" ] && command -v xcrun >/dev/null 2>&1; then
    SDK=$(xcrun --sdk iphoneos --show-sdk-path 2>/dev/null || true)
fi
[ -n "${SDK:-}" ] && [ -d "$SDK" ] || die "找不到 iPhoneOS SDK，请用 SDK=... 指定"
log "SDK = $SDK"

command -v clang >/dev/null 2>&1 || die "clang 不在 PATH"
command -v ldid  >/dev/null 2>&1 || die "ldid 不在 PATH（brew install ldid）"

MIN_IOS=16.0
TARGET_CPU=arm64e
CFLAGS="-target ${TARGET_CPU}-apple-ios${MIN_IOS} -isysroot $SDK -O2 -Wall -Wno-unused-parameter -fobjc-arc"

rm -rf "$BUILD"
mkdir -p "$BUILD/bundle" "$BUILD/bin"

# ---------- 2. 编译 Settings bundle ----------
log "编译 Settings bundle"
clang $CFLAGS -bundle \
    -framework UIKit -framework Foundation \
    -Wl,-undefined,dynamic_lookup \
    -o "$BUILD/bundle/SwapFix" \
    "$ROOT/plugin/SwapFixController.m" \
    "$ROOT/plugin/SwapFixAppPicker.m" \
    "$ROOT/plugin/SwapFixCapacityPicker.m" \
    "$ROOT/plugin/SwapFixStatus.m" \
    || die "bundle 编译失败"
ldid -S "$BUILD/bundle/SwapFix" || die "bundle 签名失败"

cp "$ROOT/plugin/Info.plist" "$ROOT/plugin/Root.plist" \
   "$ROOT/plugin/SwapFix.plist" "$ROOT/plugin/icon@2x.png" "$BUILD/bundle/" \
    || die "bundle 资源缺失"

# ---------- 3. 编译原生 daemon ----------
log "编译 swapfixd.native"
clang $CFLAGS \
    -framework Foundation -framework CoreFoundation \
    -Wl,-undefined,dynamic_lookup \
    -o "$BUILD/bin/swapfixd.native" \
    "$ROOT/daemon/swapfixd.m" "$ROOT/daemon/swapfix_logic.c" \
    "$ROOT/daemon/swapfix_locate.c" \
    || die "daemon 编译失败"
ldid -S"$ROOT/packaging/swapfixd.entitlements.plist" "$BUILD/bin/swapfixd.native" \
    || die "daemon 签名失败"

# ---------- 3.5 二进制产物自检 ----------
log "二进制自检"
for b in "$BUILD/bundle/SwapFix" "$BUILD/bin/swapfixd.native"; do
    A=$(lipo -archs "$b" 2>/dev/null || true)
    case "$A" in
        *arm64*) : ;;
        *) die "架构异常：$b => ${A:-未知}" ;;
    esac
    ENT=$(ldid -e "$b" 2>/dev/null || true)
    case "$ENT" in
        *platform-application*) : ;;
        *) die "$b 缺 platform-application 权限（daemon 起不来）" ;;
    esac
    log "  OK $(basename "$b")  arch=$A"
done
otool -L "$BUILD/bin/swapfixd.native" | sed -n '2,6p' | while read -r line; do log "    链接 $line"; done

# ---------- 4. 组装 rootless jbroot 目录树 ----------
# control 末尾缺换行会让 dpkg-deb 直接拒绝打包（本环境实测踩到过）
[ -n "$(tail -c 1 "$ROOT/packaging/control")" ] && printf '\n' >> "$ROOT/packaging/control"

log "组装 layout"
mkdir -p "$STAGE/Library/PreferenceBundles" \
         "$STAGE/Library/PreferenceLoader/Preferences" \
         "$STAGE/Library/LaunchDaemons" \
         "$STAGE/usr/local/bin" \
         "$STAGE/DEBIAN"
cp -R "$BUILD/bundle" "$STAGE/Library/PreferenceBundles/SwapFix.bundle"
cp "$ROOT/packaging/PreferenceLoader/SwapFix.plist" "$STAGE/Library/PreferenceLoader/Preferences/"
cp "$ROOT/packaging/LaunchDaemons/com.gavin.swapfixd.plist" "$STAGE/Library/LaunchDaemons/"
cp "$BUILD/bin/swapfixd.native" "$STAGE/usr/local/bin/"
chmod 755 "$STAGE/usr/local/bin/swapfixd.native"
cp "$ROOT/packaging/control" "$STAGE/DEBIAN/control"
for s in postinst prerm postrm; do
    cp "$ROOT/packaging/$s" "$STAGE/DEBIAN/$s"
    chmod 755 "$STAGE/DEBIAN/$s"
done

# plist 自检（有 plutil 就顺手验一遍）
if command -v plutil >/dev/null 2>&1; then
    for p in "$STAGE/Library/LaunchDaemons/com.gavin.swapfixd.plist" \
             "$STAGE/Library/PreferenceLoader/Preferences/SwapFix.plist" \
             "$STAGE/Library/PreferenceBundles/SwapFix.bundle/Info.plist" \
             "$STAGE/Library/PreferenceBundles/SwapFix.bundle/Root.plist" \
             "$ROOT/packaging/swapfixd.entitlements.plist"; do
        plutil -lint "$p" >/dev/null || die "plist 不合法：$p"
    done
    log "plist 校验通过"
fi

# ---------- 5. 出 deb ----------
if [ "${NO_DEB:-0}" = "1" ] || ! command -v dpkg-deb >/dev/null 2>&1; then
    log "跳过 deb（NO_DEB=1 或未安装 dpkg-deb）；layout 已就绪：$STAGE"
    exit 0
fi
DEB="$BUILD/$(echo "$BUNDLE_ID" | tr 'A-Z' 'a-z')_${VER}_iphoneos-arm64.deb"
dpkg-deb -Zgzip -b "$STAGE" "$DEB" >/dev/null || die "dpkg-deb 打包失败"

# deb 结构校验：缺一项就说明装到设备上会残
log "deb 结构校验"
for p in "usr/local/bin/swapfixd.native" \
         "Library/PreferenceBundles/SwapFix.bundle/SwapFix" \
         "Library/PreferenceBundles/SwapFix.bundle/Info.plist" \
         "Library/PreferenceLoader/Preferences/SwapFix.plist" \
         "Library/LaunchDaemons/com.gavin.swapfixd.plist"; do
    dpkg-deb -c "$DEB" | grep -q "$p" || die "deb 缺文件：$p"
done
dpkg-deb -f "$DEB" Package Version Architecture | tr '\n' ' '; echo
log "产物：$DEB ($(wc -c < "$DEB" | tr -d ' ') 字节)"
if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$DEB"; fi