#!/bin/sh
# run_all.sh — 交付前全量自检（主机侧，不需要 iOS 设备）
set -eu
cd "$(dirname "$0")/.."

CC=${CC:-$(command -v gcc || command -v cc)}

# Apple clang 不认 gnustep 运行时，macOS 上要换参数，否则 CI 第一步就红
case "$(uname -s)" in
    Darwin) OBJC_RT="-fobjc-runtime=macosx-10.15" ;;
    *)      OBJC_RT="-fobjc-runtime=gnustep-2.0" ;;
esac
CLANG=""
for c in clang-15 clang clang-14 clang-16; do
    command -v "$c" >/dev/null 2>&1 && CLANG=$c && break
done

echo "== 1/4 逻辑单元测试（容量换算 / 补丁表 / 锚点自洽 / 写前校验 / band 决策）=="
$CC -std=c11 -Wall -Wextra -O2 -I daemon tests/logic_test.c daemon/swapfix_logic.c -lm -o /tmp/sf_logic_test
/tmp/sf_logic_test

echo
echo "== 2/4 锚点特征扫描测试（合成内核快照）=="
$CC -std=c11 -Wall -Wextra -O2 -I daemon tests/locate_test.c daemon/swapfix_locate.c -o /tmp/sf_locate_test
/tmp/sf_locate_test

echo
echo "== 3/4 plist / control / 路径一致性 =="
python3 tests/plist_check.py

echo
echo "== 4/4 Objective-C 语法与类型检查 =="
if [ -z "$CLANG" ]; then
    echo "  跳过：主机没有 clang"
else
    for f in daemon/swapfixd.m plugin/SwapFixController.m plugin/SwapFixAppPicker.m \
             plugin/SwapFixCapacityPicker.m plugin/SwapFixStatus.m; do
        $CLANG -fsyntax-only -x objective-c -fobjc-arc -fblocks \
            "$OBJC_RT" -Wall -Wextra -Wno-unused-parameter \
            -Wno-objc-root-class -Wno-incompatible-pointer-types \
            -I tests/stubs -I daemon -include dispatch/dispatch.h "$f"
        echo "  OK  $f"
    done
    for c in daemon/swapfix_logic.c daemon/swapfix_locate.c; do
        $CLANG -fsyntax-only -std=c11 -Wall -Wextra "$c"
        echo "  OK  $c"
    done
fi
echo
echo "全部检查通过。"
