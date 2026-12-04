#include "hoststore.h"
#include "connector.h"
#include "readlimit.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QMap>
#include <QSet>
#include <QUuid>
#include <algorithm>

HostStore::HostStore(const QString &path, QObject *parent)
    : QObject(parent),
      m_path(path.isEmpty()
                 ? QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/ji/hosts.json"
                 : path) {
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(120);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_debounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
    connect(&m_debounce, &QTimer::timeout, this, [this] {
        if (m_saving)
            return;
        const QJsonObject before = m_root;
        load();
        if (m_root != before)
            emit changed();
    });
    load();
}

int HostStore::defaultPort(const QString &protocol) {
    if (protocol == "rdp") return 3389;
    if (protocol == "vnc") return 5900;
    if (protocol == "spice") return 5900;
    return 22;
}

// Fills in every field a host has, so the rest of the app never checks for
// missing keys, and drops anything the app does not know.
QVariantMap HostStore::normalizedHost(const QVariantMap &in) {
    static const QStringList protocols{"ssh", "rdp", "vnc", "spice"};
    QVariantMap h;
    h["id"] = in.value("id").toString();
    h["name"] = in.value("name").toString().trimmed();
    const QString protocol = in.value("protocol").toString().toLower();
    h["protocol"] = protocols.contains(protocol) ? protocol : QStringLiteral("ssh");
    h["address"] = in.value("address").toString().trimmed();
    const int port = in.value("port").toInt();
    h["port"] = port > 0 && port < 65536 ? port : defaultPort(h["protocol"].toString());
    h["user"] = in.value("user").toString().trimmed();
    QStringList tags = in.value("tags").toStringList();
    for (auto &t : tags) t = t.trimmed();
    tags.removeAll(QString());
    tags.removeDuplicates();
    h["tags"] = tags;
    h["color"] = in.value("color").toString();
    // Where the host's color comes from (0.8 layered settings): "" inherits
    // from its folders and then the app; "pick" uses `color`.
    static const QStringList colorFroms{"type", "folder", "firsttag", "env", "pick"};
    const QString colorFrom = in.value("colorFrom").toString();
    h["colorFrom"] = colorFroms.contains(colorFrom) ? colorFrom : QString();
    h["options"] = in.value("options").toString().trimmed();
    h["notes"] = in.value("notes").toString();
    h["lastUsed"] = in.value("lastUsed").toString();
    h["favorite"] = in.value("favorite").toBool();
    QString folder = in.value("folder").toString().trimmed();
    while (folder.contains("//")) folder.replace("//", "/");
    if (folder.startsWith('/')) folder.remove(0, 1);
    if (folder.endsWith('/')) folder.chop(1);
    h["folder"] = folder;
    h["openIn"] = in.value("openIn").toString() == "window" ? "window" : in.value("openIn").toString() == "tab" ? "tab" : "";
    // RDP display: resolution (follow the window, match the screen, or a
    // custom size), scaling (fit, stretch, 1:1) and remote text size in percent.
    const QString resolution = in.value("rdpResolution").toString();
    h["rdpResolution"] = resolution == "screen" || resolution == "custom" ? resolution : QStringLiteral("window");
    const int w = in.value("rdpWidth").toInt(), ht = in.value("rdpHeight").toInt();
    h["rdpWidth"] = w >= 200 && w <= 8192 ? w : 0;
    h["rdpHeight"] = ht >= 200 && ht <= 8192 ? ht : 0;
    const QString scaling = in.value("rdpScaling").toString();
    h["rdpScaling"] = scaling == "stretch" || scaling == "actual" ? scaling : QStringLiteral("fit");
    const int text = in.value("rdpTextScale").toInt();
    h["rdpTextScale"] = text >= 100 && text <= 500 ? text : 100;
    if (h["name"].toString().isEmpty())
        h["name"] = h["address"];
    return h;
}

