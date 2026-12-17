# ViPER Player System, iOS 12–14 rootful build of 1992Ade/viper-ios's tweak
# (mediaserverd hook + SpringBoard relay). The sources come from the upstream
# checkout in ../upstream (pinned in ../UPSTREAM, patched with
# ../patches/tweak-ios12.patch); see .github/workflows/viper-ios12.yml.
#
# Rootful (no THEOS_PACKAGE_SCHEME). The CI builds two times:
#   macOS, Xcode 16:            ARCHS="arm64 arm64e"  (arm64e = new ABI, iOS 14)
#   Linux, old-ABI clang 10:    ARCHS=arm64e          (arm64e = old ABI, iOS 12–13)
# and joins the three slices with ../scripts/fatmacho.py.

TARGET ?= iphone:clang:latest:12.2
ARCHS ?= arm64 arm64e
INSTALL_TARGET_PROCESSES = mediaserverd SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ViPERPlayerSystem

UP := ../upstream
DSP_SOURCES := $(addprefix $(UP)/ViPERDSP/,$(shell sed -n '/set(VIPERDSP_SOURCES/,/)/p' $(UP)/ViPERDSP/CMakeLists.txt | sed 's/\#.*//' | tr ' ' '\n' | grep -E '\.(c|cpp)$$'))

ViPERPlayerSystem_FILES = $(UP)/jailbreak/Tweak.mm $(UP)/Engine/ViperBridge.cpp $(UP)/Engine/fishhook.c $(DSP_SOURCES)
ViPERPlayerSystem_CFLAGS = -O3 -DVIPER_ROOTFUL $(VIPER_EXTRA_CFLAGS) -I$(UP)/Engine -I$(UP)/ViPERDSP -I$(UP)/ViPERDSP/include -I$(UP)/Shared -Wno-unused-function -Wno-unused-variable -Wno-error
ViPERPlayerSystem_CCFLAGS = -std=c++17 -include cstdint -include cstring -include cstddef -include cmath -include cstdlib
ViPERPlayerSystem_FRAMEWORKS = AudioToolbox AVFoundation Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
