include $(THEOS)/makefiles/common.mk

TOOL_NAME = swapfixd
swapfixd_FILES = $(wildcard *.m) $(wildcard *.c)
swapfixd_INSTALL_PATH = /usr/local/bin
swapfixd_FRAMEWORKS = Foundation CoreFoundation
swapfixd_CFLAGS = -fobjc-arc
swapfixd_LDFLAGS = -Wl,-undefined,dynamic_lookup

include $(THEOS_MAKE_PATH)/tool.mk

after-install::
	install.exec "chmod 755 /usr/local/bin/swapfixd"
