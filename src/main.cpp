// Ji: a remote desktop and SSH manager that follows the Omarchy theme.
//
//   ji                  open the window (same as `ji open`)
//   ji list [--json]    print the saved hosts
//   ji connect <name>   open a saved host by name, id or address

#include <QGuiApplication>
#include <QIcon>
#include <QKeyEvent>
#include <QKeySequence>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMouseEvent>
#include <QQmlApplicationEngine>
#include <QDir>
#include <QQmlContext>
#include <QStandardPaths>
#include <QQmlEngine>
#include <QQuickStyle>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QTextStream>
#include <QUrl>
#include <cstdio>
#include <cstring>

#include "backend.h"
#include "keyboard.h"
#include "portalpicker.h"
#include "terminalscheme.h"
#include "rdpview.h"
#include "vncview.h"
#include "theme.h"
#include "translator.h"

static int runCommand(const QStringList &args) {
    QTextStream out(stdout), err(stderr);
    Backend backend;
    if (!backend.storeError().isEmpty()) {
        err << backend.storeError() << "\n";
        return 1;
    }
    const QString command = args.value(0);
    if (command == "list") {
        if (args.contains("--json")) {
            out << QJsonDocument(QJsonArray::fromVariantList(backend.hosts())).toJson(QJsonDocument::Indented);
        } else {
            for (const auto &v : backend.hosts()) {
                const auto h = v.toMap();
                out << h["name"].toString() << "\t" << h["protocol"].toString() << "\t"
                    << h["address"].toString() << ":" << h["port"].toInt() << "\t"
                    << h["tags"].toStringList().join(",") << "\n";
            }
        }
        return 0;
    }
    if (command == "connect") {
        const QVariantMap h = backend.store().findHost(args.value(1));
        if (h.isEmpty()) {
            err << "No saved host called " << args.value(1) << "\n";
            return 1;
        }
        if (!backend.connectVariant(h)) {
            err << backend.message();
            if (!backend.installCommand().isEmpty())
                err << " Install it with: " << backend.installCommand();
            err << "\n";
            return 1;
        }
        return 0;
    }
    err << "Usage: ji [open | list [--json] | connect <name>]\n";
    return 1;
}

