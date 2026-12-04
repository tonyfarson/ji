#include "portalpicker.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusReply>
#include <QUrl>
#include <QUuid>

void PortalPicker::pickFolder(const QString &purpose, const QString &title) {
    call("OpenFile", purpose, title, {{"directory", true}, {"modal", true}});
}

void PortalPicker::openFile(const QString &purpose, const QString &title) {
    call("OpenFile", purpose, title, {{"modal", true}});
}

void PortalPicker::saveFile(const QString &purpose, const QString &title, const QString &suggestedName) {
    call("SaveFile", purpose, title, {{"modal", true}, {"current_name", suggestedName}});
}

void PortalPicker::call(const QString &method, const QString &purpose, const QString &title, QVariantMap options) {
    auto bus = QDBusConnection::sessionBus();
    // Listen on the request path before calling, so a fast answer isn't missed.
    const QString token = "ji" + QUuid::createUuid().toString(QUuid::Id128).left(12);
    QString sender = bus.baseService().mid(1).replace('.', '_');
    const QString handle = QString("/org/freedesktop/portal/desktop/request/%1/%2").arg(sender, token);
    if (!m_handle.isEmpty())
        bus.disconnect("org.freedesktop.portal.Desktop", m_handle, "org.freedesktop.portal.Request", "Response",
                       this, SLOT(onResponse(uint, QVariantMap)));
    m_handle = handle;
    m_purpose = purpose;
    bus.connect("org.freedesktop.portal.Desktop", handle, "org.freedesktop.portal.Request", "Response",
                this, SLOT(onResponse(uint, QVariantMap)));
    options.insert("handle_token", token);

    QDBusMessage message = QDBusMessage::createMethodCall("org.freedesktop.portal.Desktop",
                                                          "/org/freedesktop/portal/desktop",
                                                          "org.freedesktop.portal.FileChooser", method);
    message << QString() << title << options;
    QDBusReply<QDBusObjectPath> reply = bus.call(message);
    if (!reply.isValid())
        emit failed(tr("The desktop's file chooser did not answer: %1").arg(reply.error().message()));
}

void PortalPicker::onResponse(uint response, const QVariantMap &results) {
    if (response != 0)
        return;   // canceled
    const QStringList uris = results.value("uris").toStringList();
    if (uris.isEmpty())
        return;
    emit picked(m_purpose, QUrl(uris.first()).toLocalFile());
}
