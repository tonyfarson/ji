QT += core gui qml quick quickcontrols2 dbus

# RDP drawn inside Ji: the FreeRDP 3 library (Arch package freerdp).
CONFIG += link_pkgconfig
PKGCONFIG += freerdp3 freerdp-client3 winpr3
# VNC drawn inside Ji: libvncclient (Arch package libvncserver).
PKGCONFIG += libvncclient

CONFIG += c++17 release
TARGET = ji
TEMPLATE = app

HEADERS += \
    src/backend.h \
    src/connector.h \
    src/readlimit.h \
    src/history.h \
    src/hoststore.h \
    src/keyboard.h \
    src/portalpicker.h \
    src/rdpview.h \
    src/vncview.h \
    src/terminalscheme.h \
    src/theme.h \
    src/translator.h

SOURCES += \
    src/main.cpp \
    src/backend.cpp \
    src/connector.cpp \
    src/history.cpp \
    src/hoststore.cpp \
    src/keyboard.cpp \
    src/portalpicker.cpp \
    src/rdpview.cpp \
    src/vncview.cpp \
    src/terminalscheme.cpp \
    src/theme.cpp \
    src/translator.cpp

RESOURCES += src/resources.qrc
