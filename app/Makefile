ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:14.0

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = UIDEmulator

UIDEmulator_FILES = main.m AppDelegate.m ViewController.m UIDNFCDClient.m UIDNearFieldSession.m
UIDEmulator_FRAMEWORKS = UIKit Foundation
UIDEmulator_PRIVATE_FRAMEWORKS = NearField
UIDEmulator_RESOURCE_FILES = Info.plist
UIDEmulator_CFLAGS = -fobjc-arc
UIDEmulator_CODESIGN_FLAGS = -SUIDEmulator.entitlements

include $(THEOS_MAKE_PATH)/application.mk
