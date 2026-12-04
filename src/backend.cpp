#include "backend.h"

#include <QClipboard>
#include <QMimeData>
#include <QDateTime>
#include <QGuiApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QTimer>
#include <QUuid>

#include "connector.h"
#include "readlimit.h"

QString Backend::storePathFor(const QString &configDirectory) {
    QFile local(configDirectory + "/local.json");
    if (local.open(QIODevice::ReadOnly)) {
        const QString folder = QJsonDocument::fromJson(ReadLimit::read(local, ReadLimit::smallFile)).object().value("connectionsFolder").toString();
        if (!folder.isEmpty())
            return folder + "/hosts.json";
    }
    return configDirectory + "/hosts.json";
}

Backend::Backend(const QString &storePath, QObject *parent, const QString &historyPath, const QString &configDirectory)
    : QObject(parent),
      m_configDirectory(!configDirectory.isEmpty() ? configDirectory
                        : !storePath.isEmpty() ? QFileInfo(storePath).absolutePath()
                        : QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/ji"),
      m_store(storePath.isEmpty() ? storePathFor(m_configDirectory) : storePath),
      m_history(historyPath) {
    connect(&m_history, &History::changed, this, [this] { ++m_historyRevision; emit historyChanged(); });
    // Ji's own folder is for its owner only (a connections folder elsewhere,
    // chosen in Settings, keeps the modes it has).
    QDir().mkpath(m_configDirectory);
    QFile::setPermissions(m_configDirectory, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    // Files made by older versions with wider modes are tightened too.
    for (const QString &f : {localSettingsPath(), m_configDirectory + "/krb5.conf"})
        if (QFile::exists(f))
            QFile::setPermissions(f, QFile::ReadOwner | QFile::WriteOwner);
    loadLocal();
    connect(&m_store, &HostStore::changed, this, &Backend::changed);
    // Keep history (Settings): how many sessions per host, 25 unless set.
    auto applyKeep = [this] { const int k = settings().value("keepHistory").toInt(); m_history.setKeep(k > 0 ? k : History::perHost); };
    applyKeep();
    connect(this, &Backend::changed, this, applyKeep);
    m_watchTimer.setInterval(500);
    connect(&m_watchTimer, &QTimer::timeout, this, &Backend::checkLaunches);
    sweepRuntime();
}

// Exit and connect marks nobody is waiting for any more: a session that ended
// after Ji stopped watching it, or a Ji that quit mid-session.
void Backend::sweepRuntime() const {
    QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (runtime.isEmpty())
        runtime = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    const QDir dir(runtime + "/ji");
    for (const QString &f : dir.entryList({"*.exit", "*.exit.up"}, QDir::Files)) {
        const QString base = f.section(".exit", 0, 0);
        if (!QFile::exists(dir.filePath(base + ".log")))
            QFile::remove(dir.filePath(f));
    }
}

// FreeRDP runs on its own, so its exit code reaches Ji through a file the
// launch script writes when it ends. Within the first half minute (FreeRDP's
// connect timeout is 15 s), a non-zero code is a failed connection: say why.
void Backend::checkLaunches() {
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    for (int i = m_watches.size() - 1; i >= 0; --i) {
        const Watch w = m_watches.at(i);
        QFile exitFile(w.log + ".exit");
        if (exitFile.open(QIODevice::ReadOnly)) {
            const int code = QString::fromUtf8(exitFile.readAll()).trimmed().toInt();
            QFile logFile(w.log);
            const QString log = logFile.open(QIODevice::ReadOnly) ? QString::fromUtf8(logFile.readAll()) : QString();
            const QString why = Connector::rdpError(log, code);
            if (!why.isEmpty())
                say(tr("%1 didn't connect: %2").arg(w.name, why));
            if (!w.historyId.isEmpty())
                m_history.finish(w.historyId, why.isEmpty() ? "closed" : "failed", why);
            QFile::remove(w.log);
            QFile::remove(w.log + ".exit");
            m_watches.removeAt(i);
        } else if (now > w.until) {
            if (!w.historyId.isEmpty())
                m_history.finish(w.historyId, "opened");
            // Still running: it connected. Its log goes now (FreeRDP keeps
            // writing to the unlinked file); the exit file it writes at the
            // end is swept at the next start (sweepRuntime).
            QFile::remove(w.log);
            m_watches.removeAt(i);
        }
    }
    if (m_watches.isEmpty())
        m_watchTimer.stop();
}

// Settings live with the connections (shared with every machine using the
// same connections folder) or in this machine's local.json, as the user
// chooses with "shareSettings", which itself is always local.
bool Backend::sharesSettings() const { return m_local.value("shareSettings").toBool(false); }

QVariantMap Backend::settings() const {
    QVariantMap s = sharesSettings() ? m_store.settings() : m_local.value("settings").toObject().toVariantMap();
    if (!s.contains("rdpOptions"))
        s["rdpOptions"] = Connector::defaultRdpOptions();
    s["shareSettings"] = sharesSettings();
    return s;
}

void Backend::loadLocal() {
    QFile f(localSettingsPath());
    m_local = f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(ReadLimit::read(f, ReadLimit::smallFile)).object() : QJsonObject();
    // Before 0.3.1 every setting lived in the hosts file: keep them, now local.
    if (!m_local.contains("shareSettings") && !m_local.contains("settings") && !m_store.settings().isEmpty()) {
        m_local["settings"] = QJsonObject::fromVariantMap(m_store.settings());
        writeLocal();
    }
}

bool Backend::writeLocal() {
    QDir().mkpath(m_configDirectory);
    QSaveFile local(localSettingsPath());
    if (!local.open(QIODevice::WriteOnly) || local.write(QJsonDocument(m_local).toJson()) < 0 || !local.commit()) {
        say(tr("Could not save %1.").arg(localSettingsPath()));
        return false;
    }
    QFile::setPermissions(localSettingsPath(), QFile::ReadOwner | QFile::WriteOwner);
    return true;
}

QString Backend::saveHost(const QVariantMap &host) {
    const QString id = m_store.saveHost(host);
    if (id.isEmpty()) {
        say(m_store.error().isEmpty() ? tr("A host needs an address.") : m_store.error());
        return id;
    }
    // Options Ji won't pass on stay in the host as typed, and are named here.
    QStringList dropped;
    Connector::safeOptions(host.value("protocol").toString(), host.value("options").toString(),
                           Connector::OptionUse::Connect, &dropped);
    if (!dropped.isEmpty())
        say(tr("Saved. Ji leaves out these options, which could run commands or weaken a check: %1").arg(dropped.join(' ')));
    return id;
}

bool Backend::removeHost(const QString &id) {
    forgetPassword(id);
    m_history.clear(id);
    return m_store.removeHost(id);
}

bool Backend::saveTag(const QString &name, const QString &slot, const QString &oldName) {
    return m_store.saveTag(name, slot, oldName);
}

bool Backend::removeTag(const QString &name) { return m_store.removeTag(name); }

QString Backend::tagColor(const QString &name) const {
    for (const auto &t : m_store.tags())
        if (t.toMap().value("name").toString() == name)
            return t.toMap().value("color").toString();
    return "accent";
}

bool Backend::setSetting(const QString &key, const QVariant &value) {
    if (key == "shareSettings") {
        const bool share = value.toBool();
        if (share == sharesSettings())
            return true;
        // The settings in use carry over: turning sharing on hands this
        // machine's settings to the shared file; turning it off keeps a copy here.
        const QVariantMap current = settings();
        m_local["shareSettings"] = share;
        if (share) {
            for (auto it = current.begin(); it != current.end(); ++it)
                if (it.key() != "shareSettings")
                    m_store.setSetting(it.key(), it.value());
        } else {
            QVariantMap copy = current;
            copy.remove("shareSettings");
            m_local["settings"] = QJsonObject::fromVariantMap(copy);
        }
        const bool ok = writeLocal();
        emit changed();
        return ok;
    }
    if (sharesSettings())
        return m_store.setSetting(key, value);
    QJsonObject s = m_local.value("settings").toObject();
    s[key] = QJsonValue::fromVariant(value);
    m_local["settings"] = s;
    const bool ok = writeLocal();
    emit changed();
    return ok;
}

void Backend::say(const QString &message, const QString &installCommand, bool isError) {
    m_message = message;
    m_installCommand = installCommand;
    m_isError = isError;
    emit messageChanged();
}

void Backend::clearMessage() { say({}, {}, false); }

// FreeRDP 3 tries Kerberos before NTLM, and a stock /etc/krb5.conf can stall
// each attempt for many seconds. A realm-less config of Ji's own avoids it
// (the same fix Omarchy's Windows VM launcher uses).
QString Backend::krb5Config() const {
    const QString path = m_configDirectory + "/krb5.conf";
    if (!QFile::exists(path)) {
        QDir().mkpath(QFileInfo(path).absolutePath());
        QFile f(path);
        if (f.open(QIODevice::WriteOnly))
            f.write("[libdefaults]\n  dns_lookup_kdc = false\n  dns_lookup_realm = false\n");
        f.close();
        QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner);
    }
    return path;
}

bool Backend::connectHost(const QString &id) {
    const QVariantMap h = m_store.host(id);
    if (h.isEmpty()) {
        say(tr("That host is gone."));
        return false;
    }
    return connectVariant(h);
}

// The options every RDP host gets: the person's own line, then how long to
// wait for a slow machine to set up its desktop (Settings, in seconds; FreeRDP
// takes milliseconds). A host's own /timeout comes later and wins.
QString Backend::rdpDefaults() const {
    QString options = settings().value("rdpOptions").toString();
    const int wait = settings().value("rdpWaitSeconds").toInt();
    if (wait > 0)
        options += QString(" /timeout:%1").arg(wait * 1000);
    return options;
}

QStringList Backend::rdpEmbedArguments(const QVariantMap &h) {
    if (h.value("id").toString().isEmpty()) {
        say(tr("Save %1 as a host first, so its password can go in the keyring.").arg(h.value("name").toString()));
        return {};
    }
    if (!hasPassword(h.value("id").toString())) {
        say(tr("No saved password for %1. Save one to connect.").arg(h.value("name").toString()));
        emit passwordNeeded(h.value("id").toString());
        return {};
    }
    // The same Kerberos settings xfreerdp3 gets (no DNS lookups for a KDC).
    qputenv("KRB5_CONFIG", krb5Config().toUtf8());
    return Connector::rdpArguments(h, rdpDefaults());
}

bool Backend::connectVariant(const QVariantMap &h) {
    // Pop out to a custom external app (Settings): that app's command for this type.
    const QString protocol = h.value("protocol").toString();
    const QString custom = settings().value("externalApp").toString() == "custom"
                           ? settings().value("customApps").toMap().value(protocol).toString().trimmed() : QString();
    // FreeRDP's error log goes in the private runtime folder, which clears at logout.
    // A custom app writes no such log, so there is nothing to watch.
    QString logPath = "/dev/null";
    if (protocol == "rdp" && custom.isEmpty()) {
        QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        if (runtime.isEmpty())
            runtime = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
        QDir().mkpath(runtime + "/ji");
        logPath = runtime + "/ji/" + QUuid::createUuid().toString(QUuid::WithoutBraces) + ".log";
    }
    const Launch l = Connector::command(h, rdpDefaults(), krb5Config(), logPath, custom);
    if (!l.missingTool.isEmpty()) {
        say(tr("%1 is not installed, so %2 can't open.").arg(l.missingTool, h.value("name").toString()),
            l.package.isEmpty() ? QString() : QString("omarchy-pkg-add %1").arg(l.package));
        return false;
    }

    // FreeRDP can only ask for a missing password in a terminal, and Ji
    // starts it without one, so it would quit silently. Ask here instead.
    if (custom.isEmpty() && h.value("protocol").toString() == "rdp" && h.value("id").toString().isEmpty()) {
        say(tr("Save %1 as a host first, so its password can go in the keyring.").arg(h.value("name").toString()));
        return false;
    }
    if (custom.isEmpty() && h.value("protocol").toString() == "rdp" && !hasPassword(h.value("id").toString())) {
        say(tr("No saved password for %1. Save one to connect.").arg(h.value("name").toString()));
        emit passwordNeeded(h.value("id").toString());
        return false;
    }

    // Omarchy starts apps through uwsm so each runs in its own scope and
    // outlives Ji; elsewhere a plain detached process does the same job.
    QString program = l.program;
    QStringList arguments = l.arguments;
    // A saved SSH password: ssh runs under a small sh that sets SSH_ASKPASS.
    if (custom.isEmpty() && protocol == "ssh") {
        const QStringList ask = sshAskpass(h);
        const int at = arguments.indexOf("--");
        if (!ask.isEmpty() && at >= 0 && arguments.value(at + 1) == "ssh") {
            arguments.removeAt(at + 1);
            const QStringList wrap{"sh", "-c",
                "export SSH_ASKPASS=\"$1\" SSH_ASKPASS_REQUIRE=force JI_ASKPASS_USER=\"$2\" JI_ASKPASS_HOST=\"$3\"; shift 3; exec ssh \"$@\"",
                "ji-ssh", ask.value(0), ask.value(1), ask.value(2)};
            for (int i = 0; i < wrap.size(); ++i)
                arguments.insert(at + 1 + i, wrap.at(i));
        }
    }
    if (!QStandardPaths::findExecutable("uwsm-app").isEmpty()) {
        arguments.prepend(program);
        arguments.prepend("--");
        program = "uwsm-app";
    }
    if (!QProcess::startDetached(program, arguments)) {
        say(tr("Could not start %1.").arg(l.program));
        return false;
    }

    // A quick connection from the start page has no id and is not saved.
    if (!h.value("id").toString().isEmpty())
        markUsed(h.value("id").toString());
    say(tr("Opening %1…").arg(h.value("name").toString()), {}, false);
    QString historyId;
    if (!h.value("id").toString().isEmpty())
        historyId = historyStart(h.value("id").toString(), h.value("name").toString(), h.value("protocol").toString());
    if (logPath != "/dev/null") {
        m_watches.append({h.value("name").toString(), logPath, QDateTime::currentMSecsSinceEpoch() + 30000, historyId});
        m_watchTimer.start();
    } else if (!historyId.isEmpty()) {
        // An outside window Ji can't follow: record that it opened.
        m_history.finish(historyId, "opened");
    }
    return true;
}

QStringList Backend::sshArguments(const QVariantMap &host) const { return Connector::sshArguments(host); }

void Backend::readStats(const QVariantMap &host) {
    const QString id = host.value("id").toString();
    if (id.isEmpty() || m_reading.contains(id) || host.value("protocol").toString() != "ssh")
        return;
    m_reading << id;
    auto *p = new QProcess(this);
    // A host with a saved password reads through the same SSH_ASKPASS helper
    // as its sessions; any other host reads with keys only (BatchMode).
    const QStringList ask = sshAskpass(host);
    QStringList args{"-o", "ConnectTimeout=5", "-T"};
    if (ask.isEmpty()) {
        args.prepend("BatchMode=yes");
        args.prepend("-o");
    } else {
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert("SSH_ASKPASS", ask.value(0));
        env.insert("SSH_ASKPASS_REQUIRE", "force");
        env.insert("JI_ASKPASS_USER", ask.value(1));
        env.insert("JI_ASKPASS_HOST", ask.value(2));
        p->setProcessEnvironment(env);
        args << "-o" << "NumberOfPasswordPrompts=1";
    }
    args << Connector::sshArguments(host, Connector::OptionUse::Stats) << Connector::statsScript();
    connect(p, &QProcess::finished, this, [this, p, id](int code, QProcess::ExitStatus status) {
        m_reading.removeAll(id);
        QVariantMap stats;
        if (status == QProcess::NormalExit && code == 0) {
            stats = Connector::parseStats(QString::fromUtf8(p->readAllStandardOutput()));
        } else {
            const QString err = QString::fromUtf8(p->readAllStandardError());
            stats["error"] = err.contains("Permission denied") ? "key"
                           : err.contains("Host key verification failed") ? "hostkey"
                           : (err.contains("timed out") || err.contains("No route") || err.contains("refused")
                              || err.contains("Could not resolve")) ? "unreachable" : "other";
            stats["detail"] = err.trimmed().section('\n', -1);
        }
        p->deleteLater();
        emit statsRead(id, stats);
    });
    // A server that hangs or never stops talking can't keep this going: the
    // read ends after 15 seconds or 1 MB (security review, 2026-12-04).
    connect(p, &QProcess::readyReadStandardOutput, p, [p] {
        if (p->bytesAvailable() > 1024 * 1024)
            p->kill();
    });
    QTimer::singleShot(15000, p, [p] { p->kill(); });
    p->start("ssh", args);
}

QStringList Backend::publicKeys() const {
    const QDir dir(QDir::homePath() + "/.ssh");
    QStringList out;
    for (const QString &name : dir.entryList({"*.pub"}, QDir::Files, QDir::Name))
        out << dir.filePath(name);
    return out;
}

QString Backend::sshCommand(const QString &id) const { return Connector::sshCommand(m_store.host(id)); }

QVariantMap Backend::parseQuick(const QString &text) const { return Connector::parseQuick(text); }

bool Backend::sshClientMissing() {
    if (!QStandardPaths::findExecutable("ssh").isEmpty())
        return false;
    say(tr("ssh is not installed."), "omarchy-pkg-add openssh");
    return true;
}

void Backend::markUsed(const QString &id) {
    QVariantMap h = m_store.host(id);
    if (h.isEmpty())
        return;
    h["lastUsed"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
    m_store.saveHost(h);
}

QString Backend::duplicateHost(const QString &id) {
    QVariantMap h = m_store.host(id);
    if (h.isEmpty())
        return {};
    h.remove("id");
    h["lastUsed"] = QString();
    h["name"] = tr("%1 copy").arg(h.value("name").toString());
    return m_store.saveHost(h);
}

void Backend::copyText(const QString &text) {
    QGuiApplication::clipboard()->setText(text);
    say(tr("Copied."), {}, false);
}

QString Backend::historyStart(const QString &hostId, const QString &name, const QString &protocol) {
    return m_history.start(hostId, name, protocol);
}

void Backend::historyConnected(const QString &entryId) {
    if (!entryId.isEmpty())
        m_history.connected(entryId);
}

bool Backend::takeUpMark(const QString &file) const {
    if (!QFile::exists(file))
        return false;
    QFile::remove(file);
    return true;
}

void Backend::historyFinish(const QString &entryId, const QString &outcome, const QString &detail) {
    m_history.finish(entryId, outcome, detail);
}

QString Backend::newExitFile() const {
    QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (runtime.isEmpty())
        runtime = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    QDir().mkpath(runtime + "/ji");
    return runtime + "/ji/" + QUuid::createUuid().toString(QUuid::WithoutBraces) + ".exit";
}

int Backend::takeExitCode(const QString &file) const {
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly))
        return -1;
    bool ok = false;
    const int code = QString::fromUtf8(f.readAll()).trimmed().toInt(&ok);
    f.close();
    QFile::remove(file);
    return ok ? code : -1;
}