int main(int argc, char *argv[]) {
    const bool cli = argc > 1 && std::strcmp(argv[1], "open") != 0;
    // Commands that need no window run without a display.
    if (cli)
        qputenv("QT_QPA_PLATFORM", "offscreen");

    QGuiApplication app(argc, argv);
    app.setApplicationName("ji");
    app.setApplicationVersion("1.0.0");
    app.setDesktopFileName("ji");
    app.setWindowIcon(QIcon::fromTheme("ji"));

    if (cli)
        return runCommand(app.arguments().mid(1));

    // FreeRDP's log (RDP drawn inside Ji) goes to a file in the private
    // runtime folder, which clears at logout, so a failed connection can be
    // explained afterwards. Unless the person already chose where it goes.
    if (qEnvironmentVariableIsEmpty("WLOG_APPENDER")) {
        QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        if (!runtime.isEmpty()) {
            QDir().mkpath(runtime + "/ji");
            qputenv("WLOG_APPENDER", "FILE");
            qputenv("WLOG_FILEAPPENDER_OUTPUT_FILE_PATH", (runtime + "/ji").toUtf8());
            qputenv("WLOG_FILEAPPENDER_OUTPUT_FILE_NAME",
                    QString("freerdp-%1.log").arg(QCoreApplication::applicationPid()).toUtf8());
        }
    }

    QQuickStyle::setStyle("Material");

    // Installed before anything is translated; every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    // JI_THEME_DIR points at another Omarchy theme state folder, to check
    // the look under a second theme without switching the desktop.
    Theme theme(qEnvironmentVariable("JI_THEME_DIR"));
    const QString themeState = qEnvironmentVariable("JI_THEME_DIR");
    TerminalScheme terminalScheme(&theme, themeState.isEmpty() ? QString() : themeState + "/theme");
    Backend backend;
    PortalPicker portal;
    Keyboard keyboard;
    app.installEventFilter(&keyboard);

    QQmlApplicationEngine engine;
    qmlRegisterType<RdpView>("Ji.Rdp", 1, 0, "RdpView");
    qmlRegisterType<VncView>("Ji.Vnc", 1, 0, "VncView");
    engine.rootContext()->setContextProperty("startView", qEnvironmentVariable("JI_PAGE", "start"));
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.rootContext()->setContextProperty("terminalScheme", &terminalScheme);
    engine.rootContext()->setContextProperty("portal", &portal);
    engine.rootContext()->setContextProperty("keyboard", &keyboard);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    // JI_SCREENSHOT=<file.png> saves the window once it has drawn and quits.
    // It makes the README picture and lets the look be checked without a display.
    const QString shot = qEnvironmentVariable("JI_SCREENSHOT");
    if (!shot.isEmpty()) {
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        // Offscreen, the pointer sits at the top-left corner and would hover the
        // menu button; park it in the empty bottom-right corner first.
        QTimer::singleShot(100, &app, [window] {
            const QPointF corner(window->width() - 2, window->height() - 2);
            QMouseEvent move(QEvent::MouseMove, corner, window->mapToGlobal(corner), Qt::NoButton, Qt::NoButton, Qt::NoModifier);
            QCoreApplication::sendEvent(window, &move);
        });
        // JI_DRAG="x1,y1,x2,y2" drags from one point to another first,
        // to check sidebar drag and drop without a display.
        // JI_DELAY=<ms> waits before the drag and keys (sessions connecting).
        const int delay = qEnvironmentVariableIntValue("JI_DELAY");
        const QStringList drag = qEnvironmentVariable("JI_DRAG").split(',');
        if (drag.size() == 4) {
            QTimer::singleShot(delay + 400, &app, [window, drag] {
                const QPointF from(drag[0].toDouble(), drag[1].toDouble()), to(drag[2].toDouble(), drag[3].toDouble());
                auto send = [window](QEvent::Type type, QPointF at, Qt::MouseButtons buttons) {
                    // A move names no button of its own; only press and release do.
                    const Qt::MouseButton button = type == QEvent::MouseMove ? Qt::NoButton : Qt::LeftButton;
                    QMouseEvent e(type, at, window->mapToGlobal(at), button, buttons, Qt::NoModifier);
                    QCoreApplication::sendEvent(window, &e);
                };
                send(QEvent::MouseButtonPress, from, Qt::LeftButton);
                for (int i = 1; i <= 10; ++i)
                    send(QEvent::MouseMove, from + (to - from) * (i / 10.0), Qt::LeftButton);
                send(QEvent::MouseButtonRelease, to, Qt::NoButton);
            });
        }
        // JI_KEYS="Down,Down,Return" presses keys in turn (to whatever has
        // the keyboard), to check keyboard use without a display.
        const QStringList keys = qEnvironmentVariable("JI_KEYS").split(',', Qt::SkipEmptyParts);
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(delay + 700 + i * 120, &app, [window, key = keys.at(i)] {
                const QKeyCombination combo = QKeySequence::fromString(key)[0];
                // A single character carries its text, so a terminal types it.
                const QString text = key.size() == 1 ? key.toLower() : QString();
                QKeyEvent press(QEvent::KeyPress, combo.key(), combo.keyboardModifiers(), text);
                QKeyEvent release(QEvent::KeyRelease, combo.key(), combo.keyboardModifiers(), text);
                QCoreApplication::sendEvent(window, &press);
                QCoreApplication::sendEvent(window, &release);
            });
        }
        QTimer::singleShot(delay + qMax(900, 900 + int(keys.size()) * 120), &app, [window, shot] {
            // Which item has the keyboard, for checks without a display.
            QString chain;
            for (QQuickItem *i = window->activeFocusItem(); i; i = i->parentItem())
                chain += QString::fromLatin1(i->metaObject()->className()) + " < ";
            qInfo("ji: keyboard on %s", qPrintable(chain.left(300)));
            window->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}

