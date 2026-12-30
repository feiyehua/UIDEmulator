ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:16.0
# Keep the original Objective-C headers and NearField stubs, but link SwiftUI
# against the SDK shipped with the active Swift compiler.
ifeq ($(shell uname),Darwin)
SYSROOT := $(shell xcrun --sdk iphoneos --show-sdk-path)
ISYSROOT = $(THEOS)/sdks/iPhoneOS16.5.sdk
UIDEmulator_SWIFTFLAGS = -Xcc -isysroot -Xcc "$(SYSROOT)"
endif

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = UIDEmulator

UIDEmulator_FILES = main.m AppDelegate.m ViewController.m UIDNFCDClient.m UIDNearFieldSession.m Wallet.swift WidgetSlot.swift
UIDEmulator_FRAMEWORKS = UIKit Foundation SwiftUI AVFAudio WidgetKit
UIDEmulator_LDFLAGS = $(THEOS)/sdks/iPhoneOS16.5.sdk/System/Library/PrivateFrameworks/NearField.framework/NearField.tbd
UIDEmulator_RESOURCE_FILES = Info.plist $(wildcard Icons/*.png)
UIDEmulator_CFLAGS = -fobjc-arc
UIDEmulator_CODESIGN_FLAGS = -Icom.feiyehua.uidemulator -SUIDEmulator.entitlements

include $(THEOS_MAKE_PATH)/application.mk