void HostStore::load() {
    m_error.clear();
    QFile file(m_path);
    if (!file.exists()) {
        m_root = QJsonObject{{"version", 1}, {"hosts", QJsonArray()}, {"tags", QJsonArray()},
                             {"settings", QJsonObject()}};
        watch();
        return;
    }
    if (!file.open(QIODevice::ReadOnly)) {
        m_error = tr("Could not read %1").arg(m_path);
        watch();
        return;
    }
    bool tooBig = false;
    const QByteArray data = ReadLimit::read(file, ReadLimit::hostsFile, &tooBig);
    if (tooBig) {
        // Keep what was loaded before, and never save over it (see save()).
        m_error = tr("%1 is larger than 5 MB, so Ji did not read it.").arg(m_path);
        watch();
        return;
    }
    QJsonParseError parse;
    const auto doc = QJsonDocument::fromJson(data, &parse);
    if (parse.error != QJsonParseError::NoError || !doc.isObject()) {
        // Keep what was loaded before rather than wiping it, and say why.
        m_error = tr("%1 is not valid JSON: %2").arg(m_path, parse.errorString());
        watch();
        return;
    }
    m_root = doc.object();
    watch();
}

void HostStore::watch() {
    const auto paths = m_watcher.files() + m_watcher.directories();
    if (!paths.isEmpty())
        m_watcher.removePaths(paths);
    const QString dir = QFileInfo(m_path).absolutePath();
    if (QFileInfo::exists(dir))
        m_watcher.addPath(dir);
    if (QFileInfo::exists(m_path))
        m_watcher.addPath(m_path);
}

bool HostStore::save() {
    if (!m_error.isEmpty() && QFile::exists(m_path)) {
        // The file on disk is broken; never overwrite the user's own edits.
        return false;
    }
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    m_saving = true;
    QSaveFile file(m_path);
    bool ok = file.open(QIODevice::WriteOnly)
              && file.write(QJsonDocument(m_root).toJson(QJsonDocument::Indented)) >= 0
              && file.commit();
    m_saving = false;
    if (ok) {
        QFile::setPermissions(m_path, QFile::ReadOwner | QFile::WriteOwner);
        watch();
        emit changed();
    } else {
        m_error = tr("Could not save %1").arg(m_path);
        emit changed();
    }
    return ok;
}

QVariantList HostStore::hosts() const {
    QVariantList list;
    for (const auto &value : m_root.value("hosts").toArray())
        list << normalizedHost(value.toObject().toVariantMap());
    std::sort(list.begin(), list.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("name").toString().compare(b.toMap().value("name").toString(), Qt::CaseInsensitive) < 0;
    });
    return list;
}

// One tag per connection type is always there, so the sidebar's type
// filters can take their color. Their color can change; their name can't,
// and they can't be removed. Until changed they live only here, not in the file.
const QList<QPair<QString, QString>> &HostStore::builtinTags() {
    static const QList<QPair<QString, QString>> list{
        {"ssh", "green"}, {"rdp", "blue"}, {"vnc", "magenta"}, {"spice", "orange"}};
    return list;
}

bool HostStore::isBuiltinTag(const QString &name) {
    for (const auto &t : builtinTags())
        if (t.first == name)
            return true;
    return false;
}

QVariantList HostStore::tags() const {
    QVariantList list;
    QStringList seen;
    for (const auto &value : m_root.value("tags").toArray()) {
        const auto o = value.toObject();
        const QString name = o.value("name").toString();
        if (!name.isEmpty()) {
            list << QVariantMap{{"name", name}, {"color", o.value("color").toString()}, {"builtin", isBuiltinTag(name)}};
            seen << name;
        }
    }
    for (const auto &t : builtinTags())
        if (!seen.contains(t.first))
            list << QVariantMap{{"name", t.first}, {"color", t.second}, {"builtin", true}};
    // The built-in ones first, in their own order (ssh, rdp, vnc, spice), then
    // the user's own in the order they set (dragged in Settings), as stored.
    auto rank = [](const QVariant &v) {
        const QString name = v.toMap().value("name").toString();
        for (int i = 0; i < builtinTags().size(); ++i)
            if (builtinTags().at(i).first == name)
                return i;
        return int(builtinTags().size());
    };
    std::stable_sort(list.begin(), list.end(), [&rank](const QVariant &a, const QVariant &b) {
        return rank(a) < rank(b);
    });
    return list;
}

