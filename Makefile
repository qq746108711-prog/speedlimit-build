TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = JDMS
JDMS_FILES = DDDiDiGrab.m DDRuntime.m DDConfig.m DDOrderCapture.m DDFilterEngine.m DDAutoGrab.m DDFloatWindow.m DDLocationSpoofer.m DDSecurityBypass.m
JDMS_FRAMEWORKS = UIKit Foundation CoreLocation MapKit AVFoundation Security \
                  CoreGraphics AudioToolbox
JDMS_CFLAGS = -fobjc-arc -Wno-unused-function -Wno-deprecated-declarations -Wno-objc-multiple-method-names
JDMS_LIBRARIES =

include $(THEOS_MAKE_PATH)/tweak.mk