bool Backend::toggleFavorite(const QString &id) {
    QVariantMap h = m_store.host(id);
    if (h.isEmpty())
        return false;
    h["favorite"] = !h.value("favorite").toBool();
    return !m_store.saveHost(h).isEmpty();
}

bool Backend::moveHost(const QString &id, const QString &folder) {
    QVariantMap h = m_store.host(id);
    if (h.isEmpty())
        return false;
    h["folder"] = folder;
    return !m_store.saveHost(h).isEmpty();
}

QString Backend::connectionsFolder() const { return QFileInfo(m_store.path()).absolutePath(); }

QString Backend::localSettingsPath() const { return m_configDirectory + "/local.json"; }

QVariantMap Backend::inspectFolder(const QString &folder) const {
    QVariantMap out{{"exists", QFileInfo(folder).isDir()}, {"same", QFileInfo(folder) == QFileInfo(connectionsFolder())}};
    HostStore there(folder + "/hosts.json");
    out["hasFile"] = QFile::exists(folder + "/hosts.json");
    out["count"] = there.hosts().size();
    out["error"] = there.error();
    return out;
}

bool Backend::setConnectionsFolder(const QString &folder, const QString &how) {
    if (!QFileInfo(folder).isDir()) {
        say(tr("%1 is not a folder.").arg(folder));
        return false;
    }
    const QString target = folder + "/hosts.json";
    const QString old = m_store.path();
    if (QFileInfo(target) == QFileInfo(old))
        return true;
    if (how == "move") {
        if (QFile::exists(target)) {
            say(tr("%1 already has a hosts file. Use it, or pick another folder.").arg(folder));
            return false;
        }
        if (QFile::exists(old) && !QFile::copy(old, target)) {
            say(tr("Could not copy the hosts file to %1.").arg(folder));
            return false;
        }
        QFile::setPermissions(target, QFile::ReadOwner | QFile::WriteOwner);
    } else if (how == "use") {
        if (!QFile::exists(target)) {
            say(tr("There is no hosts file in %1.").arg(folder));
            return false;
        }
    } else if (how != "empty") {
        return false;
    }
    // Remember the folder on this machine only.
    m_local["connectionsFolder"] = folder;
    if (!writeLocal())
        return false;
    m_store.setPath(target);
    // The old file goes only after the copy is in use.
    if (how == "move" && QFile::exists(old) && m_store.error().isEmpty())
        QFile::remove(old);
    say(tr("Connections now live in %1.").arg(folder), {}, false);
    return true;
}