// Moves one of the user's own tags to place `to` among their own tags.
bool HostStore::moveTag(const QString &name, int to) {
    if (isBuiltinTag(name))
        return false;
    const QJsonArray tagsArray = m_root.value("tags").toArray();
    QJsonArray builtin;
    QList<QJsonObject> own;
    int from = -1;
    for (const auto &v : tagsArray) {
        const QJsonObject o = v.toObject();
        if (isBuiltinTag(o.value("name").toString())) {
            builtin.append(o);
        } else {
            if (o.value("name").toString() == name)
                from = int(own.size());
            own << o;
        }
    }
    if (from < 0)
        return false;
    to = std::clamp(to, 0, int(own.size()) - 1);
    if (to == from)
        return true;
    own.move(from, to);
    QJsonArray out = builtin;
    for (const auto &o : own)
        out.append(o);
    m_root["tags"] = out;
    return save();
}

QVariantMap HostStore::host(const QString &id) const {
    for (const auto &h : hosts())
        if (h.toMap().value("id").toString() == id)
            return h.toMap();
    return {};
}

QVariantMap HostStore::findHost(const QString &key) const {
    for (const auto &h : hosts()) {
        const auto m = h.toMap();
        if (m.value("id").toString() == key || m.value("name").toString().compare(key, Qt::CaseInsensitive) == 0)
            return m;
    }
    for (const auto &h : hosts())
        if (h.toMap().value("address").toString().compare(key, Qt::CaseInsensitive) == 0)
            return h.toMap();
    return {};
}

QString HostStore::saveHost(const QVariantMap &input) {
    QVariantMap h = normalizedHost(input);
    if (h.value("address").toString().isEmpty())
        return {};
    if (h.value("id").toString().isEmpty())
        h["id"] = QUuid::createUuid().toString(QUuid::WithoutBraces);

    QJsonArray hostsArray = m_root.value("hosts").toArray();
    bool replaced = false;
    for (int i = 0; i < hostsArray.size(); ++i) {
        if (hostsArray.at(i).toObject().value("id").toString() == h.value("id").toString()) {
            hostsArray.replace(i, QJsonObject::fromVariantMap(h));
            replaced = true;
            break;
        }
    }
    if (!replaced)
        hostsArray.append(QJsonObject::fromVariantMap(h));
    m_root["hosts"] = hostsArray;

    // A tag typed on a host becomes a known tag, colored with the accent until changed.
    QJsonArray tagsArray = m_root.value("tags").toArray();
    for (const auto &tag : h.value("tags").toStringList()) {
        const bool known = std::any_of(tagsArray.begin(), tagsArray.end(), [&](const QJsonValue &v) {
            return v.toObject().value("name").toString() == tag;
        });
        if (!known)
            tagsArray.append(QJsonObject{{"name", tag}, {"color", "accent"}});
    }
    m_root["tags"] = tagsArray;
    return save() ? h.value("id").toString() : QString();
}

bool HostStore::removeHost(const QString &id) {
    QJsonArray hostsArray = m_root.value("hosts").toArray();
    for (int i = 0; i < hostsArray.size(); ++i) {
        if (hostsArray.at(i).toObject().value("id").toString() == id) {
            hostsArray.removeAt(i);
            m_root["hosts"] = hostsArray;
            return save();
        }
    }
    return false;
}

bool HostStore::saveTag(const QString &rawName, const QString &slot, const QString &oldName) {
    const QString name = rawName.trimmed();
    if (name.isEmpty())
        return false;
    // A built-in tag keeps its name; another tag can't take one.
    if (!oldName.isEmpty() && oldName != name && (isBuiltinTag(oldName) || isBuiltinTag(name)))
        return false;
    QJsonArray tagsArray = m_root.value("tags").toArray();
    const QString match = oldName.isEmpty() ? name : oldName;
    bool found = false;
    for (int i = 0; i < tagsArray.size(); ++i) {
        if (tagsArray.at(i).toObject().value("name").toString() == match) {
            tagsArray.replace(i, QJsonObject{{"name", name}, {"color", slot}});
            found = true;
            break;
        }
    }
    if (!found)
        tagsArray.append(QJsonObject{{"name", name}, {"color", slot}});
    m_root["tags"] = tagsArray;

    // A rename follows through to every host that carries the tag.
    if (!oldName.isEmpty() && oldName != name) {
        QJsonArray hostsArray = m_root.value("hosts").toArray();
        for (int i = 0; i < hostsArray.size(); ++i) {
            QJsonObject o = hostsArray.at(i).toObject();
            QStringList t = o.value("tags").toVariant().toStringList();
            if (t.contains(oldName)) {
                t.replaceInStrings(QRegularExpression("^" + QRegularExpression::escape(oldName) + "$"), name);
                t.removeDuplicates();
                o["tags"] = QJsonArray::fromStringList(t);
                hostsArray.replace(i, o);
            }
        }
        m_root["hosts"] = hostsArray;
        QJsonArray folderArray = m_root.value("folders").toArray();
        for (int i = 0; i < folderArray.size(); ++i) {
            QJsonObject o = folderArray.at(i).toObject();
            QStringList t = o.value("tags").toVariant().toStringList();
            if (t.contains(oldName)) {
                t.replaceInStrings(QRegularExpression("^" + QRegularExpression::escape(oldName) + "$"), name);
                t.removeDuplicates();
                o["tags"] = QJsonArray::fromStringList(t);
                folderArray.replace(i, o);
            }
        }
        m_root["folders"] = folderArray;
    }
    return save();
}

