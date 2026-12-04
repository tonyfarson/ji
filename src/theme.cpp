// Theme watching follows Omacut (MIT, David Heinemeier Hansson).
#include "theme.h"

#include <QColor>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPalette>
#include <QRegularExpression>
#include <QStandardPaths>
#include <cmath>

namespace {

double luminance(const QColor &c) {
    auto linear = [](double v) { return v <= .04045 ? v / 12.92 : std::pow((v + .055) / 1.055, 2.4); };
    return .2126 * linear(c.redF()) + .7152 * linear(c.greenF()) + .0722 * linear(c.blueF());
}

double contrast(const QColor &a, const QColor &b) {
    const double la = luminance(a), lb = luminance(b);
    return (std::max(la, lb) + .05) / (std::min(la, lb) + .05);
}

}

Theme::Theme(const QString &directory, QObject *parent, const QString &hyprctl)
    : QObject(parent),
      m_directory(directory.isEmpty() ? QDir::homePath() + "/.local/state/omarchy/current" : directory) {
    // Without Omarchy, the desktop's own palette stands in, so the app still
    // carries no color of its own.
    const QPalette p = QGuiApplication::palette();
    auto name = [](const QColor &c) { return c.name(); };
    m_fallback = {
        {"accent", name(p.color(QPalette::Highlight))},
        {"background", name(p.color(QPalette::Window))},
        {"dark_background", name(p.color(QPalette::Window).darker(110))},
        {"lighter_background", name(p.color(QPalette::Base))},
        {"foreground", name(p.color(QPalette::WindowText))},
        {"bright_foreground", name(p.color(QPalette::BrightText))},
        {"muted", name(p.color(QPalette::PlaceholderText))},
        {"selection", name(p.color(QPalette::Highlight).lighter(150))},
    };

    m_debounce.setSingleShot(true);
    m_debounce.setInterval(80);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_debounce.start(); });
    connect(&m_debounce, &QTimer::timeout, this, &Theme::reload);

    // Corners follow Hyprland's effective rounding, which themes and personal
    // overrides can both set, so ask hyprctl rather than reading its config.
    m_hyprctl = !hyprctl.isEmpty() ? hyprctl
              : directory.isEmpty() && !qEnvironmentVariableIsEmpty("HYPRLAND_INSTANCE_SIGNATURE")
                  ? QStandardPaths::findExecutable("hyprctl") : QString();
    m_roundingTimeout.setSingleShot(true);
    m_roundingTimeout.setInterval(500);
    connect(&m_roundingTimeout, &QTimer::timeout, &m_roundingProcess, &QProcess::kill);
    connect(&m_roundingProcess, &QProcess::errorOccurred, this, [this] { m_roundingTimeout.stop(); });
    connect(&m_roundingProcess, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        m_roundingTimeout.stop();
        const auto value = QJsonDocument::fromJson(m_roundingProcess.readAllStandardOutput()).object().value("int");
        if (code != 0 || status != QProcess::NormalExit || !value.isDouble() || value.toInt(-1) < 0)
            return;
        if (value.toInt() != m_radius) {
            m_radius = value.toInt();
            ++m_revision;
            emit changed();
        }
    });
    m_roundingPoll.setInterval(1000);
    connect(&m_roundingPoll, &QTimer::timeout, this, &Theme::refreshRounding);
    if (!m_hyprctl.isEmpty())
        m_roundingPoll.start();
    reload();
}

Theme::~Theme() {
    if (m_roundingProcess.state() != QProcess::NotRunning) {
        m_roundingProcess.kill();
        m_roundingProcess.waitForFinished(1000);
    }
}

QStringList Theme::colorSlots() {
    // The bright ones are the theme's own bright_* colors (Tony, 2026-11-30:
    // more and brighter tag colors, still from the theme).
    return {"accent", "red", "bright_red", "orange", "yellow", "bright_yellow", "green", "bright_green",
            "cyan", "bright_cyan", "blue", "bright_blue", "magenta", "bright_magenta", "brown", "muted"};
}

// Every `key = "#rrggbb"` line of colors.toml. Other keys are ignored.
QHash<QString, QString> Theme::readColors(const QString &path) {
    QHash<QString, QString> colors;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return colors;
    static const QRegularExpression line(R"re(^\s*([a-z_]+)\s*=\s*["'](#[0-9a-fA-F]{6})["'])re",
                                         QRegularExpression::MultilineOption);
    auto it = line.globalMatch(QString::fromUtf8(file.readAll()));
    while (it.hasNext()) {
        const auto match = it.next();
        colors.insert(match.captured(1), match.captured(2).toLower());
    }
    // colors.toml also names the theme's mode; keep it as a plain value.
    file.seek(0);
    static const QRegularExpression mode(R"re(^\s*mode\s*=\s*["'](\w+)["'])re", QRegularExpression::MultilineOption);
    const auto m = mode.match(QString::fromUtf8(file.readAll()));
    if (m.hasMatch())
        colors.insert("mode", m.captured(1));
    return colors;
}

QString Theme::value(const QString &key) const {
    if (m_colors.contains(key))
        return m_colors.value(key);
    // Older themes name fewer keys: step to the nearest one they do name.
    static const QHash<QString, QString> nearest = {
        {"lighter_background", "background"}, {"dark_background", "background"},
        {"bright_foreground", "foreground"}, {"muted", "foreground"}, {"selection", "accent"},
    };
    if (nearest.contains(key) && m_colors.contains(nearest.value(key)))
        return m_colors.value(nearest.value(key));
    return m_fallback.value(key, m_fallback.value("accent"));
}

QString Theme::color(const QString &slot) const {
    if (slot == "accent" || slot == "muted" || slot.isEmpty())
        return value(slot.isEmpty() ? "accent" : slot);
    // A theme without a bright color gives its normal one instead.
    if (!m_colors.contains(slot) && slot.startsWith("bright_"))
        return m_colors.value(slot.mid(7), accent());
    return m_colors.value(slot, accent());
}

bool Theme::dark() const {
    if (m_colors.value("mode") == "light")
        return false;
    if (m_colors.value("mode") == "dark")
        return true;
    return luminance(QColor(background())) < .4;
}

// Whichever of the theme's own background or bright text reads better on the accent.
QString Theme::accentForeground() const {
    const QColor a(accent()), bg(background()), fg(strongForeground());
    return contrast(a, bg) >= contrast(a, fg) ? background() : strongForeground();
}

void Theme::refreshRounding() {
    if (m_hyprctl.isEmpty() || m_roundingProcess.state() != QProcess::NotRunning)
        return;
    m_roundingProcess.start(m_hyprctl, {"-j", "getoption", "decoration:rounding"});
    m_roundingTimeout.start();
}

void Theme::reload() {
    refreshRounding();
    const auto paths = m_watcher.files() + m_watcher.directories();
    if (!paths.isEmpty())
        m_watcher.removePaths(paths);

    // A theme switch replaces symlinks and files, so watch the parents too and
    // re-arm after every change.
    QString ancestor = m_directory;
    while (!QFileInfo::exists(ancestor) && ancestor != "/")
        ancestor = QFileInfo(ancestor).absolutePath();
    QStringList candidates{ancestor, QFileInfo(ancestor).absolutePath(), m_directory,
                           m_directory + "/theme", m_directory + "/theme/colors.toml"};
    candidates.removeDuplicates();
    for (const auto &path : candidates)
        if (QFileInfo::exists(path))
            m_watcher.addPath(path);

    const auto colors = readColors(m_directory + "/theme/colors.toml");
    if (colors != m_colors) {
        m_colors = colors;
        ++m_revision;
        emit changed();
    }
}
