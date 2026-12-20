# ReProvision Fix — jailbreak tweak (rootful, Substrate) for ReProvision
# 0.5.2 (Matt Clarke): updates the identity ReProvision presents to Apple's
# sign-in service (gsa.apple.com), which Apple refuses since autumn 2026.
TARGET := iphone:clang:16.5:12.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = ReProvision

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ReProvisionFix
ReProvisionFix_FILES = Tweak.x
ReProvisionFix_CFLAGS = -fobjc-arc
ReProvisionFix_FRAMEWORKS = Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
