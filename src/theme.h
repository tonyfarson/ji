#pragma once

#include <QFileSystemWatcher>
#include <QHash>
#include <QObject>
#include <QProcess>
#include <QStringList>
#include <QTimer>

// The whole Omarchy theme, live: the surfaces, the text colors, the accent
// and the named colors. Ji never carries a color of its own. Tags and
// hosts store a palette slot name ("green", "accent"), and QML asks this class
// for the slot's color, so every color changes with the theme.
class Theme : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool dark READ dark NOTIFY changed)
    Q_PROPERTY(QString accent READ accent NOTIFY changed)
    Q_PROPERTY(QString accentForeground READ accentForeground NOTIFY changed)
    Q_PROPERTY(QString background READ background NOTIFY changed)
    Q_PROPERTY(QString surface READ surface NOTIFY changed)
    Q_PROPERTY(QString sidebar READ sidebar NOTIFY changed)
    Q_PROPERTY(QString foreground READ foreground NOTIFY changed)
    Q_PROPERTY(QString strongForeground READ strongForeground NOTIFY changed)
    Q_PROPERTY(QString muted READ muted NOTIFY changed)
    Q_PROPERTY(QString selection READ selection NOTIFY changed)
    Q_PROPERTY(QStringList colorSlots READ colorSlots CONSTANT)
    Q_PROPERTY(int radius READ radius NOTIFY changed)
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    explicit Theme(const QString &currentDirectory = {}, QObject *parent = nullptr, const QString &hyprctl = {});
    ~Theme() override;

    bool dark() const;
    QString accent() const { return value("accent"); }
    QString accentForeground() const;
    QString background() const { return value("background"); }
    QString surface() const { return value("lighter_background"); }
    QString sidebar() const { return value("dark_background"); }
    QString foreground() const { return value("foreground"); }
    QString strongForeground() const { return value("bright_foreground"); }
    QString muted() const { return value("muted"); }
    QString selection() const { return value("selection"); }
    int radius() const { return m_radius; }
    int revision() const { return m_revision; }

    // The palette slots a tag or host can be colored with, in menu order.
    static QStringList colorSlots();
    // The color of a slot in the current theme. Unknown slots give the accent.
    Q_INVOKABLE QString color(const QString &slot) const;

    static QHash<QString, QString> readColors(const QString &path);

signals:
    void changed();

private:
    QString value(const QString &key) const;
    void reload();
    void refreshRounding();

    QString m_directory;
    QHash<QString, QString> m_colors;
    QHash<QString, QString> m_fallback;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
    QString m_hyprctl;
    int m_radius = 0;
    int m_revision = 0;
    QProcess m_roundingProcess;
    QTimer m_roundingPoll, m_roundingTimeout;
};