bool Backend::exportTo(const QString &file, bool withSettings) {
    // The hosts, folders and tags always; the settings in use only when asked.
    QJsonObject root = QJsonDocument::fromJson(m_store.document()).object();
    root.remove("settings");
    if (withSettings) {
        QVariantMap s = settings();
        s.remove("shareSettings");
        root["settings"] = QJsonObject::fromVariantMap(s);
    }
    QSaveFile out(file);
    if (!out.open(QIODevice::WriteOnly) || out.write(QJsonDocument(root).toJson(QJsonDocument::Indented)) < 0 || !out.commit()) {
        say(tr("Could not write %1.").arg(file));
        return false;
    }
    say(tr("Exported to %1.").arg(file), {}, false);
    return true;
}

int Backend::importFrom(const QString &file) {
    QString error;
    const int added = m_store.importFile(file, &error);
    if (added < 0)
        say(error);
    else
        say(tr("Imported %n new hosts.", "", added) + (error.isEmpty() ? QString() : " " + error), {}, false);
    return added;
}

bool Backend::exportSshConfig(const QString &file) {
    QSaveFile out(file);
    if (!out.open(QIODevice::WriteOnly) || out.write(HostStore::toSshConfig(m_store.hosts()).toUtf8()) < 0 || !out.commit()) {
        say(tr("Could not write %1.").arg(file));
        return false;
    }
    say(tr("Exported the SSH hosts to %1.").arg(file), {}, false);
    return true;
}

