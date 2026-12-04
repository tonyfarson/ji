# Spike for 0.5: draw a VNC session inside a Qt Quick item with libvncclient.
# Not part of the Ji build. Build: qmake6 && make
QT += quick
CONFIG += c++17 link_pkgconfig
PKGCONFIG += libvncclient
TARGET = vncview
HEADERS += vncitem.h
SOURCES += main.cpp vncitem.cpp
