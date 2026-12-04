#pragma once

#include <QJsonArray>
#include <QObject>
#include <QVariantList>

// When each host was opened, for how long, and how it ended. Kept per
// machine in ~/.local/state/ji/history.json (not in the shared hosts
// file), newest first, capped so it never grows without bound.
class History : public QObject {
    Q_OBJECT

public:
    explicit History(const QString &path = {}, QObject *parent = nullptr);

    // Starts an entry and returns its id.
    QString start(const QString &hostId, const QString &name, const QString &protocol);
    // outcome: "closed" (normal end), "failed", or "opened" (an outside client
    // that Ji can't follow once it is up).
    void finish(const QString &entryId, const QString &outcome, const QString &detail = {});
    // The session is up: keeps how long that took ("connectMs"), once.
    void connected(const QString &entryId);
    QVariantList forHost(const QString &hostId, int limit = -1) const;
    // How many sessions to keep per host (Settings, "Keep history"); fewer
    // than before drops the oldest at once.
    void setKeep(int perHostCount);
    int keep() const { return m_keep; }
    // Forgets one host's sessions, or every session with no host given.
    void clear(const QString &hostId = {});

    static constexpr int cap = 1000;
    static constexpr int perHost = 25;

signals:
    void changed();

private:
    void save();
    void prune(const QString &hostId = {});
    int m_keep = perHost;

    QString m_path;
    QJsonArray m_entries;
};
