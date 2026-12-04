#include "keyboard.h"

#include <QEvent>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>

Keyboard::Keyboard(QObject *parent) : QObject(parent) {}

bool Keyboard::eventFilter(QObject *watched, QEvent *event)
{
    switch (event->type()) {
    case QEvent::KeyPress:
        setByKey(true);
        break;
    case QEvent::MouseButtonPress:
    case QEvent::TouchBegin:
        setByKey(false);
        break;
    default:
        break;
    }
    return QObject::eventFilter(watched, event);
}

void Keyboard::setByKey(bool on)
{
    if (on == m_byKey)
        return;
    m_byKey = on;
    emit byKeyChanged();
}

QStringList Keyboard::hyprlandBinds() const
{
    QProcess p;
    p.start("hyprctl", {"binds", "-j"});
    if (!p.waitForFinished(1500) || p.exitCode() != 0)
        return {};
    const QJsonArray binds = QJsonDocument::fromJson(p.readAllStandardOutput()).array();
    QStringList out;
    for (const QJsonValue &v : binds) {
        const QJsonObject b = v.toObject();
        const QString key = b.value("key").toString();
        if (key.isEmpty() || key.startsWith("mouse") || key.startsWith("code:"))
            continue;
        const int mask = b.value("modmask").toInt();
        QStringList parts;
        if (mask & 4) parts << "Ctrl";
        if (mask & 8) parts << "Alt";
        if (mask & 1) parts << "Shift";
        if (mask & 64) parts << "Meta";
        parts << key;
        out << parts.join('+');
    }
    out.removeDuplicates();
    return out;
}
