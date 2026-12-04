#include "terminalscheme.h"

#include <QColor>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QHash>
#include <QLibraryInfo>
#include <QRegularExpression>
#include <QStandardPaths>
#include <dlfcn.h>

#include "theme.h"

namespace {

// qmltermwidget only finds color schemes in its own folder, but its scheme
// manager can load one from any path. Ji calls that through the plugin
// library, which the QML engine later loads again by the same path, so both
// share one manager. Without the plugin the terminal keeps its default colors.
bool registerScheme(const QString &path) {
    const QString library = QLibraryInfo::path(QLibraryInfo::QmlImportsPath)
                            + "/QMLTermWidget/libqmltermwidget.so";
    void *handle = dlopen(library.toLocal8Bit().constData(), RTLD_NOW | RTLD_GLOBAL);
    if (!handle)
        return false;
    using Instance = void *(*)();
    using Load = bool (*)(void *, const QString &);
    auto instance = reinterpret_cast<Instance>(dlsym(handle, "_ZN7Konsole18ColorSchemeManager8instanceEv"));
    auto load = reinterpret_cast<Load>(
        dlsym(handle, "_ZN7Konsole18ColorSchemeManager21loadCustomColorSchemeERK7QString"));
    if (!instance || !load)
        return false;
    return load(instance(), path);
}

// The [colors.<section>] tables of alacritty.toml, as section.key -> color.
QHash<QString, QString> readAlacritty(const QString &path) {
    QHash<QString, QString> colors;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return colors;
    static const QRegularExpression section(R"(^\s*\[colors\.([a-z_.]+)\]\s*$)");
    static const QRegularExpression entry(R"re(^\s*([a-z_]+)\s*=\s*["'](?:#|0x)([0-9a-fA-F]{6})["'])re");
    QString current;
    for (const QString &line : QString::fromUtf8(file.readAll()).split('\n')) {
        const auto s = section.match(line);
        if (s.hasMatch()) {
            current = s.captured(1);
            continue;
        }
        if (line.trimmed().startsWith('['))
            current.clear();
        const auto e = entry.match(line);
        if (!current.isEmpty() && e.hasMatch())
            colors.insert(current + "." + e.captured(1), "#" + e.captured(2).toLower());
    }
    return colors;
}

QString rgb(const QColor &c) {
    return QString("%1,%2,%3").arg(c.red()).arg(c.green()).arg(c.blue());
}

}

TerminalScheme::TerminalScheme(Theme *theme, const QString &themeDirectory, const QString &outputDirectory,
                               QObject *parent)
    : QObject(parent), m_theme(theme),
      m_themeDirectory(themeDirectory.isEmpty() ? QDir::homePath() + "/.local/state/omarchy/current/theme"
                                                : themeDirectory),
      m_outputDirectory(outputDirectory) {
    if (m_outputDirectory.isEmpty()) {
        QString base = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        if (base.isEmpty())
            base = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
        m_outputDirectory = base + "/ji";
    }
    // Schemes left by a Ji that has quit (its process is gone) are removed.
    const QDir out(m_outputDirectory);
    for (const QString &f : out.entryList({"Ji-*-*.colorscheme"}, QDir::Files)) {
        const QString pid = f.section('-', 1, 1);
        if (!QFileInfo::exists("/proc/" + pid))
            QFile::remove(out.filePath(f));
    }
    if (m_theme)
        connect(m_theme, &Theme::changed, this, &TerminalScheme::rebuild);
    rebuild();
}

TerminalScheme::~TerminalScheme() {
    if (!m_name.isEmpty())
        QFile::remove(m_outputDirectory + "/" + m_name + ".colorscheme");
}

QString TerminalScheme::schemeText(const QString &dir, const QString &description) {
    const auto a = readAlacritty(dir + "/alacritty.toml");
    const auto t = Theme::readColors(dir + "/colors.toml");
    auto pick = [&](const QString &alacrittyKey, const QString &themeKey, const QString &fallback) {
        if (a.contains(alacrittyKey)) return QColor(a.value(alacrittyKey));
        if (t.contains(themeKey)) return QColor(t.value(themeKey));
        return QColor(fallback.startsWith('#') ? fallback : t.value(fallback, t.value("foreground")));
    };
    const QColor bg = pick("primary.background", "background", "background");
    const QColor fg = pick("primary.foreground", "foreground", "foreground");
    static const QStringList names{"black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"};
    // Without alacritty.toml, black and white come from the theme's surfaces.
    const QStringList normalFallback{"lighter_background", "red", "green", "yellow", "blue", "magenta", "cyan", "foreground"};
    const QStringList brightFallback{"muted", "bright_red", "bright_green", "bright_yellow", "bright_blue",
                                     "bright_magenta", "bright_cyan", "bright_foreground"};

    QStringList out;
    auto add = [&](const QString &key, const QColor &c) { out << "[" + key + "]" << "Color=" + rgb(c) << ""; };
    add("Background", bg);
    add("BackgroundIntense", bg);
    add("BackgroundFaint", bg);
    add("Foreground", fg);
    add("ForegroundIntense", pick("primary.bright_foreground", "bright_foreground", "foreground"));
    add("ForegroundFaint", pick("primary.dim_foreground", "muted", "foreground"));
    for (int i = 0; i < 8; ++i) {
        const QColor normal = pick("normal." + names[i], normalFallback[i], "foreground");
        QColor bright = pick("bright." + names[i], brightFallback[i], normalFallback[i]);
        add(QString("Color%1").arg(i), normal);
        add(QString("Color%1Intense").arg(i), bright);
        add(QString("Color%1Faint").arg(i), normal.darker(140));
    }
    out << "[General]" << "Description=" + description << "Opacity=1" << "";
    return out.join('\n');
}

void TerminalScheme::rebuild() {
    QDir().mkpath(m_outputDirectory);
    // Remove the previous file; the widget has already read it.
    if (!m_name.isEmpty())
        QFile::remove(m_outputDirectory + "/" + m_name + ".colorscheme");
    const QString name = QString("Ji-%1-%2").arg(QCoreApplication::applicationPid()).arg(++m_generation);
    const QString path = m_outputDirectory + "/" + name + ".colorscheme";
    QFile file(path);
    if (!file.open(QIODevice::WriteOnly))
        return;
    file.write(schemeText(m_themeDirectory, name).toUtf8());
    file.close();
    if (registerScheme(path)) {
        m_name = name;
        emit changed();
    }
}
