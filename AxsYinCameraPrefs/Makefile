TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
export THEOS_PACKAGE_SCHEME

# 15.0/15.1 不认 class_ro 签名，能关就关
YINCAMERA_PAC_CFLAGS := $(shell clang -fno-ptrauth-objc-class-ro -fsyntax-only -x objective-c /dev/null >/dev/null 2>&1 && echo -fno-ptrauth-objc-class-ro)

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := AxsYinCameraPrefs

AxsYinCameraPrefs_FILES := AxsYinCameraHeaderView.m \
	AxsYinCameraRootListController.m \
	AxsYinCameraTheme.m
AxsYinCameraPrefs_CFLAGS := -fobjc-arc $(YINCAMERA_PAC_CFLAGS)
AxsYinCameraPrefs_FRAMEWORKS := UIKit
AxsYinCameraPrefs_PRIVATE_FRAMEWORKS := Preferences
AxsYinCameraPrefs_INSTALL_PATH := /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
