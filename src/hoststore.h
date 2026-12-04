#pragma once

#include <QFileSystemWatcher>
#include <QJsonObject>
#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

// Ji's own file of remote machines, tags and settings:
// ~/.config/ji/hosts.json. It is plain JSON so it can be read, backed up
// or edited by hand; the app reloads it when it changes on disk and saves it
// atomically, so a crash never leaves half a file behind.
class HostStore : public QObject {
    Q_OBJECT

public:
    explicit HostStore(const QString &path = {}, QObject *parent = nullptr);

    QString path() const { return m_path; }
    // Switches to another hosts file (a new connections folder) and reloads.
    void setPath(const QString &path);
    // The whole file as it would be saved, for export.
    QByteArray document() const;
    QString error() const { return m_error; }

    QVariantList hosts() const;
    QVariantList tags() const;
    QVariantMap settings() const { return m_root.value("settings").toObject().toVariantMap(); }

    // Adds a host when it has no id yet, replaces the one with its id otherwise.
    // Returns the host's id, or an empty string when it could not be saved.
    QString saveHost(const QVariantMap &host);
    bool removeHost(const QString &id);
    QVariantMap host(const QString &id) const;
    QVariantMap findHost(const QString &nameOrAddress) const;

    // Tags carry a name and a theme palette slot, never a color value.
    bool saveTag(const QString &name, const QString &slot, const QString &oldName = {});
    bool removeTag(const QString &name);
    bool moveTag(const QString &name, int to);
    // ssh, rdp, vnc and spice: always present, recolorable, never renamed or removed.
    static const QList<QPair<QString, QString>> &builtinTags();
    static bool isBuiltinTag(const QString &name);

    bool setSetting(const QString &key, const QVariant &value);

    // Folders are paths like "Lab/Servers"; each may carry a palette slot.
    // A host's "folder" names the folder it sits in ("" is the top).
    QVariantList folders() const;
    QString folderColor(const QString &path) const;   // its own slot, or the nearest parent's
    bool saveFolder(const QString &path, const QString &slot, const QString &oldPath = {});
    // Removing a folder moves its hosts and subfolders up to its parent.
    bool removeFolder(const QString &path);
    bool setFolderTags(const QString &path, const QStringList &tags);
    bool setFolderHostColor(const QString &path, const QString &from, const QString &slot);

    // Adds hosts, tags and folders from another Ji file or an OpenSSH
    // config. Hosts already here (same address, user, port and protocol) are
    // skipped. Returns how many hosts were added, or -1 when unreadable.
    int importFile(const QString &file, QString *error = nullptr);
    static QVariantList parseSshConfig(const QString &text);
    // A Microsoft .rdp file: one RDP host (empty if it isn't one).
    static QVariantMap parseRdpFile(const QString &text, const QString &name);
    // Ji hosts written out in other formats (passwords never included).
    static QString toSshConfig(const QVariantList &hosts);
    static QString toRdpFile(const QVariantMap &host);

    static QVariantMap normalizedHost(const QVariantMap &host);
    static int defaultPort(const QString &protocol);

signals:
    void changed();

private:
    void load();
    bool save();
    void watch();

    QString m_path;
    QString m_error;
    QJsonObject m_root;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
    bool m_saving = false;
};