bool HostStore::removeTag(const QString &name) {
    if (isBuiltinTag(name))
        return false;
    QJsonArray tagsArray = m_root.value("tags").toArray();
    for (int i = tagsArray.size() - 1; i >= 0; --i)
        if (tagsArray.at(i).toObject().value("name").toString() == name)
            tagsArray.removeAt(i);
    m_root["tags"] = tagsArray;
    QJsonArray hostsArray = m_root.value("hosts").toArray();
    for (int i = 0; i < hostsArray.size(); ++i) {
        QJsonObject o = hostsArray.at(i).toObject();
        QStringList t = o.value("tags").toVariant().toStringList();
        if (t.removeAll(name)) {
            o["tags"] = QJsonArray::fromStringList(t);
            hostsArray.replace(i, o);
        }
    }
    m_root["hosts"] = hostsArray;
    QJsonArray folderArray = m_root.value("folders").toArray();
    for (int i = 0; i < folderArray.size(); ++i) {
        QJsonObject o = folderArray.at(i).toObject();
        QStringList t = o.value("tags").toVariant().toStringList();
        if (t.removeAll(name)) {
            o["tags"] = QJsonArray::fromStringList(t);
            folderArray.replace(i, o);
        }
    }
    m_root["folders"] = folderArray;
    return save();
}

void HostStore::setPath(const QString &path) {
    if (path == m_path)
        return;
    m_path = path;
    load();
    emit changed();
}

QByteArray HostStore::document() const { return QJsonDocument(m_root).toJson(QJsonDocument::Indented); }

QVariantList HostStore::folders() const {
    // Every folder named by a host or listed on its own, with its parents.
    QMap<QString, QString> all;
    QMap<QString, QStringList> tags;
    QMap<QString, QPair<QString, QString>> hostColor;   // for its hosts: where from, and the picked slot
    for (const auto &v : m_root.value("folders").toArray()) {
        const auto o = v.toObject();
        if (!o.value("path").toString().isEmpty()) {
            all.insert(o.value("path").toString(), o.value("color").toString());
            tags.insert(o.value("path").toString(), o.value("tags").toVariant().toStringList());
            hostColor.insert(o.value("path").toString(), {o.value("hostColorFrom").toString(), o.value("hostColor").toString()});
        }
    }
    for (const auto &v : hosts()) {
        const QString f = v.toMap().value("folder").toString();
        if (!f.isEmpty() && !all.contains(f))
            all.insert(f, QString());
    }
    for (const QString &path : all.keys()) {
        QStringList parts = path.split('/');
        while (parts.size() > 1) {
            parts.removeLast();
            if (!all.contains(parts.join('/')))
                all.insert(parts.join('/'), QString());
        }
    }
    QVariantList list;
    for (auto it = all.begin(); it != all.end(); ++it)
        list << QVariantMap{{"path", it.key()}, {"name", it.key().section('/', -1)},
                            {"depth", it.key().count('/')}, {"color", it.value()},
                            {"tags", tags.value(it.key())},
                            {"hostColorFrom", hostColor.value(it.key()).first},
                            {"hostColor", hostColor.value(it.key()).second}};
    return list;
}

QString HostStore::folderColor(const QString &path) const {
    QString p = path;
    while (!p.isEmpty()) {
        for (const auto &v : m_root.value("folders").toArray()) {
            const auto o = v.toObject();
            if (o.value("path").toString() == p && !o.value("color").toString().isEmpty())
                return o.value("color").toString();
        }
        p = p.contains('/') ? p.section('/', 0, -2) : QString();
    }
    return {};
}

