include build.mk
include $(THEOS)/makefiles/common.mk
TOOL_NAME = swapfix-status
swapfix-status_FILES = tools/main.m plugin/SwapFixStatus.m
swapfix-status_CFLAGS = -fobjc-arc -I.
swapfix-status_FRAMEWORKS = Foundation
swapfix-status_LIBRARIES = roothide
swapfix-status_INSTALL_PATH = /usr/local/bin
swapfix-status_CODESIGN_FLAGS = -S
include $(THEOS_MAKE_PATH)/tool.mk
SUBPROJECTS += plugin
include $(THEOS_MAKE_PATH)/aggregate.mk
