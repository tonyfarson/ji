# Spike for 0.6: move a live session (SSH, RDP, VNC) out of the main window
# into its own window and back, without dropping the connection.
# Not part of the Ji build. Build: qmake6 && make
QT += core gui qml quick quickcontrols2 dbus
CONFIG += c++17 link_pkgconfig
PKGCONFIG += freerdp3 freerdp-client3 winpr3 libvncclient
TARGET = popout
INCLUDEPATH += ../../src
HEADERS += $$files(../../src/*.h)
SOURCES += main.cpp $$files(../../src/*.cpp)
SOURCES -= ../../src/main.cpp
RESOURCES += ../../src/resources.qrc popout.qrc