bool HostStore::saveFolder(const QString &rawPath, const QString &slot, const QString &oldPath) {
    QString path = rawPath.trimmed();
    path.replace(QRegularExpression("/+"), "/");
    if (path.startsWith('/')) path.remove(0, 1);
    if (path.endsWith('/')) path.chop(1);
    if (path.isEmpty())
        return false;
    if (!oldPath.isEmpty() && path != oldPath) {
        // A folder can't move inside itself, nor onto a folder that is already there.
        if (path.startsWith(oldPath + "/"))
            return false;
        for (const auto &f : folders())
            if (f.toMap().value("path").toString() == path)
                return false;
    }
    QJsonArray list = m_root.value("folders").toArray();
    const QString match = oldPath.isEmpty() ? path : oldPath;
    // Renaming moves the folder, its subfolders and their hosts.
    auto renamed = [&](const QString &p) {
        if (oldPath.isEmpty() || oldPath == path) return p;
        if (p == oldPath) return path;
        if (p.startsWith(oldPath + "/")) return path + p.mid(oldPath.size());
        return p;
    };
    bool found = false;
    for (int i = 0; i < list.size(); ++i) {
        QJsonObject o = list.at(i).toObject();
        const QString p = o.value("path").toString();
        if (p == match) {
            o["path"] = path;
            o["color"] = slot;
            found = true;
        } else {
            o["path"] = renamed(p);
        }
        list.replace(i, o);
    }
    if (!found)
        list.append(QJsonObject{{"path", path}, {"color", slot}});
    m_root["folders"] = list;
    QJsonArray hostsArray = m_root.value("hosts").toArray();
    for (int i = 0; i < hostsArray.size(); ++i) {
        QJsonObject o = hostsArray.at(i).toObject();
        o["folder"] = renamed(o.value("folder").toString());
        hostsArray.replace(i, o);
    }
    m_root["hosts"] = hostsArray;
    return save();
}

// Where the hosts in a folder (and its subfolders, unless they say otherwise)
// take their color from: "" inherits, else type, folder, firsttag, env or pick.
bool HostStore::setFolderHostColor(const QString &path, const QString &from, const QString &slot) {
    static const QStringList froms{"type", "folder", "firsttag", "env", "pick"};
    const QString f = froms.contains(from) ? from : QString();
    QJsonArray list = m_root.value("folders").toArray();
    bool found = false;
    for (int i = 0; i < list.size(); ++i) {
        QJsonObject o = list.at(i).toObject();
        if (o.value("path").toString() == path) {
            o["hostColorFrom"] = f;
            o["hostColor"] = f == "pick" ? slot : QString();
            list.replace(i, o);
            found = true;
        }
    }
    if (!found)
        list.append(QJsonObject{{"path", path}, {"color", QString()}, {"hostColorFrom", f},
                                {"hostColor", f == "pick" ? slot : QString()}});
    m_root["folders"] = list;
    return save();
}

// A folder's tags, in their order (the first is its primary tag).
bool HostStore::setFolderTags(const QString &path, const QStringList &rawTags) {
    QStringList tags;
    for (const auto &t : rawTags)
        if (!t.trimmed().isEmpty() && !tags.contains(t.trimmed()))
            tags << t.trimmed();
    QJsonArray list = m_root.value("folders").toArray();
    bool found = false;
    for (int i = 0; i < list.size(); ++i) {
        QJsonObject o = list.at(i).toObject();
        if (o.value("path").toString() == path) {
            o["tags"] = QJsonArray::fromStringList(tags);
            list.replace(i, o);
            found = true;
        }
    }
    if (!found)
        list.append(QJsonObject{{"path", path}, {"color", QString()}, {"tags", QJsonArray::fromStringList(tags)}});
    m_root["folders"] = list;
    // A tag typed on a folder becomes a known tag, as on a host.
    QJsonArray tagsArray = m_root.value("tags").toArray();
    for (const auto &tag : tags) {
        const bool known = isBuiltinTag(tag) || std::any_of(tagsArray.begin(), tagsArray.end(), [&](const QJsonValue &v) {
            return v.toObject().value("name").toString() == tag;
        });
        if (!known)
            tagsArray.append(QJsonObject{{"name", tag}, {"color", "accent"}});
    }
    m_root["tags"] = tagsArray;
    return save();
}

