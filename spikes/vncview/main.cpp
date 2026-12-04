// vncview: spike for Ji 0.5. Usage: vncview <host> [port]
// The password comes from the keyring, in an entry made with:
//   secret-tool store --label="Ji VNC <host>" service ji protocol vnc host <host>
#include "vncitem.h"

#include <QGuiApplication>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <cstdio>

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    const QStringList args = app.arguments();
    if (args.size() < 2) {
        std::fprintf(stderr, "usage: vncview <host> [port]\n");
        return 2;
    }
    const QString host = args.at(1);
    const int port = args.size() > 2 ? args.at(2).toInt() : 5900;

    // VNC passwords have no user name; an empty result is fine for servers
    // that ask for none.
    QProcess lookup;
    lookup.start(QStringLiteral("secret-tool"),
                 {"lookup", "service", "ji", "protocol", "vnc", "host", host});
    lookup.waitForFinished(10000);
    QString password = QString::fromUtf8(lookup.readAllStandardOutput());
    password.chop(password.endsWith('\n') ? 1 : 0);

    qmlRegisterType<VncItem>("Spike", 1, 0, "VncView");
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("vncHost", host);
    engine.rootContext()->setContextProperty("vncPort", port);
    engine.rootContext()->setContextProperty("vncPassword", password);
    engine.loadData(R"(
import QtQuick
import QtQuick.Controls
import Spike
ApplicationWindow {
    visible: true; width: 1280; height: 800; title: "Ji VNC spike"
    footer: Label { text: view.status; padding: 6 }
    VncView {
        id: view; anchors.fill: parent; focus: true
        Component.onCompleted: Qt.callLater(() => start(vncHost, vncPort, vncPassword))
    }
})");
    return engine.rootObjects().isEmpty() ? 1 : app.exec();
}
