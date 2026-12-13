include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = SwapFixMonitor
SwapFixMonitor_INSTALL_PATH = /Library/PreferenceBundles
SwapFixMonitor_FILES = SwapFixController.m SwapFixStatus.m
SwapFixMonitor_FRAMEWORKS = UIKit Foundation
SwapFixMonitor_PRIVATE_FRAMEWORKS = Preferences
SwapFixMonitor_LIBRARIES = roothide
SwapFixMonitor_CFLAGS = -fobjc-arc
SwapFixMonitor_CODESIGN_FLAGS = -S
include $(THEOS_MAKE_PATH)/bundle.mk