bool HostStore::removeFolder(const QString &path) {
    const QString parent = path.contains('/') ? path.section('/', 0, -2) : QString();
    auto lifted = [&](const QString &p) {
        if (p == path) return parent;
        if (p.startsWith(path + "/")) return parent.isEmpty() ? p.mid(path.size() + 1) : parent + p.mid(path.size());
        return p;
    };
    QJsonArray list;
    for (const auto &v : m_root.value("folders").toArray()) {
        QJsonObject o = v.toObject();
        if (o.value("path").toString() == path)
            continue;
        o["path"] = lifted(o.value("path").toString());
        list.append(o);
    }
    m_root["folders"] = list;
    QJsonArray hostsArray = m_root.value("hosts").toArray();
    for (int i = 0; i < hostsArray.size(); ++i) {
        QJsonObject o = hostsArray.at(i).toObject();
        o["folder"] = lifted(o.value("folder").toString());
        hostsArray.replace(i, o);
    }
    m_root["hosts"] = hostsArray;
    return save();
}

// Host blocks of an OpenSSH client config. Wildcard patterns are skipped:
// they are defaults for other hosts, not machines.
QVariantList HostStore::parseSshConfig(const QString &text) {
    QVariantList out;
    QStringList names;
    QVariantMap current;
    auto flush = [&] {
        for (const QString &n : names) {
            if (n.contains('*') || n.contains('?') || n.startsWith('!'))
                continue;
            QVariantMap h = current;
            h["name"] = n;
            if (h.value("address").toString().isEmpty())
                h["address"] = n;
            h["protocol"] = "ssh";
            out << h;
        }
        names.clear();
        current.clear();
    };
    for (QString line : text.split('\n')) {
        line = line.trimmed();
        if (line.isEmpty() || line.startsWith('#'))
            continue;
        const int cut = line.indexOf(QRegularExpression("[\\s=]"));
        if (cut < 0)
            continue;
        const QString key = line.left(cut).toLower();
        const QString value = line.mid(cut + 1).trimmed().remove(QRegularExpression("^=\\s*"));
        if (key == "host") {
            flush();
            names = value.split(QRegularExpression("\\s+"), Qt::SkipEmptyParts);
        } else if (key == "match") {
            flush();
        } else if (!names.isEmpty()) {
            if (key == "hostname") current["address"] = value;
            else if (key == "user") current["user"] = value;
            else if (key == "port") current["port"] = value.toInt();
            // Kept as ssh options, so the connection works the same way.
            else if (key == "proxyjump") current["options"] = (current.value("options").toString() + " -J " + value).trimmed();
            else if (key == "identityfile") current["options"] = (current.value("options").toString() + " -i " + value).trimmed();
        }
    }
    flush();
    return out;
}

// Microsoft's .rdp format: "name:type:value" lines (Windows writes them in
// UTF-16, other tools in UTF-8). Display settings map to Ji's choices.
QVariantMap HostStore::parseRdpFile(const QString &text, const QString &name) {
    QMap<QString, QString> p;
    for (const QString &raw : text.split('\n')) {
        const QString line = raw.trimmed();
        const int a = line.indexOf(':'), b = a < 0 ? -1 : line.indexOf(':', a + 1);
        if (b < 0)
            continue;
        p[line.left(a).trimmed().toLower()] = line.mid(b + 1).trimmed();
    }
    QString address = p.value("full address");
    if (address.isEmpty())
        return {};
    QVariantMap h;
    h["protocol"] = "rdp";
    h["name"] = name;
    int port = p.value("server port").toInt();
    // "host:port", or "[v6]:port"; a bare IPv6 address has more than one colon.
    const QRegularExpression withPort("^(\\[[^\\]]+\\]|[^:]+):(\\d+)$");
    const auto m = withPort.match(address);
    if (m.hasMatch()) {
        address = m.captured(1);
        port = m.captured(2).toInt();
    }
    address.remove('[').remove(']');
    h["address"] = address;
    if (port > 0)
        h["port"] = port;
    if (!p.value("username").isEmpty())
        h["user"] = p.value("username");
    QStringList options;
    if (!p.value("domain").isEmpty())
        options << "/d:" + p.value("domain");
    if (!p.value("gatewayhostname").isEmpty())
        options << "/g:" + p.value("gatewayhostname");
    h["options"] = options.join(' ');
    const int width = p.value("desktopwidth").toInt(), height = p.value("desktopheight").toInt();
    if (p.value("screen mode id") == "1" && width > 0 && height > 0) {
        h["rdpResolution"] = "custom";
        h["rdpWidth"] = width;
        h["rdpHeight"] = height;
    } else if (p.value("screen mode id") == "2") {
        h["rdpResolution"] = "screen";
    }
    if (p.value("smart sizing") == "1")
        h["rdpScaling"] = "fit";
    const int scale = p.value("desktopscalefactor").toInt();
    if (scale >= 100)
        h["rdpTextScale"] = scale;
    return h;
}

