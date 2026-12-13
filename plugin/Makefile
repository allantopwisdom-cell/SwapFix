include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = SwapFix
SwapFix_INSTALL_PATH = /Library/PreferenceBundles
SwapFix_FILES = $(wildcard *.m)
SwapFix_FRAMEWORKS = UIKit Foundation
SwapFix_CFLAGS = -fobjc-arc
SwapFix_LDFLAGS = -Wl,-undefined,dynamic_lookup
SwapFix_RESOURCE_DIRS = .

include $(THEOS_MAKE_PATH)/bundle.mk
