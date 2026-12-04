#include "connector.h"

#include <QCoreApplication>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>

namespace Connector {

QString clientFor(const QString &protocol) {
    if (protocol == "rdp") return "xfreerdp3";
    if (protocol == "vnc" || protocol == "spice") return "remote-viewer";
    return "ssh";
}

QString packageFor(const QString &protocol) {
    if (protocol == "rdp") return "freerdp";
    if (protocol == "vnc" || protocol == "spice") return "virt-viewer";
    return "openssh";
}

QString defaultRdpOptions() {
    // Trust a server's certificate the first time and warn if it changes later,
    // resize the remote desktop with the window, and share clipboard and sound.
    return "/cert:tofu +dynamic-resolution /clipboard /sound";
}

// Shell-style words: spaces separate, single quotes keep everything,
// double quotes keep everything but a backslash-escaped quote or backslash,
// and a backslash outside quotes escapes the next character. No shell runs.
QStringList splitOptions(const QString &options) {
    QStringList words;
    QString word;
    bool inWord = false;
    QChar quote;
    for (int i = 0; i < options.size(); ++i) {
        const QChar c = options.at(i);
        if (quote == '\'') {
            if (c == '\'') quote = QChar(); else word += c;
        } else if (quote == '"') {
            if (c == '"') quote = QChar();
            else if (c == '\\' && i + 1 < options.size() && (options.at(i + 1) == '"' || options.at(i + 1) == '\\'))
                word += options.at(++i);
            else word += c;
        } else if (c.isSpace()) {
            if (inWord) { words << word; word.clear(); inWord = false; }
        } else {
            inWord = true;
            if (c == '\'' || c == '"') quote = c;
            else if (c == '\\' && i + 1 < options.size()) word += options.at(++i);
            else word += c;
        }
    }
    if (inWord)
        words << word;
    return words;
}

namespace {

// ssh -o keys, lower case. Stats: how to reach and log in. Connect adds the
// rest of everyday use. Shared: what lets the server use this computer
// (forwarding, agent, X11) or loosens host-key checks, kept out of imports.
const QStringList &sshStatsKeys() {
    static const QStringList keys{
        "identityfile", "identitiesonly", "proxyjump", "user", "port", "addressfamily",
        "ciphers", "macs", "kexalgorithms", "hostkeyalgorithms", "pubkeyacceptedalgorithms",
        "preferredauthentications", "pubkeyauthentication", "passwordauthentication",
        "kbdinteractiveauthentication", "connecttimeout"};
    return keys;
}
const QStringList &sshConnectKeys() {
    static const QStringList keys{
        "compression", "serveraliveinterval", "serveralivecountmax", "connectionattempts",
        "tcpkeepalive", "requesttty", "sendenv", "setenv", "loglevel", "escapechar",
        "verifyhostkeydns", "checkhostip", "updatehostkeys", "gssapiauthentication"};
    return keys;
}
const QStringList &sshSharedKeys() {
    static const QStringList keys{
        "forwardagent", "forwardx11", "forwardx11trusted", "localforward", "remoteforward",
        "dynamicforward", "exitonforwardfailure", "gssapidelegatecredentials",
        "stricthostkeychecking"};
    return keys;
}

// One ssh -o value ("Key=value" or "Key value"): allowed for this use?
bool sshOptionOk(const QString &value, OptionUse use) {
    const QString v = value.trimmed();
    const int cut = v.indexOf(QRegularExpression("[=\\s]"));
    const QString key = (cut < 0 ? v : v.left(cut)).toLower();
    const QString arg = cut < 0 ? QString() : v.mid(cut + 1).trimmed().remove(QRegularExpression("^=\\s*"));
    if (sshStatsKeys().contains(key))
        return true;
    if (use == OptionUse::Stats)
        return false;
    if (sshConnectKeys().contains(key))
        return true;
    if (use == OptionUse::Import || !sshSharedKeys().contains(key))
        return false;
    // Host keys are always checked: "no" and "off" are never let through.
    if (key == "stricthostkeychecking")
        return QStringList{"yes", "ask", "accept-new"}.contains(arg.toLower());
    return true;
}

QStringList safeSsh(const QStringList &words, OptionUse use, QStringList *dropped) {
    // Flags alone, then flags that take a value (attached, as -p2222, or the next word).
    static const QStringList statsFlags{"-4", "-6"};
    static const QStringList connectFlags{"-4", "-6", "-C", "-q", "-t", "-T", "-v", "-vv", "-vvv", "-x", "-a", "-k"};
    static const QStringList sharedFlags{"-A", "-X", "-Y", "-g", "-K"};
    static const QStringList statsValue{"-p", "-l", "-i", "-J"};
    static const QStringList connectValue{"-p", "-l", "-i", "-J", "-c", "-m", "-b", "-e"};
    static const QStringList sharedValue{"-L", "-R", "-D"};
    QStringList out;
    for (int i = 0; i < words.size(); ++i) {
        const QString w = words.at(i);
        const QString flag = w.left(2);
        const bool hasNext = i + 1 < words.size();
        if (flag == "-o") {
            const bool attached = w.size() > 2;
            const QString value = attached ? w.mid(2) : (hasNext ? words.at(i + 1) : QString());
            if (!value.isEmpty() && sshOptionOk(value, use)) {
                out << w;
                if (!attached) out << words.at(++i);
            } else {
                if (dropped) *dropped << (attached ? w : w + (hasNext ? " " + words.at(i + 1) : QString()));
                if (!attached && hasNext) ++i;
            }
            continue;
        }
        const bool alone = use == OptionUse::Stats ? statsFlags.contains(w)
                         : connectFlags.contains(w) || (use == OptionUse::Connect && sharedFlags.contains(w));
        if (alone) {
            out << w;
            continue;
        }
        const bool takesValue = use == OptionUse::Stats ? statsValue.contains(flag)
                              : connectValue.contains(flag) || (use == OptionUse::Connect && sharedValue.contains(flag));
        if (takesValue && (w.size() > 2 || hasNext)) {
            out << w;
            if (w.size() == 2) out << words.at(++i);
            continue;
        }
        // Anything else: an unknown or unsafe flag, or a bare word (which ssh
        // would take as the host to connect to). Its value goes with it.
        // Every ssh flag that takes a value (ssh(1)), so a refused one takes its value along.
        static const QStringList allValue{"-B", "-b", "-c", "-D", "-E", "-e", "-F", "-I", "-i", "-J", "-L",
                                          "-l", "-m", "-O", "-P", "-p", "-Q", "-R", "-S", "-W", "-w"};
        const bool knownValueFlag = allValue.contains(flag);
        if (dropped) *dropped << (knownValueFlag && w.size() == 2 && hasNext ? w + " " + words.at(i + 1) : w);
        if (knownValueFlag && w.size() == 2 && hasNext) ++i;
    }
    return out;
}

QStringList safeRdp(const QStringList &words, OptionUse use, QStringList *dropped) {
    // FreeRDP options are /name, /name:value, +name or -name.
    static const QStringList safe{
        "d", "domain", "g", "gateway", "gu", "gd", "gt", "size", "w", "h", "f", "multimon",
        "monitors", "span", "workarea", "scale", "scale-desktop", "scale-device", "smart-sizing",
        "dynamic-resolution", "bpp", "network", "gfx", "rfx", "fonts", "aero", "wallpaper",
        "themes", "window-drag", "menu-anims", "decorations", "floatbar", "toggle-fullscreen",
        "kbd", "admin", "console", "sec", "tls", "timeout", "auto-reconnect",
        "auto-reconnect-max-retries", "t", "title", "clipboard", "sound", "audio-mode",
        "compression", "z", "cache", "glyph-cache", "offscreen-cache", "ipv4", "ipv6",
        "log-level", "app", "wm-class", "grab-keyboard", "mouse-motion", "unmap-buttons", "cert"};
    // What shares this computer with the server: the person's own choice, never an import's.
    static const QStringList shared{
        "drive", "drives", "home-drive", "usb", "smartcard", "printer", "serial", "parallel",
        "microphone", "mic", "multitouch", "gestures"};
    QStringList out;
    for (const QString &w : words) {
        bool ok = false;
        if (w.size() > 1 && (w.at(0) == '/' || w.at(0) == '+' || w.at(0) == '-')) {
            const QString body = w.mid(1);
            const QString name = body.section(':', 0, 0).toLower();
            const QString value = body.section(':', 1);
            if (name == "cert")
                ok = !value.split(',').contains("ignore", Qt::CaseInsensitive) && !value.isEmpty();
            else if (safe.contains(name))
                ok = true;
            else if (shared.contains(name))
                ok = use == OptionUse::Connect;
        }
        if (ok) out << w;
        else if (dropped) *dropped << w;
    }
    return out;
}

QStringList safeSpice(const QStringList &words, OptionUse use, QStringList *dropped) {
    // remote-viewer: --name, --name=value, or a short flag.
    static const QStringList alone{"-f", "--full-screen", "-k", "--kiosk", "--spice-disable-audio"};
    static const QStringList withValue{
        "--hotkeys", "--zoom", "-z", "--kiosk-quit", "--spice-ca-file", "--spice-host-subject",
        "--spice-color-depth", "--spice-disable-effects", "--spice-preferred-compression"};
    static const QStringList sharedValue{"--spice-shared-dir", "--spice-usbredir-auto-redirect-filter",
                                         "--spice-usbredir-redirect-on-connect"};
    QStringList out;
    for (int i = 0; i < words.size(); ++i) {
        const QString w = words.at(i);
        const QString name = w.section('=', 0, 0);
        const bool attached = w.contains('=');
        const bool hasNext = i + 1 < words.size();
        if (!attached && alone.contains(w)) {
            out << w;
            continue;
        }
        const bool valueOk = withValue.contains(name) || (use == OptionUse::Connect && sharedValue.contains(name));
        if (valueOk && (attached || hasNext)) {
            out << w;
            if (!attached) out << words.at(++i);
            continue;
        }
        const bool knownValue = withValue.contains(name) || sharedValue.contains(name);
        if (dropped) *dropped << (knownValue && !attached && hasNext ? w + " " + words.at(i + 1) : w);
        if (knownValue && !attached && hasNext) ++i;
    }
    return out;
}

}

QStringList safeOptions(const QString &protocol, const QString &options, OptionUse use, QStringList *dropped) {
    const QStringList words = splitOptions(options);
    if (protocol == "ssh") return safeSsh(words, use, dropped);
    if (protocol == "rdp") return safeRdp(words, use, dropped);
    if (protocol == "spice") return safeSpice(words, use, dropped);
    if (protocol == "vnc") {
        // VNC's own list; anything it leaves out counts as dropped.
        bool viewOnly = false;
        QStringList kept = vncOptions(options, &viewOnly);
        if (viewOnly) kept.prepend("-viewonly");
        if (dropped)
            for (const QString &w : words)
                if (!kept.contains(w)) *dropped << w;
        return kept;
    }
    if (dropped) *dropped << words;
    return {};
}

QString joinOptions(const QStringList &words) {
    static const QRegularExpression plain("^[A-Za-z0-9_@%+=:,./~-]+$");
    QStringList parts;
    for (const QString &w : words)
        parts << (plain.match(w).hasMatch() ? w : "'" + QString(w).replace("'", "'\\''") + "'");
    return parts.join(' ');
}

// Only the options libvncclient 0.9.15 reads that change how the picture
// comes (-encodings, -compress, -quality, -scale) go through; anything else
// (such as -listen, which would wait for the server to call) is left out.
// -viewonly is Ji's own: nothing typed or clicked reaches the remote machine.
QStringList vncOptions(const QString &options, bool *viewOnly)
{
    static const QStringList withValue{"-encodings", "-compress", "-quality", "-scale"};
    const QStringList words = splitOptions(options);
    QStringList out;
    if (viewOnly)
        *viewOnly = false;
    for (int i = 0; i < words.size(); ++i) {
        if (words.at(i) == "-viewonly") {
            if (viewOnly)
                *viewOnly = true;
        } else if (withValue.contains(words.at(i)) && i + 1 < words.size()) {
            out << words.at(i) << words.at(i + 1);
            ++i;
        }
    }
    return out;
}

static QString target(const QVariantMap &host) {
    const QString user = host.value("user").toString();
    const QString address = host.value("address").toString();
    return user.isEmpty() ? address : user + "@" + address;
}

QString rdpError(const QString &log, int exitCode) {
    if (exitCode == 0)
        return {};
    struct Known { const char *code; const char *text; };
    static const Known known[] = {
        {"Connection refused", QT_TRANSLATE_NOOP("Connector", "Nothing answered on the Remote Desktop port. Is Remote Desktop turned on there?")},
        {"ERRCONNECT_DNS_NAME_NOT_FOUND", QT_TRANSLATE_NOOP("Connector", "Can't find that host name.")},
        {"Name or service not known", QT_TRANSLATE_NOOP("Connector", "Can't find that host name.")},
        {"ERRCONNECT_CONNECT_FAILED", QT_TRANSLATE_NOOP("Connector", "Nothing answered on the Remote Desktop port. Is Remote Desktop turned on there?")},
        {"ERRCONNECT_LOGON_FAILURE", QT_TRANSLATE_NOOP("Connector", "The user name or password was refused.")},
        {"ERRCONNECT_WRONG_PASSWORD", QT_TRANSLATE_NOOP("Connector", "The password was refused.")},
        {"ERRCONNECT_PASSWORD_EXPIRED", QT_TRANSLATE_NOOP("Connector", "The password has expired on that machine.")},
        {"ERRCONNECT_ACCOUNT_DISABLED", QT_TRANSLATE_NOOP("Connector", "That account is disabled.")},
        {"ERRCONNECT_ACTIVATION_TIMEOUT", QT_TRANSLATE_NOOP("Connector", "The login was accepted, but the machine took too long to set up the desktop. It may have been asleep or starting a new session; Reconnect usually works.")},
        {"ERRCONNECT_CONNECT_TRANSPORT_FAILED", QT_TRANSLATE_NOOP("Connector", "The connection dropped while it was being set up.")},
        {"timed out", QT_TRANSLATE_NOOP("Connector", "The machine didn't answer in time.")},
        {"certificate", QT_TRANSLATE_NOOP("Connector", "The server's certificate changed since last time, so FreeRDP refused it.")},
    };
    for (const auto &k : known)
        if (log.contains(QLatin1String(k.code), Qt::CaseInsensitive))
            return QCoreApplication::translate("Connector", k.text);
    // Otherwise FreeRDP's own last error, without its timestamp and source prefix.
    const QStringList lines = log.split('\n', Qt::SkipEmptyParts);
    for (auto it = lines.crbegin(); it != lines.crend(); ++it) {
        if (it->contains("[ERROR]")) {
            const int cut = it->lastIndexOf("]: ");
            return cut >= 0 ? it->mid(cut + 3).trimmed() : it->trimmed();
        }
    }
    return QCoreApplication::translate("Connector", "FreeRDP stopped (exit code %1).").arg(exitCode);
}

QStringList rdpArguments(const QVariantMap &host, const QString &rdpDefaults) {
    QStringList a;
    QString v = host.value("address").toString();
    const int port = host.value("port").toInt();
    if (port > 0 && port != 3389)
        v += ":" + QString::number(port);
    a << "/v:" + v;
    const QString user = host.value("user").toString();
    if (!user.isEmpty())
        a << "/u:" + user;
    a << safeOptions("rdp", rdpDefaults, OptionUse::Connect) << safeOptions("rdp", host.value("options").toString(), OptionUse::Connect);
    return a;
}

QStringList sshArguments(const QVariantMap &host, OptionUse use) {
    QStringList a;
    const int port = host.value("port").toInt();
    if (port > 0 && port != 22)
        a << "-p" << QString::number(port);
    a << safeOptions("ssh", host.value("options").toString(), use) << target(host);
    return a;
}

QString statsScript() {
    // Only reads: /proc, df and os-release. Each part starts with a marker line.
    return QStringLiteral(
        "echo @uptime; cat /proc/uptime; "
        "echo @load; cat /proc/loadavg; "
        "echo @cores; nproc; "
        "echo @mem; grep -E '^(MemTotal|MemAvailable|SwapTotal|SwapFree):' /proc/meminfo; "
        "echo @cpu; head -1 /proc/stat; "
        "echo @disk; df -kP / | tail -1; "
        "echo @net; cat /proc/net/dev; "
        "echo @link; d=$(ip route show default 2>/dev/null | awk '{print $5; exit}'); echo \"$d\"; cat /sys/class/net/\"$d\"/speed 2>/dev/null; "
        "echo @users; who 2>/dev/null | awk '{print $1}' | sort | uniq -c; "
        "echo @os; (. /etc/os-release 2>/dev/null; echo \"$PRETTY_NAME\"); uname -r; hostname; "
        // The Storage, Network and Traffic tabs (Tony, 2026-12-03): every real
        // filesystem, every interface with its state and addresses, the default
        // route and the DNS servers.
        "echo @fs; df -kPT -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs 2>/dev/null | tail -n +2; "
        "echo @ifs; for i in /sys/class/net/*; do n=${i##*/}; echo \"$n $(cat $i/operstate 2>/dev/null) $(cat $i/speed 2>/dev/null || echo -1) $(cat $i/address 2>/dev/null)\"; done; "
        "echo @addr; ip -o addr show 2>/dev/null | awk '{print $2, $3, $4}'; "
        "echo @route; ip route show default 2>/dev/null | head -3; "
        "echo @dns; awk '/^nameserver/ {print $2}' /etc/resolv.conf 2>/dev/null");
}

QVariantMap parseStats(const QString &output) {
    QVariantMap s;
    QString part;
    QStringList os;
    for (const QString &raw : output.split('\n')) {
        const QString line = raw.trimmed();
        if (line.startsWith('@')) { part = line.mid(1); continue; }
        if (line.isEmpty()) continue;
        const QStringList f = line.split(QRegularExpression("\\s+"));
        if (part == "uptime" && !f.isEmpty()) {
            s["uptime"] = f.at(0).toDouble();
        } else if (part == "load" && f.size() >= 3) {
            s["load1"] = f.at(0).toDouble();
            s["load5"] = f.at(1).toDouble();
            s["load15"] = f.at(2).toDouble();
        } else if (part == "cores") {
            s["cores"] = line.toInt();
        } else if (part == "mem" && f.size() >= 2) {
            const QString key = f.at(0).chopped(1);   // "MemTotal:" -> "MemTotal"
            s["kb" + key] = f.at(1).toDouble();
        } else if (part == "cpu" && f.size() >= 5 && f.at(0) == "cpu") {
            double total = 0;
            for (int i = 1; i < f.size(); ++i) total += f.at(i).toDouble();
            s["cpuTotal"] = total;
            s["cpuIdle"] = f.at(4).toDouble() + (f.size() > 5 ? f.at(5).toDouble() : 0);   // idle + iowait
        } else if (part == "disk" && f.size() >= 6) {
            s["diskKb"] = f.at(1).toDouble();
            s["diskUsedKb"] = f.at(2).toDouble();
            s["diskMount"] = f.at(5);
        } else if (part == "net" && line.contains(':')) {
            // "eth0: rx_bytes rx_packets ... tx_bytes ..."; the loopback doesn't count.
            const QString name = line.section(':', 0, 0).trimmed();
            const QStringList n = line.section(':', 1).trimmed().split(QRegularExpression("\\s+"));
            if (name != "lo" && n.size() >= 9) {
                s["netRx"] = s.value("netRx").toDouble() + n.at(0).toDouble();
                s["netTx"] = s.value("netTx").toDouble() + n.at(8).toDouble();
            }
            // Per interface too, loopback included, for the Traffic tab.
            if (n.size() >= 9) {
                QVariantMap ifs = s.value("netIfs").toMap();
                ifs[name] = QVariantMap{{"rx", n.at(0).toDouble()}, {"tx", n.at(8).toDouble()}};
                s["netIfs"] = ifs;
            }
        } else if (part == "link") {
            if (!s.contains("linkName")) s["linkName"] = line;
            else if (line.toInt() > 0) s["linkMbps"] = line.toInt();   // virtual NICs report -1
        } else if (part == "users" && f.size() >= 2) {
            // Who is logged in, with how many sessions each ("tony ×2").
            QStringList u = s.value("users").toStringList();
            u << (f.at(0).toInt() > 1 ? f.at(1) + " ×" + f.at(0) : f.at(1));
            s["users"] = u;
        } else if (part == "os") {
            os << line;
        } else if (part == "fs" && f.size() >= 7) {
            // Filesystem, type, 1024-blocks, used, available, capacity, mount (may hold spaces).
            // One row per filesystem: btrfs subvolumes and bind mounts of the
            // same device show once, with their other mount points.
            QVariantList fs = s.value("filesystems").toList();
            const QString mount = f.mid(6).join(' ');
            bool merged = false;
            for (QVariant &v : fs) {
                QVariantMap m = v.toMap();
                if (m.value("device") == f.at(0) && m.value("kb").toDouble() == f.at(2).toDouble()) {
                    m["alsoMounted"] = m.value("alsoMounted").toStringList() << mount;
                    v = m;
                    merged = true;
                    break;
                }
            }
            if (!merged)
                fs << QVariantMap{{"device", f.at(0)}, {"type", f.at(1)}, {"kb", f.at(2).toDouble()},
                                  {"usedKb", f.at(3).toDouble()}, {"mount", mount}};
            s["filesystems"] = fs;
        } else if (part == "ifs" && f.size() >= 2) {
            QVariantList ifs = s.value("interfaces").toList();
            ifs << QVariantMap{{"name", f.at(0)}, {"state", f.at(1)},
                               {"mbps", f.size() >= 3 ? f.at(2).toInt() : -1}, {"mac", f.size() >= 4 ? f.at(3) : QString()}};
            s["interfaces"] = ifs;
        } else if (part == "addr" && f.size() >= 3) {
            QVariantMap addrs = s.value("addresses").toMap();
            QStringList list = addrs.value(f.at(0)).toStringList();
            list << f.at(2);
            addrs[f.at(0)] = list;
            s["addresses"] = addrs;
        } else if (part == "route" && f.size() >= 3 && f.at(0) == "default") {
            const int via = f.indexOf("via"), dev = f.indexOf("dev");
            if (!s.contains("gateway") && via >= 0 && via + 1 < f.size()) s["gateway"] = f.at(via + 1);
            if (!s.contains("gatewayDev") && dev >= 0 && dev + 1 < f.size()) s["gatewayDev"] = f.at(dev + 1);
        } else if (part == "dns") {
            QStringList dns = s.value("dns").toStringList();
            dns << line;
            s["dns"] = dns;
        }
    }
    if (os.size() >= 1) s["os"] = os.at(0);
    if (os.size() >= 2) s["kernel"] = os.at(1);
    if (os.size() >= 3) s["hostname"] = os.at(2);
    return s;
}

QString sshCommand(const QVariantMap &host) {
    QStringList parts{"ssh"};
    static const QRegularExpression plain("^[A-Za-z0-9_@%+=:,./-]+$");
    for (const QString &arg : sshArguments(host))
        parts << (plain.match(arg).hasMatch() ? arg : "'" + QString(arg).replace("'", "'\\''") + "'");
    return parts.join(' ');
}

// The connection type a well-known port names in "host:port" or
// "user@host:port": 22 SSH, 3389 RDP, 5900 to 5999 VNC. Empty otherwise.
static QString portProtocol(const QString &word) {
    const QString target = word.section('@', -1);
    if (target.count(':') != 1)
        return {};
    bool ok = false;
    const int port = target.section(':', 1).toInt(&ok);
    if (!ok || target.section(':', 0, 0).isEmpty())
        return {};
    if (port == 22) return QStringLiteral("ssh");
    if (port == 3389) return QStringLiteral("rdp");
    if (port >= 5900 && port <= 5999) return QStringLiteral("vnc");
    return {};
}

QVariantMap parseQuick(const QString &raw) {
    QStringList words = raw.trimmed().split(QRegularExpression("\\s+"), Qt::SkipEmptyParts);
    if (words.isEmpty())
        return {};
    static const QStringList protocols{"ssh", "rdp", "vnc", "spice"};
    QString protocol = "ssh";
    if (protocols.contains(words.first().toLower())) {
        protocol = words.takeFirst().toLower();
        if (words.isEmpty())
            return {};
    } else if (!words.first().contains('@') && portProtocol(words.first()).isEmpty()) {
        // A bare word is a search, not a connection; a bare host:port with a
        // well-known port (22, 3389, 5900 to 5999) is a connection (Tony, 2026-12-03).
        return {};
    } else {
        const QString byPort = portProtocol(words.first());
        if (!byPort.isEmpty())
            protocol = byPort;
    }
    QString target = words.takeFirst();
    QString user;
    int port = 0;
    if (target.contains('@')) {
        user = target.section('@', 0, -2);
        target = target.section('@', -1);
    }
    // host:port, but leave IPv6 addresses alone.
    if (target.count(':') == 1) {
        port = target.section(':', 1).toInt();
        target = target.section(':', 0, 0);
    }
    // "ssh host -p 2222" as people type it.
    const int p = words.indexOf("-p");
    if (protocol == "ssh" && p >= 0 && p + 1 < words.size()) {
        port = words.at(p + 1).toInt();
        words.remove(p, 2);
    }
    if (target.isEmpty())
        return {};
    QVariantMap h{{"protocol", protocol}, {"address", target}, {"user", user}, {"name", target},
                  {"options", words.join(' ')}};
    h["port"] = port > 0 ? port : (protocol == "rdp" ? 3389 : protocol == "ssh" ? 22 : 5900);
    return h;
}

Launch command(const QVariantMap &host, const QString &rdpDefaults, const QString &krb5Config,
               const QString &logPath, const QString &custom) {
    Launch l;
    const QString protocol = host.value("protocol").toString();
    const QString address = host.value("address").toString();
    const QString name = host.value("name").toString();
    const int port = host.value("port").toInt();
    const QStringList extra = safeOptions("spice", host.value("options").toString(), OptionUse::Connect);

    const QStringList customWords = splitOptions(custom);
    if (!customWords.isEmpty()) {
        const QString user = host.value("user").toString();
        const QString targetText = user.isEmpty() ? address : user + "@" + address;
        QStringList words;
        for (QString w : customWords) {
            w.replace("{host}", address).replace("{port}", QString::number(port)).replace("{user}", user)
             .replace("{target}", targetText).replace("{name}", name);
            words << w;
        }
        l.program = words.takeFirst();
        l.arguments = words;
        if (QStandardPaths::findExecutable(l.program).isEmpty() && !QFileInfo(l.program).isExecutable())
            l.missingTool = l.program;
        return l;
    }

    const QString client = clientFor(protocol);
    if (QStandardPaths::findExecutable(client).isEmpty()) {
        l.missingTool = client;
        l.package = packageFor(protocol);
    }

    if (protocol == "ssh") {
        // Its own window: the terminal Omarchy is set to use, through the desktop standard launcher.
        QString terminal = "xdg-terminal-exec";
        if (QStandardPaths::findExecutable(terminal).isEmpty()) {
            l.missingTool = terminal;
            l.package = "xdg-terminal-exec";
        }
        l.program = terminal;
        l.arguments << "--app-id=ji.ssh" << QString("--title=%1").arg(name) << "--" << "ssh"
                    << sshArguments(host);
        return l;
    }

    if (protocol == "rdp") {
        // FreeRDP reads the password from stdin when it is piped in (/from-stdin),
        // so the keyring lookup and FreeRDP run together in a small sh pipeline.
        // Every value goes in as a positional argument, never pasted into the script.
        // FreeRDP's errors go to `log`, and its exit code to `log.exit` when it
        // ends, so Ji can say why a connection failed (Connector::rdpError).
        const QString user = host.value("user").toString();
        const QString script = QStringLiteral(
            "export KRB5_CONFIG=\"$1\" WLOG_LEVEL=\"${WLOG_LEVEL:-ERROR}\"; host=\"$2\"; user=\"$3\"; log=\"$4\"; shift 4; "
            "pass=$(secret-tool lookup service ji protocol rdp host \"$host\" user \"$user\" 2>/dev/null); "
            "if [ -n \"$pass\" ]; then printf '%s\\n' \"$pass\" | xfreerdp3 /from-stdin:force \"$@\" 2>\"$log\"; "
            "else xfreerdp3 \"$@\" </dev/null 2>\"$log\"; fi; "
            "echo $? >\"$log.exit\"");
        l.program = "sh";
        l.arguments << "-c" << script << "ji-rdp" << krb5Config << address << user << logPath;
        l.arguments << rdpArguments(host, rdpDefaults) << QString("/title:%1").arg(name);
        return l;
    }

    // VNC and Spice: remote-viewer asks for any password itself. Ji's VNC
    // options are for the VNC inside Ji (libvncclient); an external VNC app
    // keeps its own settings. Spice opens only outside, so its options go along.
    l.program = "remote-viewer";
    l.arguments << QString("--title=%1").arg(name) << (protocol == "spice" ? extra : QStringList())
                << QString("%1://%2:%3").arg(protocol, address).arg(port);
    return l;
}

}