int Backend::exportRdpFiles(const QString &folder) {
    int written = 0;
    for (const auto &v : m_store.hosts()) {
        const QVariantMap h = v.toMap();
        if (h.value("protocol").toString() != "rdp")
            continue;
        // A safe file name, never over an existing file.
        QString base = h.value("name").toString();
        base.replace(QRegularExpression("[/\\\\:*?\"<>|]"), "-");
        if (base.trimmed().isEmpty())
            base = h.value("address").toString();
        QString path = folder + "/" + base + ".rdp";
        for (int n = 2; QFileInfo::exists(path); ++n)
            path = folder + "/" + base + " (" + QString::number(n) + ").rdp";
        QSaveFile out(path);
        if (out.open(QIODevice::WriteOnly) && out.write(HostStore::toRdpFile(h).toUtf8()) >= 0 && out.commit())
            ++written;
    }
    say(tr("Exported %n RDP hosts as .rdp files.", "", written), {}, false);
    return written;
}

QString Backend::sshConfigPath() const { return QDir::homePath() + "/.ssh/config"; }

bool Backend::copyFromTerminal(QObject *terminal) {
    if (!terminal)
        return false;
    QClipboard *clipboard = QGuiApplication::clipboard();
    auto *saved = new QMimeData;
    if (const QMimeData *now = clipboard->mimeData())
        for (const QString &format : now->formats())
            saved->setData(format, now->data(format));
    const QString marker = "ji-" + QUuid::createUuid().toString(QUuid::WithoutBraces);
    clipboard->setText(marker);
    QMetaObject::invokeMethod(terminal, "copyClipboard");
    if (clipboard->text() != marker) {
        delete saved;
        return true;
    }
    clipboard->setMimeData(saved);   // takes ownership
    return false;
}

