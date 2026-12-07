TARGET := iphone:clang:latest:15.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := DaFeiYuPrefs
DaFeiYuPrefs_FILES := DaFeiYuPrefs.m
DaFeiYuPrefs_FRAMEWORKS := Foundation UIKit Preferences
DaFeiYuPrefs_CFLAGS := -fobjc-arc
DaFeiYuPrefs_INSTALL_PATH := /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
