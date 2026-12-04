# Spike for 0.4: draw an RDP session inside a Qt Quick item with the FreeRDP 3 library.
# Not part of the Ji build. Build: qmake6 && make
QT += quick
CONFIG += c++17 link_pkgconfig
PKGCONFIG += freerdp3 freerdp-client3 winpr3
TARGET = rdpview
HEADERS += rdpitem.h
SOURCES += main.cpp rdpitem.cpp
