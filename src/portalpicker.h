#pragma once

#include <QObject>
#include <QVariantMap>

// Open and save dialogs through xdg-desktop-portal over D-Bus, so the
// desktop's own file chooser appears (the Omarchy app convention; the
// pattern follows Omacut's portal picker, MIT, David Heinemeier Hansson).
class PortalPicker : public QObject {
    Q_OBJECT

public:
    using QObject::QObject;

    // `purpose` comes back with the answer so QML knows what to do with it.
    Q_INVOKABLE void pickFolder(const QString &purpose, const QString &title);
    Q_INVOKABLE void openFile(const QString &purpose, const QString &title);
    Q_INVOKABLE void saveFile(const QString &purpose, const QString &title, const QString &suggestedName);

signals:
    void picked(const QString &purpose, const QString &path);
    void failed(const QString &message);

private slots:
    void onResponse(uint response, const QVariantMap &results);

private:
    void call(const QString &method, const QString &purpose, const QString &title, QVariantMap options);
    QString m_purpose;
    QString m_handle;
};
