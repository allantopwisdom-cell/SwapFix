# Theos 工程文件（可选路线）
#
# 用法：
#   THEOS=~/theos make package THEOS_PACKAGE_SCHEME=rootless
#
# 已经把 SDK 复杂度交给 Theos；不想装 Theos 就直接用 build.sh。

ifeq ($(THEOS),)
$(error 请先设置 THEOS=~/theos)
endif

ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:16.0

SUBPROJECTS += daemon
SUBPROJECTS += plugin

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/aggregate.mk

layout::
	@mkdir -p layout/DEBIAN layout/Library/PreferenceLoader/Preferences layout/Library/LaunchDaemons
	@cp packaging/control layout/DEBIAN/control
	@cp packaging/postinst packaging/prerm packaging/postrm layout/DEBIAN/
	@chmod 755 layout/DEBIAN/postinst layout/DEBIAN/prerm layout/DEBIAN/postrm
	@cp packaging/PreferenceLoader/SwapFix.plist layout/Library/PreferenceLoader/Preferences/
	@cp packaging/LaunchDaemons/com.gavin.swapfixd.plist layout/Library/LaunchDaemons/

before-package:: layout