TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
export THEOS_PACKAGE_SCHEME

YINCAMERA_PAC_CFLAGS := $(shell clang -fno-ptrauth-objc-class-ro -fsyntax-only -x objective-c /dev/null >/dev/null 2>&1 && echo -fno-ptrauth-objc-class-ro)

INSTALL_TARGET_PROCESSES := SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := AxsYinCamera

AxsYinCamera_FILES := Tweak.mm \
	AxsYinCameraConfig.m \
	AxsYinCameraController.m \
	AxsYinCameraDaemonHook.m \
	AxsYinCameraGestureHandler.m \
	AxsYinCameraIndicatorHook.m \
	AxsYinCameraKeyState.m \
	AxsYinCameraRecorder.m \
	AxsYinCameraCompat.m
AxsYinCamera_CFLAGS := -fobjc-arc $(YINCAMERA_PAC_CFLAGS)
AxsYinCamera_CXXFLAGS := -fobjc-arc $(YINCAMERA_PAC_CFLAGS)
AxsYinCamera_FRAMEWORKS := UIKit AVFoundation AVFAudio AudioToolbox CoreHaptics CoreMedia CoreGraphics QuartzCore Photos CoreLocation

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += AxsYinCameraPrefs
include $(THEOS_MAKE_PATH)/aggregate.mk

before-package::
	python3 tools/fix_objc_auth.py $(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/AxsYinCamera.dylib $(THEOS_STAGING_DIR)/Library/PreferenceBundles/AxsYinCameraPrefs.bundle/AxsYinCameraPrefs
	python3 tools/audit_runtime_pac.py $(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/AxsYinCamera.dylib $(THEOS_STAGING_DIR)/Library/PreferenceBundles/AxsYinCameraPrefs.bundle/AxsYinCameraPrefs
	$(TARGET_CODESIGN) -S $(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/AxsYinCamera.dylib
	$(TARGET_CODESIGN) -S $(THEOS_STAGING_DIR)/Library/PreferenceBundles/AxsYinCameraPrefs.bundle/AxsYinCameraPrefs

ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
before-package::
	perl -i -pe 's{^Icon: file:///var/jb/}{Icon: file:///}' $(THEOS_STAGING_DIR)/DEBIAN/control
endif
