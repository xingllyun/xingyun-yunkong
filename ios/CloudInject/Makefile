TARGET := iphone:clang:latest:15.0
ARCHS := arm64
DEBUG = 0
FINALPACKAGE = 1

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = CloudInject

CloudInject_FILES = CloudInject.m XYAnnouncementPresenter.m
CloudInject_FRAMEWORKS = Foundation UIKit WebKit Security
CloudInject_CFLAGS = -fobjc-arc -O2 -Wall
CloudInject_LDFLAGS = -install_name @executable_path/Frameworks/CloudInject.dylib

include $(THEOS_MAKE_PATH)/library.mk