// Passwords live in the desktop keyring (libsecret), never in hosts.json.
// secret-tool reads the password on stdin, so it never shows in a process list.
bool Backend::hasPassword(const QString &id) const {
    const QVariantMap h = m_store.host(id);
    if (h.isEmpty() || QStandardPaths::findExecutable("secret-tool").isEmpty())
        return false;
    QProcess p;
    p.start("secret-tool", {"lookup", "service", "ji", "protocol", h.value("protocol").toString(),
                            "host", h.value("address").toString(), "user", h.value("user").toString()});
    p.waitForFinished(3000);
    return p.exitCode() == 0 && !p.readAllStandardOutput().isEmpty();
}

// A saved SSH password reaches ssh through SSH_ASKPASS (ssh(1)): a small helper
// reads it from the keyring and answers only this host's password prompt. Only
// when the host key is already in known_hosts: with SSH_ASKPASS_REQUIRE=force
// every prompt goes to the helper, and a new host key must still be confirmed
// by the person in the terminal, so the first connection asks as usual.
QStringList Backend::sshAskpass(const QVariantMap &host) const {
    const QString id = host.value("id").toString();
    if (id.isEmpty() || m_store.host(id).value("protocol").toString() != "ssh" || !hasPassword(id))
        return {};
    QString helper = "/usr/lib/ji/ji-askpass";
    if (!QFileInfo(helper).isExecutable())
        helper = QCoreApplication::applicationDirPath() + "/../scripts/ji-askpass";
    if (!QFileInfo(helper).isExecutable())
        return {};
    const QString address = host.value("address").toString();
    const int port = host.value("port").toInt();
    const QString key = (port > 0 && port != 22) ? QString("[%1]:%2").arg(address).arg(port) : address;
    QProcess p;
    p.start("ssh-keygen", {"-F", key});
    p.waitForFinished(3000);
    if (p.exitStatus() != QProcess::NormalExit || p.exitCode() != 0)
        return {};
    return {QFileInfo(helper).canonicalFilePath(), host.value("user").toString(), address};
}

