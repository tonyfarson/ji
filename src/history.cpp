#include "history.h"
#include "readlimit.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUuid>

History::History(const QString &path, QObject *parent)
    : QObject(parent),
      m_path(path.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation)
                                  + "/ji/history.json"
                            : path) {
    QFile f(m_path);
    if (f.exists()) {
        QFile::setPermissions(QFileInfo(m_path).absolutePath(), QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        QFile::setPermissions(m_path, QFile::ReadOwner | QFile::WriteOwner);
    }
    // A history file past its limit is started again: history is a convenience, not a record.
    if (f.open(QIODevice::ReadOnly))
        m_entries = QJsonDocument::fromJson(ReadLimit::read(f, ReadLimit::smallFile)).array();
    // Entries still open belong to a Ji that has since quit: their end
    // time is unknown, so they are marked as cut short rather than live.
    bool stale = false;
    for (int i = 0; i < m_entries.size(); ++i) {
        QJsonObject o = m_entries.at(i).toObject();
        if (o.value("outcome").toString() == "open") {
            o["outcome"] = "interrupted";
            m_entries.replace(i, o);
            stale = true;
        }
    }
    if (stale)
        save();
}

QString History::start(const QString &hostId, const QString &name, const QString &protocol) {
    const QString id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m_entries.prepend(QJsonObject{{"id", id}, {"host", hostId}, {"name", name}, {"protocol", protocol},
                                  {"start", QDateTime::currentDateTimeUtc().toString(Qt::ISODate)},
                                  {"startMs", double(QDateTime::currentMSecsSinceEpoch())},
                                  {"outcome", "open"}});
    prune(hostId);
    save();
    return id;
}

// Keeps the newest m_keep sessions of one host, or of every host with none given.
void History::prune(const QString &hostId) {
    QHash<QString, int> kept;
    for (int i = 0; i < m_entries.size();) {
        const QString host = m_entries.at(i).toObject().value("host").toString();
        if ((hostId.isEmpty() || host == hostId) && ++kept[host] > m_keep)
            m_entries.removeAt(i);
        else
            ++i;
    }
    while (m_entries.size() > cap)
        m_entries.removeLast();
}

void History::setKeep(int perHostCount) {
    perHostCount = qBound(1, perHostCount, 1000);
    if (perHostCount == m_keep)
        return;
    const bool fewer = perHostCount < m_keep;
    m_keep = perHostCount;
    if (fewer) {
        const int before = m_entries.size();
        prune();
        if (m_entries.size() != before) {
            save();
            emit changed();
        }
    }
}

void History::finish(const QString &entryId, const QString &outcome, const QString &detail) {
    for (int i = 0; i < m_entries.size(); ++i) {
        QJsonObject o = m_entries.at(i).toObject();
        if (o.value("id").toString() != entryId)
            continue;
        if (o.value("outcome").toString() != "open")
            return;   // already ended
        o["outcome"] = outcome;
        if (outcome != "opened")
            o["end"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
        if (!detail.isEmpty())
            o["detail"] = detail;
        m_entries.replace(i, o);
        save();
        return;
    }
}

void History::connected(const QString &entryId) {
    for (int i = 0; i < m_entries.size(); ++i) {
        QJsonObject o = m_entries.at(i).toObject();
        if (o.value("id").toString() != entryId)
            continue;
        if (o.contains("connectMs") || !o.contains("startMs"))
            return;
        o["connectMs"] = double(QDateTime::currentMSecsSinceEpoch()) - o.value("startMs").toDouble();
        m_entries.replace(i, o);
        save();
        return;
    }
}

QVariantList History::forHost(const QString &hostId, int limit) const {
    QVariantList out;
    for (const auto &v : m_entries) {
        const auto o = v.toObject();
        if (o.value("host").toString() != hostId)
            continue;
        QVariantMap m = o.toVariantMap();
        if (o.contains("end")) {
            const auto s = QDateTime::fromString(o.value("start").toString(), Qt::ISODate);
            const auto e = QDateTime::fromString(o.value("end").toString(), Qt::ISODate);
            m["seconds"] = s.secsTo(e);
        }
        out << m;
        if (out.size() >= (limit < 0 ? m_keep : limit))
            break;
    }
    return out;
}

void History::clear(const QString &hostId) {
    if (hostId.isEmpty()) {
        m_entries = QJsonArray();
    } else {
        for (int i = m_entries.size() - 1; i >= 0; --i)
            if (m_entries.at(i).toObject().value("host").toString() == hostId)
                m_entries.removeAt(i);
    }
    save();
}

void History::save() {
    const QString dir = QFileInfo(m_path).absolutePath();
    QDir().mkpath(dir);
    QFile::setPermissions(dir, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    QSaveFile f(m_path);
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(m_entries).toJson(QJsonDocument::Compact));
        if (f.commit())
            QFile::setPermissions(m_path, QFile::ReadOwner | QFile::WriteOwner);
    }
    emit changed();
}
