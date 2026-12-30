ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
SYSROOT := $(shell xcrun --sdk iphoneos --show-sdk-path)
ISYSROOT := $(SYSROOT)

include $(THEOS)/makefiles/common.mk

APPEX_NAME = CardWidgets
CardWidgets_FILES = CardWidgets.swift ../app/WidgetSlot.swift
CardWidgets_FRAMEWORKS = Foundation SwiftUI WidgetKit
CardWidgets_RESOURCE_FILES = Info.plist
CardWidgets_INSTALL_PATH = /Applications/UIDEmulator.app/PlugIns
CardWidgets_CODESIGN_FLAGS = -Icom.feiyehua.uidemulator.CardWidgets -SCardWidgets.entitlements
CardWidgets_SWIFTFLAGS = -application-extension -parse-as-library
# Let Theos enter through NSExtensionMain. Keep Swift's widget registration
# function available for the extension host even with dead stripping enabled.
CardWidgets_LDFLAGS = -Wl,-u,_main

include $(THEOS_MAKE_PATH)/appex.mk
