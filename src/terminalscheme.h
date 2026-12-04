#pragma once

#include <QObject>
#include <QString>

class Theme;

// Gives the embedded terminal the theme's own terminal colors. Omarchy writes
// every theme's terminal palette to alacritty.toml; this turns it into the
// Konsole color scheme qmltermwidget reads, registers it, and renames it on
// every theme switch (the widget caches schemes by name).
class TerminalScheme : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString name READ name NOTIFY changed)

public:
    explicit TerminalScheme(Theme *theme, const QString &themeDirectory = {}, const QString &outputDirectory = {},
                            QObject *parent = nullptr);
    ~TerminalScheme() override;

    QString name() const { return m_name; }

    // The Konsole .colorscheme text for a theme folder (alacritty.toml first,
    // colors.toml as the fallback). Public for the tests.
    static QString schemeText(const QString &themeDirectory, const QString &description);

signals:
    void changed();

private:
    void rebuild();

    Theme *m_theme;
    QString m_themeDirectory;
    QString m_outputDirectory;
    QString m_name;
    int m_generation = 0;
};