// Text in UTF-8, or UTF-16 with its byte-order mark (as Windows saves .rdp files).
static QString decodeText(const QByteArray &data) {
    if (data.startsWith("\xFF\xFE"))
        return QString::fromUtf16(reinterpret_cast<const char16_t *>(data.constData() + 2), (data.size() - 2) / 2);
    if (data.startsWith("\xFE\xFF")) {
        QByteArray swapped = data.mid(2);
        for (int i = 0; i + 1 < swapped.size(); i += 2)
            std::swap(swapped[i], swapped[i + 1]);
        return QString::fromUtf16(reinterpret_cast<const char16_t *>(swapped.constData()), swapped.size() / 2);
    }
    return QString::fromUtf8(data);
}

QString HostStore::toSshConfig(const QVariantList &hosts) {
    QString out = "# Exported from Ji. Passwords are never included.\n";
    QSet<QString> used;
    for (const auto &v : hosts) {
        const QVariantMap h = v.toMap();
        if (h.value("protocol").toString() != "ssh")
            continue;
        // A Host name has no spaces; keep each one unique.
        QString alias = h.value("name").toString().simplified().replace(' ', '-');
        if (alias.isEmpty())
            alias = h.value("address").toString();
        for (int n = 2; used.contains(alias.toLower()); ++n)
            alias = h.value("name").toString().simplified().replace(' ', '-') + "-" + QString::number(n);
        used.insert(alias.toLower());
        out += "\nHost " + alias + "\n    HostName " + h.value("address").toString() + "\n";
        if (!h.value("user").toString().isEmpty())
            out += "    User " + h.value("user").toString() + "\n";
        const int port = h.value("port").toInt();
        if (port > 0 && port != 22)
            out += "    Port " + QString::number(port) + "\n";
        // -J and -i have config names; any other option is noted for the reader.
        const QStringList opts = h.value("options").toString().split(QRegularExpression("\\s+"), Qt::SkipEmptyParts);
        QStringList rest;
        for (int i = 0; i < opts.size(); ++i) {
            if (opts[i] == "-J" && i + 1 < opts.size()) out += "    ProxyJump " + opts[++i] + "\n";
            else if (opts[i] == "-i" && i + 1 < opts.size()) out += "    IdentityFile " + opts[++i] + "\n";
            else rest << opts[i];
        }
        if (!rest.isEmpty())
            out += "    # Ji's other ssh options: " + rest.join(' ') + "\n";
    }
    return out;
}

QString HostStore::toRdpFile(const QVariantMap &h) {
    QStringList lines;
    QString address = h.value("address").toString();
    if (address.contains(':'))
        address = "[" + address + "]";   // IPv6
    const int port = h.value("port").toInt();
    if (port > 0 && port != 3389)
        address += ":" + QString::number(port);
    lines << "full address:s:" + address;
    if (!h.value("user").toString().isEmpty())
        lines << "username:s:" + h.value("user").toString();
    for (const QString &o : h.value("options").toString().split(QRegularExpression("\\s+"), Qt::SkipEmptyParts)) {
        if (o.startsWith("/d:")) lines << "domain:s:" + o.mid(3);
        else if (o.startsWith("/g:")) lines << "gatewayhostname:s:" + o.mid(3);
    }
    const QString res = h.value("rdpResolution").toString();
    if (res == "custom" && h.value("rdpWidth").toInt() > 0) {
        lines << "screen mode id:i:1"
              << "desktopwidth:i:" + QString::number(h.value("rdpWidth").toInt())
              << "desktopheight:i:" + QString::number(h.value("rdpHeight").toInt());
    } else if (res == "screen") {
        lines << "screen mode id:i:2";
    } else {
        lines << "screen mode id:i:1" << "dynamic resolution:i:1";
    }
    if (h.value("rdpScaling").toString() == "fit")
        lines << "smart sizing:i:1";
    const int scale = h.value("rdpTextScale").toInt();
    if (scale > 100)
        lines << "desktopscalefactor:i:" + QString::number(scale);
    return lines.join("\r\n") + "\r\n";
}