bool Backend::storePassword(const QString &id, const QString &password) {
    const QVariantMap h = m_store.host(id);
    if (h.isEmpty() || password.isEmpty())
        return false;
    if (QStandardPaths::findExecutable("secret-tool").isEmpty()) {
        say(tr("secret-tool is not installed, so passwords can't be saved."), "omarchy-pkg-add libsecret");
        return false;
    }
    QProcess p;
    p.start("secret-tool", {"store", QString("--label=Ji %1").arg(h.value("name").toString()),
                            "service", "ji", "protocol", h.value("protocol").toString(),
                            "host", h.value("address").toString(), "user", h.value("user").toString()});
    p.waitForStarted(3000);
    p.write(password.toUtf8());
    p.closeWriteChannel();
    p.waitForFinished(10000);
    const bool ok = p.exitStatus() == QProcess::NormalExit && p.exitCode() == 0;
    if (ok)
        say(tr("Password saved in the keyring."), {}, false);
    else
        say(tr("The keyring did not take the password."));
    return ok;
}

bool Backend::forgetPassword(const QString &id) {
    const QVariantMap h = m_store.host(id);
    if (h.isEmpty() || QStandardPaths::findExecutable("secret-tool").isEmpty())
        return false;
    QProcess p;
    p.start("secret-tool", {"clear", "service", "ji", "protocol", h.value("protocol").toString(),
                            "host", h.value("address").toString(), "user", h.value("user").toString()});
    p.waitForFinished(3000);
    return p.exitCode() == 0;
}
