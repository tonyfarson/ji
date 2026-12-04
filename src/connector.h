#pragma once

#include <QString>
#include <QStringList>
#include <QVariantMap>

// Turns a host into the command that opens it, and checks the client is there.
// Used when a host opens in its own window: SSH in the desktop's terminal,
// RDP in FreeRDP, VNC and Spice in virt-viewer's remote-viewer.
struct Launch {
    QString program;
    QStringList arguments;
    QString missingTool;     // a client that is not installed, or empty
    QString package;         // the Arch package that provides it
};

namespace Connector {

// The words of a VNC host's options line that go to libvncclient, and whether it asks for view only.
QStringList vncOptions(const QString &options, bool *viewOnly = nullptr);

QString clientFor(const QString &protocol);
QString packageFor(const QString &protocol);

// The command for a host. `rdpDefaults` are the FreeRDP options every RDP
// host gets, before its own. RDP reads its password from the keyring through
// a pipe, so the password never shows in the process list or passes through Ji.
// A non-empty `custom` is the person's own external app (Settings, Pop out):
// a command line whose words may hold {host}, {port}, {user}, {target}
// (user@host) and {name}. It runs with no shell, and Ji's own options for the
// host don't go along: that app keeps its own settings (Tony, 2026-12-02).
Launch command(const QVariantMap &host, const QString &rdpDefaults, const QString &krb5Config,
               const QString &logPath = QStringLiteral("/dev/null"), const QString &custom = QString());

// A plain-words reason for a failed RDP connection, from FreeRDP's error log
// and exit code. Empty when FreeRDP ended normally.
QString rdpError(const QString &log, int exitCode);

// Splits an options line the way a shell would, without running a shell.
QStringList splitOptions(const QString &options);

// Where a host's options are about to be used. Options are free text that can
// come from a file someone else wrote (an import, a shared connections folder),
// so only options known to be safe go through (security review, 2026-12-04):
// nothing that runs a local command, turns off a server check or puts a secret
// on a command line, in any use. Connect also lets through what shares this
// computer with the server (forwarding, drives, devices), which an import
// drops. Stats, the dashboard's automatic read, keeps only how to log in.
enum class OptionUse { Connect, Import, Stats };

// The words of `options` that may be used for `protocol` ("ssh", "rdp",
// "spice"); every word left out goes in `dropped`. VNC has its own list (vncOptions).
QStringList safeOptions(const QString &protocol, const QString &options, OptionUse use,
                        QStringList *dropped = nullptr);
// Words back into an options line that splitOptions reads the same way.
QString joinOptions(const QStringList &words);

QString defaultRdpOptions();

// FreeRDP options for a host, without a password: /v, /u, the defaults every
// RDP host gets, then the host's own options. Used both for xfreerdp3 and for
// RDP drawn inside Ji (parsed by the FreeRDP library).
QStringList rdpArguments(const QVariantMap &host, const QString &rdpDefaults);

// The arguments after `ssh` for a host: port, the host's own safe options
// (safeOptions, for `use`), user@address.
QStringList sshArguments(const QVariantMap &host, OptionUse use = OptionUse::Connect);
// The host dashboard's live read: one read-only shell command for a Linux
// host, and what its output means (uptime, load, CPU counters, memory, disk, system).
QString statsScript();
QVariantMap parseStats(const QString &output);

// The one-line ssh command for a host, quoted for a shell.
QString sshCommand(const QVariantMap &host);

// A quick-connect line from the start page: "ssh user@host", "rdp host:3390",
// "vnc host", "spice host:5930", or a bare "user@host" (SSH). Gives a host map
// that is not saved, or an empty map when the text isn't a connection.
QVariantMap parseQuick(const QString &text);

}
