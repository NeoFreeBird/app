ARCHS = arm64
TARGET := iphone:clang:26.5:15.0
include $(THEOS)/makefiles/common.mk
DEBUG = 1

TWEAK_NAME = BHTwitter

NFB_NAME := $(shell sed -n 's/^Name: //p' control)
NFB_VERSION := $(shell sed -n 's/^Version: //p' control)
NFB_COMMIT := $(shell git rev-parse --short HEAD)

BHTwitter_FILES = $(shell find src \( -name '*.x' -o -name '*.m' \) | sort)
BHTwitter_FRAMEWORKS = UIKit Foundation AVFoundation AVKit CoreMotion GameController VideoToolbox Accelerate CoreMedia CoreVideo CoreImage CoreGraphics CoreText ImageIO Photos CoreServices SystemConfiguration SafariServices Security QuartzCore WebKit SceneKit UniformTypeIdentifiers
BHTwitter_OBJ_FILES = $(shell find deps/ffmpeg-kit-next/build/lib -name '*.a')
BHTwitter_CFLAGS = -Isrc -Ideps/ffmpeg-kit-next/build -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unused-function -Wno-unused-property-ivar -Wno-error -DNFB_VERSION_STRING='"$(NFB_NAME) v$(NFB_VERSION)"' -DNFB_COMMIT_STRING='"$(NFB_COMMIT)"'

include $(THEOS_MAKE_PATH)/tweak.mk

ifdef SIDELOADED
SUBPROJECTS += deps/flex
ifneq ($(NO_SIDELOAD_FIX),1)
SUBPROJECTS += deps/zxPluginsInject/upstream
endif
SUBPROJECTS += deps/CallessKit
else
SUBPROJECTS += deps/flex deps/CallessKit
endif

include $(THEOS_MAKE_PATH)/aggregate.mk
