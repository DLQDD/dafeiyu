TARGET := iphone:clang:latest:15.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := DaFeiYu

DaFeiYu_FILES := PetDFY.m src/PetHost.m src/HTTPServer.m
DaFeiYu_FRAMEWORKS := UIKit Foundation WebKit QuartzCore AudioToolbox
DaFeiYu_CFLAGS := -fobjc-arc -I src -Wno-deprecated-declarations
DaFeiYu_LDFLAGS :=

include $(THEOS_MAKE_PATH)/tweak.mk
