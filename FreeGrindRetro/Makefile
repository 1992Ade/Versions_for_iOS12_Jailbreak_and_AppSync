# Free Grind Retro: Theos build (iOS 12+, arm64), linked with the Rust core
# (core/, built separately into core/target/aarch64-apple-ios/release).
TARGET := iphone:clang:16.5:12.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = FreeGrindRetro

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = FreeGrindRetro

FreeGrindRetro_FILES = $(wildcard App/*.m)
FreeGrindRetro_CFLAGS = -fobjc-arc -Icore -Wno-deprecated-declarations -Wno-unused-variable
FreeGrindRetro_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore CoreLocation WebKit Photos UserNotifications AVFoundation MapKit ImageIO LocalAuthentication \
	Security SystemConfiguration CFNetwork CoreFoundation
FreeGrindRetro_LDFLAGS = core/target/aarch64-apple-ios/release/libfgcore.a -lresolv -lc++ -lz
FreeGrindRetro_RESOURCE_DIRS = Resources

include $(THEOS_MAKE_PATH)/application.mk