int HostStore::importFile(const QString &file, QString *error) {
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly)) {
        if (error) *error = tr("Could not read %1").arg(file);
        return -1;
    }
    bool tooBig = false;
    const QByteArray data = ReadLimit::read(f, ReadLimit::hostsFile, &tooBig);
    if (tooBig) {
        if (error) *error = tr("%1 is larger than 5 MB, so Ji did not read it.").arg(file);
        return -1;
    }
    QJsonParseError parse;
    const QJsonDocument doc = QJsonDocument::fromJson(data, &parse);
    QVariantList incoming;
    QJsonArray incomingTags, incomingFolders;
    if (parse.error == QJsonParseError::NoError && doc.isObject()) {
        incoming = doc.object().value("hosts").toArray().toVariantList();
        incomingTags = doc.object().value("tags").toArray();
        incomingFolders = doc.object().value("folders").toArray();
    } else {
        const QString text = decodeText(data);
        const QVariantMap rdp = parseRdpFile(text, QFileInfo(file).completeBaseName());
        if (!rdp.isEmpty())
            incoming << rdp;
        else
            incoming = parseSshConfig(text);
        if (incoming.isEmpty()) {
            if (error) *error = tr("%1 is not a Ji file, an SSH config with hosts, or an .rdp file.").arg(file);
            return -1;
        }
    }
    auto key = [](const QVariantMap &h) {
        return QStringList{h.value("protocol").toString(), h.value("user").toString(),
                           h.value("address").toString().toLower(), h.value("port").toString()}.join('|');
    };
    QSet<QString> have;
    for (const auto &v : hosts())
        have.insert(key(v.toMap()));
    QJsonArray hostsArray = m_root.value("hosts").toArray();
    int added = 0;
    QStringList dropped;
    for (const auto &v : incoming) {
        QVariantMap h = normalizedHost(v.toMap());
        if (h.value("address").toString().isEmpty() || have.contains(key(h)))
            continue;
        // A file from somewhere else brings only options known to be safe
        // (Connector::safeOptions); the rest is named in the result.
        QStringList left;
        h["options"] = Connector::joinOptions(Connector::safeOptions(
            h.value("protocol").toString(), h.value("options").toString(), Connector::OptionUse::Import, &left));
        for (const QString &w : left)
            dropped << h.value("name").toString() + ": " + w;
        h["id"] = QUuid::createUuid().toString(QUuid::WithoutBraces);
        h["lastUsed"] = QString();
        hostsArray.append(QJsonObject::fromVariantMap(h));
        have.insert(key(h));
        ++added;
    }
    m_root["hosts"] = hostsArray;
    auto mergeByKey = [&](const char *field, const QJsonArray &extra, const char *name) {
        QJsonArray list = m_root.value(field).toArray();
        for (const auto &e : extra) {
            const QString n = e.toObject().value(name).toString();
            const bool known = std::any_of(list.begin(), list.end(), [&](const QJsonValue &x) {
                return x.toObject().value(name).toString() == n;
            });
            if (!n.isEmpty() && !known)
                list.append(e);
        }
        m_root[field] = list;
    };
    mergeByKey("tags", incomingTags, "name");
    mergeByKey("folders", incomingFolders, "path");
    if (!save()) {
        if (error) *error = m_error;
        return -1;
    }
    if (error && !dropped.isEmpty())
        *error = tr("Options left out: %1").arg(dropped.join("; "));
    return added;
}

bool HostStore::setSetting(const QString &key, const QVariant &value) {
    QJsonObject s = m_root.value("settings").toObject();
    s[key] = QJsonValue::fromVariant(value);
    m_root["settings"] = s;
    return save();
}
