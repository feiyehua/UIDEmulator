ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:16.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = UIDEmulatorNFCD

UIDEmulatorNFCD_FILES = Tweak.m
UIDEmulatorNFCD_FRAMEWORKS = Foundation IOKit
UIDEmulatorNFCD_LIBRARIES = substrate
UIDEmulatorNFCD_CFLAGS = -fobjc-arc -Wall -Wextra

include $(THEOS_MAKE_PATH)/tweak.mk
