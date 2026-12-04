#pragma once

#include <QJsonObject>
#include <QList>
#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include "history.h"
#include "hoststore.h"

// What QML sees: the host list, the tags, the settings, and the actions.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList hosts READ hosts NOTIFY changed)
    Q_PROPERTY(QVariantList tags READ tags NOTIFY changed)
    Q_PROPERTY(QVariantList folders READ folders NOTIFY changed)
    Q_PROPERTY(QString connectionsFolder READ connectionsFolder NOTIFY changed)
    Q_PROPERTY(int historyRevision READ historyRevision NOTIFY historyChanged)
    Q_PROPERTY(QVariantMap settings READ settings NOTIFY changed)
    Q_PROPERTY(QString storePath READ storePath CONSTANT)
    Q_PROPERTY(QString storeError READ storeError NOTIFY changed)
    Q_PROPERTY(QString message READ message NOTIFY messageChanged)
    Q_PROPERTY(QString installCommand READ installCommand NOTIFY messageChanged)
    Q_PROPERTY(bool messageIsError READ messageIsError NOTIFY messageChanged)

public:
    // With no store path, the hosts file lives in the connections folder named
    // in ~/.config/ji/local.json, or in ~/.config/ji.
    explicit Backend(const QString &storePath = {}, QObject *parent = nullptr, const QString &historyPath = {},
                     const QString &configDirectory = {});

    QVariantList hosts() const { return m_store.hosts(); }
    QVariantList tags() const { return m_store.tags(); }
    QVariantList folders() const { return m_store.folders(); }
    QString connectionsFolder() const;
    int historyRevision() const { return m_historyRevision; }
    QVariantMap settings() const;
    QString storePath() const { return m_store.path(); }
    QString storeError() const { return m_store.error(); }
    QString message() const { return m_message; }
    QString installCommand() const { return m_installCommand; }
    bool messageIsError() const { return m_isError; }

    Q_INVOKABLE QString saveHost(const QVariantMap &host);
    Q_INVOKABLE bool removeHost(const QString &id);
    Q_INVOKABLE QVariantMap host(const QString &id) const { return m_store.host(id); }
    Q_INVOKABLE bool saveTag(const QString &name, const QString &slot, const QString &oldName = {});
    Q_INVOKABLE bool removeTag(const QString &name);
    Q_INVOKABLE bool moveTag(const QString &name, int to) { return m_store.moveTag(name, to); }
    Q_INVOKABLE QString tagColor(const QString &name) const;
    Q_INVOKABLE bool setSetting(const QString &key, const QVariant &value);
    Q_INVOKABLE int defaultPort(const QString &protocol) const { return HostStore::defaultPort(protocol); }

    // Opens the host in its client. False, with a message, when it can't.
    Q_INVOKABLE bool connectHost(const QString &id);
    Q_INVOKABLE bool hasPassword(const QString &id) const;
    // For an SSH host with a saved password and a known host key: the
    // SSH_ASKPASS helper, the user and the address it answers for. Else empty.
    Q_INVOKABLE QStringList sshAskpass(const QVariantMap &host) const;
    Q_INVOKABLE bool storePassword(const QString &id, const QString &password);
    Q_INVOKABLE bool forgetPassword(const QString &id);
    Q_INVOKABLE void clearMessage();

    // For the embedded terminal and the menus.
    Q_INVOKABLE QStringList sshArguments(const QVariantMap &host) const;
    // Reads a Linux host's stats over SSH in the background, key login only
    // (BatchMode: never a prompt). Answers with statsRead(id, stats); on
    // failure stats carries "error": key, hostkey, unreachable or other.
    Q_INVOKABLE void readStats(const QVariantMap &host);
    Q_INVOKABLE QString sshCommand(const QString &id) const;
    Q_INVOKABLE QVariantMap parseQuick(const QString &text) const;
    Q_INVOKABLE bool connectExternal(const QVariantMap &host) { return connectVariant(host); }
    Q_INVOKABLE bool sshClientMissing();
    // FreeRDP options for drawing a host inside Ji, or an empty list (with
    // a message, or a password prompt) when it can't connect yet.
    Q_INVOKABLE QStringList rdpEmbedArguments(const QVariantMap &host);
    // The public keys in ~/.ssh, for "Copy key to server" (full paths).
    Q_INVOKABLE QStringList publicKeys() const;
    QString rdpDefaults() const;
    Q_INVOKABLE void markUsed(const QString &id);
    Q_INVOKABLE QString duplicateHost(const QString &id);
    Q_INVOKABLE void copyText(const QString &text);
    // Asks an embedded terminal to copy its selection, and says whether it
    // had one. The terminal gives no reliable signal for that, so a marker
    // goes on the clipboard first; if it is still there, nothing was
    // selected and the clipboard is put back as it was.
    Q_INVOKABLE bool copyFromTerminal(QObject *terminal);
    Q_INVOKABLE void note(const QString &text) { say(text, {}, false); }

    // Folders.
    Q_INVOKABLE bool saveFolder(const QString &path, const QString &slot, const QString &oldPath = {}) { return m_store.saveFolder(path, slot, oldPath); }
    Q_INVOKABLE bool removeFolder(const QString &path) { return m_store.removeFolder(path); }
    Q_INVOKABLE bool setFolderTags(const QString &path, const QStringList &tags) { return m_store.setFolderTags(path, tags); }
    Q_INVOKABLE bool setFolderHostColor(const QString &path, const QString &from, const QString &slot) { return m_store.setFolderHostColor(path, from, slot); }
    Q_INVOKABLE QString folderColor(const QString &path) const { return m_store.folderColor(path); }
    Q_INVOKABLE bool moveHost(const QString &id, const QString &folder);
    // Favorites are the hosts the collapsed sidebar shows.
    Q_INVOKABLE bool toggleFavorite(const QString &id);

    // Connection history (kept per machine).
    Q_INVOKABLE QString historyStart(const QString &hostId, const QString &name, const QString &protocol);
    Q_INVOKABLE void historyFinish(const QString &entryId, const QString &outcome, const QString &detail = {});
    Q_INVOKABLE void historyConnected(const QString &entryId);
    // An SSH tab's "it's up" mark: ssh touches this file once logged in (LocalCommand).
    Q_INVOKABLE bool takeUpMark(const QString &file) const;
    Q_INVOKABLE QVariantList historyFor(const QString &hostId) const { return m_history.forHost(hostId); }

    // The connections folder: where the hosts file lives (an OpenCloud folder
    // shares it between machines). inspectFolder says what is there already.
    Q_INVOKABLE QVariantMap inspectFolder(const QString &folder) const;
    // how: "move" (take these hosts there; the old file goes), "use" (use the
    // hosts already there), "empty" (start empty there; these stay where they are).
    Q_INVOKABLE bool setConnectionsFolder(const QString &folder, const QString &how);
    Q_INVOKABLE bool exportTo(const QString &file, bool withSettings = false);
    Q_INVOKABLE int importFrom(const QString &file);
    // Export in other formats: an SSH config of the SSH hosts, or one .rdp
    // file per RDP host into a folder. Passwords are never included.
    Q_INVOKABLE bool exportSshConfig(const QString &file);
    Q_INVOKABLE int exportRdpFiles(const QString &folder);
    Q_INVOKABLE QString sshConfigPath() const;
    Q_INVOKABLE void clearHistory(const QString &hostId = {}) { m_history.clear(hostId); }

    // The embedded terminal runs ssh through sh, which writes ssh's exit
    // status to a file: 255 means the connection failed or dropped.
    Q_INVOKABLE QString newExitFile() const;
    Q_INVOKABLE int takeExitCode(const QString &file) const;

    HostStore &store() { return m_store; }
    bool connectVariant(const QVariantMap &host);

signals:
    void changed();
    void messageChanged();
    // An RDP host has no saved password; the window asks for one.
    void passwordNeeded(const QString &id);
    void historyChanged();
    void statsRead(const QString &id, const QVariantMap &stats);

private:
    void say(const QString &message, const QString &installCommand = {}, bool isError = true);
    void sweepRuntime() const;
    QString krb5Config() const;
    QString localSettingsPath() const;
    static QString storePathFor(const QString &configDirectory);
    bool sharesSettings() const;
    void loadLocal();
    bool writeLocal();
    QJsonObject m_local;
    QStringList m_reading;   // hosts with a stats read under way
    void checkLaunches();

    // RDP connections started in the last half minute, watched for a quick failure.
    struct Watch { QString name; QString log; qint64 until = 0; QString historyId; };
    QList<Watch> m_watches;
    QTimer m_watchTimer;

    QString m_configDirectory;
    HostStore m_store;
    History m_history;
    int m_historyRevision = 0;
    QString m_message;
    QString m_installCommand;
    bool m_isError = false;
};
