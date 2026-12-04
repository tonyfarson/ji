// popout: spike for Ji 0.6. Usage: popout <host name> [<host name> ...]
// Opens each host's session in a tab, using Ji's own session views and
// saved hosts. "Pop out" moves a live session into its own window; "Pop in"
// or closing that window moves it back. The connection should stay up.
#include "backend.h"
#include "rdpview.h"
#include "terminalscheme.h"
#include "theme.h"
#include "translator.h"
#include "vncview.h"

#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <cstdio>

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    app.setApplicationName("ji");
    app.setDesktopFileName("ji");
    if (app.arguments().size() < 2) {
        std::fprintf(stderr, "usage: popout <host name> [<host name> ...]\n");
        return 2;
    }
    QQuickStyle::setStyle("Material");
    Translator translator;
    app.installTranslator(&translator);
    Theme theme;
    TerminalScheme terminalScheme(&theme);
    Backend backend;

    QQmlApplicationEngine engine;
    qmlRegisterType<RdpView>("Ji.Rdp", 1, 0, "RdpView");
    qmlRegisterType<VncView>("Ji.Vnc", 1, 0, "VncView");
    QStringList names = app.arguments().mid(1);
    names.removeAll(QStringLiteral("--auto"));
    engine.rootContext()->setContextProperty("hostNames", names);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.rootContext()->setContextProperty("terminalScheme", &terminalScheme);
    engine.load(QUrl("qrc:/spike/Popout.qml"));
    return engine.rootObjects().isEmpty() ? 1 : app.exec();
}
