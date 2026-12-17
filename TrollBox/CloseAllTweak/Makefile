# TrollBox Close All — jailbreak tweak for iOS 12 (rootful, Substrate).
# Adds a red "Close all" button at the bottom of the app switcher; it
# removes every card one after the other, like swiping each one up.
TARGET := iphone:clang:16.5:12.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = TrollBoxCloseAll
TrollBoxCloseAll_FILES = Tweak.x
TrollBoxCloseAll_CFLAGS = -fobjc-arc
TrollBoxCloseAll_FRAMEWORKS = UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
