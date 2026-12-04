// rdpview: spike for Ji 0.4. Usage: rdpview <host> <user> [port]
// The password comes from the keyring entry Ji already uses.
#include "rdpitem.h"

#include <QGuiApplication>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <cstdio>

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    const QStringList args = app.arguments();
    if (args.size() < 3) {
        std::fprintf(stderr, "usage: rdpview <host> <user> [port]\n");
        return 2;
    }
    const QString host = args.at(1), user = args.at(2);
    const int port = args.size() > 3 ? args.at(3).toInt() : 3389;

    QProcess lookup;
    lookup.start(QStringLiteral("secret-tool"),
                 {"lookup", "service", "ji", "protocol", "rdp", "host", host, "user", user});
    lookup.waitForFinished(10000);
    QString password = QString::fromUtf8(lookup.readAllStandardOutput());
    password.chop(password.endsWith('\n') ? 1 : 0);
    if (password.isEmpty()) {
        std::fprintf(stderr, "no keyring password for this host and user\n");
        return 1;
    }

    qmlRegisterType<RdpItem>("Spike", 1, 0, "RdpView");
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("rdpHost", host);
    engine.rootContext()->setContextProperty("rdpUser", user);
    engine.rootContext()->setContextProperty("rdpPort", port);
    engine.rootContext()->setContextProperty("rdpPassword", password);
    engine.loadData(R"(
import QtQuick
import QtQuick.Controls
import Spike
ApplicationWindow {
    visible: true; width: 1280; height: 800; title: "Ji RDP spike"
    footer: Label { text: view.status; padding: 6 }
    RdpView {
        id: view; anchors.fill: parent; focus: true
        Component.onCompleted: Qt.callLater(() => start(rdpHost, rdpPort, rdpUser, rdpPassword))
    }
})");
    return engine.rootObjects().isEmpty() ? 1 : app.exec();
}
