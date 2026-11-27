TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = 蜂鸟众包

TWEAK_NAME = speedlimit
speedlimit_FILES = Tweak.x
speedlimit_FRAMEWORKS = UIKit CoreLocation
speedlimit_CFLAGS = -fobjc-arc

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/tweak.mk
