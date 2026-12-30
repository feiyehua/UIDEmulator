ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:16.0

include $(THEOS)/makefiles/common.mk

SUBPROJECTS += app
SUBPROJECTS += widget
SUBPROJECTS += tweak

include $(THEOS_MAKE_PATH)/aggregate.mk
