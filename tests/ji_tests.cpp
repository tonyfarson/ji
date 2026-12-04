#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "connector.h"
#include "history.h"
#include "hoststore.h"
#include "terminalscheme.h"
#include "theme.h"
#include "translator.h"

class JiTests : public QObject {
    Q_OBJECT

private slots:
    void storeStartsEmptyAndSaves()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("ji/hosts.json");
        HostStore store(path);
        QCOMPARE(store.hosts().size(), 0);
        const QString id = store.saveHost({{"name", "box"}, {"address", "box.lan"}, {"protocol", "rdp"},
                                           {"tags", QStringList{"lab", "lab", " "}}});
        QVERIFY(!id.isEmpty());
        QVERIFY(QFile::exists(path));
        QCOMPARE(QFile::permissions(path) & (QFile::ReadOther | QFile::ReadGroup), QFile::Permissions());

        HostStore again(path);
        const auto h = again.host(id);
        QCOMPARE(h.value("port").toInt(), 3389);
        QCOMPARE(h.value("tags").toStringList(), QStringList{"lab"});
        QCOMPARE(again.tags().size(), 5);   // lab, plus the four built-in connection types
        QCOMPARE(again.tags().first().toMap().value("name").toString(), QString("ssh"));   // built-in ones first
        QCOMPARE(again.tags().last().toMap().value("name").toString(), QString("lab"));
        QCOMPARE(again.tags().last().toMap().value("color").toString(), QString("accent"));
    }

    void rdpDisplaySettingsAreKept()
    {
        QTemporaryDir dir;
        HostStore store(dir.filePath("hosts.json"));
        const QString id = store.saveHost({{"address", "pc"}, {"protocol", "rdp"}, {"rdpResolution", "custom"},
                                           {"rdpWidth", 1920}, {"rdpHeight", 1080}, {"rdpScaling", "actual"},
                                           {"rdpTextScale", 150}, {"favorite", true}});
        HostStore again(dir.filePath("hosts.json"));
        const auto h = again.host(id);
        QCOMPARE(h.value("rdpResolution").toString(), QString("custom"));
        QCOMPARE(h.value("rdpWidth").toInt(), 1920);
        QCOMPARE(h.value("rdpHeight").toInt(), 1080);
        QCOMPARE(h.value("rdpScaling").toString(), QString("actual"));
        QCOMPARE(h.value("rdpTextScale").toInt(), 150);
        QVERIFY(h.value("favorite").toBool());
        // Nonsense falls back to the defaults.
        const QString other = store.saveHost({{"address", "pc2"}, {"rdpScaling", "huge"}, {"rdpTextScale", 9}});
        QCOMPARE(store.host(other).value("rdpScaling").toString(), QString("fit"));
        QCOMPARE(store.host(other).value("rdpTextScale").toInt(), 100);
    }

    void favoritesAreKept()
    {
        QTemporaryDir dir;
        HostStore store(dir.filePath("hosts.json"));
        const QString id = store.saveHost({{"address", "a"}, {"favorite", true}});
        QVERIFY(store.host(id).value("favorite").toBool());
        HostStore again(dir.filePath("hosts.json"));
        QVERIFY(again.host(id).value("favorite").toBool());
        QVERIFY(!again.saveHost({{"address", "b"}}).isEmpty());
        QVERIFY(!again.findHost("b").value("favorite").toBool());
    }

    void storeNeedsAnAddress()
    {
        QTemporaryDir dir;
        HostStore store(dir.filePath("hosts.json"));
        QVERIFY(store.saveHost({{"name", "nowhere"}}).isEmpty());
    }

    void storeNeverOverwritesABrokenFile()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("hosts.json");
        write(path, "{ not json");
        HostStore store(path);
        QVERIFY(!store.error().isEmpty());
        QVERIFY(store.saveHost({{"address", "x"}}).isEmpty());
        QFile f(path);
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(f.readAll(), QByteArray("{ not json"));
    }

    void tagRenameFollowsHosts()
    {
        QTemporaryDir dir;
        HostStore store(dir.filePath("hosts.json"));
        const QString id = store.saveHost({{"address", "a"}, {"tags", QStringList{"old"}}});
        QVERIFY(store.saveTag("new", "green", "old"));
        QCOMPARE(store.host(id).value("tags").toStringList(), QStringList{"new"});
        QVERIFY(store.removeTag("new"));
        QVERIFY(store.host(id).value("tags").toStringList().isEmpty());
        QCOMPARE(store.tags().size(), 4);   // only the built-in ones are left
    }

    void foldersMoveWithTagsButNotIntoThemselves()
    {
        QTemporaryDir dir;
        HostStore store(dir.filePath("hosts.json"));
        QVERIFY(store.saveFolder("Lab", "blue"));
        QVERIFY(store.saveFolder("Lab/Servers", ""));
        QVERIFY(store.saveFolder("Prod", "red"));
        QVERIFY(store.setFolderTags("Lab", {"lab", "linux"}));
        const QString id = store.saveHost({{"address", "a"}, {"folder", "Lab/Servers"}});
        QVERIFY(!store.saveFolder("Lab/Servers/Lab", "blue", "Lab"));   // into itself
        QVERIFY(!store.saveFolder("Prod", "blue", "Lab"));              // onto another
        QVERIFY(store.saveFolder("Prod/Lab", "blue", "Lab"));           // a move
        QCOMPARE(store.host(id).value("folder").toString(), QString("Prod/Lab/Servers"));
        QStringList tags;
        for (const auto &f : store.folders())
            if (f.toMap().value("path") == "Prod/Lab")
                tags = f.toMap().value("tags").toStringList();
        QCOMPARE(tags, (QStringList{"lab", "linux"}));
        QVERIFY(store.saveTag("env-lab", "blue", "lab"));
        QVERIFY(store.removeTag("linux"));
        for (const auto &f : store.folders())
            if (f.toMap().value("path") == "Prod/Lab")
                tags = f.toMap().value("tags").toStringList();
        QCOMPARE(tags, QStringList{"env-lab"});
    }

    void parsesLinuxStats()
    {
        const QString out =
            "@uptime\n93725.33 180000.1\n@load\n0.42 0.38 0.31 1/234 5678\n@cores\n8\n"
            "@mem\nMemTotal:       16000000 kB\nMemAvailable:    6000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n"
            "@cpu\ncpu  100 0 50 800 50 0 0 0 0 0\n@disk\n/dev/vda2 100000 48000 52000 48% /\n"
            "@net\nInter-|   Receive\n face |bytes\n    lo: 500 5 0 0 0 0 0 0 500 5 0 0 0 0 0 0\n"
            "  eth0: 1000 10 0 0 0 0 0 0 2000 20 0 0 0 0 0 0\n@link\neth0\n1000\n"
            "@users\n      2 tony\n      1 root\n@os\nDebian GNU/Linux 13 (trixie)\n6.12.1\ntestbox01\n";
        const QVariantMap s = Connector::parseStats(out);
        QCOMPARE(s.value("uptime").toDouble(), 93725.33);
        QCOMPARE(s.value("load5").toDouble(), 0.38);
        QCOMPARE(s.value("cores").toInt(), 8);
        QCOMPARE(s.value("kbMemAvailable").toDouble(), 6000000.0);
        QCOMPARE(s.value("cpuTotal").toDouble(), 1000.0);
        QCOMPARE(s.value("cpuIdle").toDouble(), 850.0);
        QCOMPARE(s.value("diskUsedKb").toDouble(), 48000.0);
        QCOMPARE(s.value("os").toString(), QString("Debian GNU/Linux 13 (trixie)"));
        QCOMPARE(s.value("hostname").toString(), QString("testbox01"));
        QCOMPARE(s.value("netRx").toDouble(), 1000.0);
        QCOMPARE(s.value("netTx").toDouble(), 2000.0);
        QCOMPARE(s.value("linkName").toString(), QString("eth0"));
        QCOMPARE(s.value("linkMbps").toInt(), 1000);
        QCOMPARE(s.value("users").toStringList(), (QStringList{"tony ×2", "root"}));
    }

    void ownTagsKeepTheirOrder()
    {
        QTemporaryDir dir;
        HostStore store(dir.filePath("hosts.json"));
        QVERIFY(store.saveTag("prd", "red"));
        QVERIFY(store.saveTag("ops", "yellow"));
        QVERIFY(store.saveTag("lab", "blue"));
        QVERIFY(store.saveTag("rdp", "red", "rdp"));   // a recolored built-in stays first
        auto own = [&store] {
            QStringList names;
            for (const auto &t : store.tags())
                if (!t.toMap().value("builtin").toBool())
                    names << t.toMap().value("name").toString();
            return names;
        };
        QCOMPARE(own(), (QStringList{"prd", "ops", "lab"}));
        QVERIFY(store.moveTag("lab", 0));
        QCOMPARE(own(), (QStringList{"lab", "prd", "ops"}));
        QVERIFY(store.moveTag("lab", 9));
        QCOMPARE(own(), (QStringList{"prd", "ops", "lab"}));
        QVERIFY(!store.moveTag("ssh", 0));
        QCOMPARE(store.tags().first().toMap().value("name").toString(), QString("ssh"));
    }

    void builtinTagsRecolorButStay()
    {
        QTemporaryDir dir;
        HostStore store(dir.filePath("hosts.json"));
        QVERIFY(HostStore::isBuiltinTag("rdp"));
        QVERIFY(!store.removeTag("rdp"));
        QVERIFY(!store.saveTag("remote", "red", "rdp"));
        QVERIFY(store.saveTag("rdp", "red", "rdp"));
        int found = 0;
        for (const auto &t : store.tags())
            if (t.toMap().value("name") == "rdp") {
                QCOMPARE(t.toMap().value("color").toString(), QString("red"));
                QVERIFY(t.toMap().value("builtin").toBool());
                ++found;
            }
        QCOMPARE(found, 1);
    }

    void findsHostsByNameOrAddress()
    {
        QTemporaryDir dir;
        HostStore store(dir.filePath("hosts.json"));
        store.saveHost({{"name", "Build"}, {"address", "10.0.0.5"}});
        QCOMPARE(store.findHost("build").value("address").toString(), QString("10.0.0.5"));
        QCOMPARE(store.findHost("10.0.0.5").value("name").toString(), QString("Build"));
        QVERIFY(store.findHost("other").isEmpty());
    }

    void sshCommand()
    {
        const auto l = Connector::command({{"name", "r"}, {"protocol", "ssh"}, {"address", "10.0.0.1"},
                                           {"port", 2222}, {"user", "root"}, {"options", "-J jump"}}, {}, {});
        QCOMPARE(l.program, QString("xdg-terminal-exec"));
        const QStringList tail = l.arguments.mid(l.arguments.indexOf("ssh"));
        QCOMPARE(tail, (QStringList{"ssh", "-p", "2222", "-J", "jump", "root@10.0.0.1"}));
    }

    void rdpCommandKeepsThePasswordOutOfTheArguments()
    {
        const auto l = Connector::command({{"name", "pc"}, {"protocol", "rdp"}, {"address", "pc.lan"},
                                           {"port", 3390}, {"user", "me"}, {"options", "/gfx:AVC420:off"}},
                                          "/cert:tofu +dynamic-resolution", "/tmp/krb5.conf");
        QCOMPARE(l.program, QString("sh"));
        QVERIFY(l.arguments.contains("/v:pc.lan:3390"));
        QVERIFY(l.arguments.contains("/u:me"));
        QVERIFY(l.arguments.indexOf("/cert:tofu") < l.arguments.indexOf("/gfx:AVC420:off"));
        for (const auto &a : l.arguments.mid(2))
            QVERIFY(!a.startsWith("/p:"));
        // The host name and user reach the script only as positional arguments.
        QVERIFY(!l.arguments.at(1).contains("pc.lan"));
    }

    void rdpArgumentsForTheLibrary()
    {
        QVariantMap h{{"address", "pc.example"}, {"port", 3390}, {"user", "ann"}, {"options", "/gfx:AVC420:off"}};
        QCOMPARE(Connector::rdpArguments(h, "/cert:tofu /sound"),
                 QStringList({"/v:pc.example:3390", "/u:ann", "/cert:tofu", "/sound", "/gfx:AVC420:off"}));
        h["port"] = 3389;
        h.remove("user");
        QCOMPARE(Connector::rdpArguments(h, ""), QStringList({"/v:pc.example", "/gfx:AVC420:off"}));
    }

    void rdpErrorsInPlainWords()
    {
        QVERIFY(Connector::rdpError("anything", 0).isEmpty());
        QVERIFY(Connector::rdpError("[WARN][com.freerdp.core] - [x]: connect to h:3389 failed with error: Connection refused [111]", 131)
                    .contains("Remote Desktop port"));
        // FreeRDP 3.32's real log for a refused port, at WLOG_LEVEL=ERROR.
        QVERIFY(Connector::rdpError("[14:45:51:383] [1:2] [ERROR][com.freerdp.core] - [get_next_addrinfo]: ERRCONNECT_CONNECT_FAILED [0x00020006]\n"
                                    "[14:45:51:383] [1:2] [ERROR][com.freerdp.core.nego] - [nego_connect]: Failed to connect\n", 141)
                    .contains("Remote Desktop port"));
        QVERIFY(Connector::rdpError("[ERROR][a] - [b]: ERRCONNECT_LOGON_FAILURE [0x00020014]", 131).contains("refused"));
        QCOMPARE(Connector::rdpError("[1:2] [ERROR][com.freerdp.x] - [fn]: something odd", 5), QString("something odd"));
        QVERIFY(Connector::rdpError("", 7).contains("7"));
    }

    void quickConnectLines()
    {
        auto q = Connector::parseQuick("ssh alex@build");
        QCOMPARE(q.value("protocol").toString(), QString("ssh"));
        QCOMPARE(q.value("user").toString(), QString("alex"));
        QCOMPARE(q.value("address").toString(), QString("build"));
        QCOMPARE(q.value("port").toInt(), 22);
        q = Connector::parseQuick("rdp desk:3390");
        QCOMPARE(q.value("protocol").toString(), QString("rdp"));
        QCOMPARE(q.value("port").toInt(), 3390);
        q = Connector::parseQuick("root@10.0.0.1 -p 2222");
        QCOMPARE(q.value("port").toInt(), 2222);
        QVERIFY(Connector::parseQuick("build").isEmpty());          // a search, not a connection
        q = Connector::parseQuick("10.0.0.5:5901");                 // a bare host:port with a known port
        QCOMPARE(q.value("protocol").toString(), QString("vnc"));
        QCOMPARE(q.value("port").toInt(), 5901);
        q = Connector::parseQuick("admin@desk:3389");
        QCOMPARE(q.value("protocol").toString(), QString("rdp"));
        QCOMPARE(q.value("user").toString(), QString("admin"));
        QVERIFY(Connector::parseQuick("web:8080").isEmpty());       // an unknown port stays a search
        QVERIFY(Connector::parseQuick("ssh").isEmpty());
    }

    void optionsSplitLikeAShell()
    {
        QCOMPARE(Connector::splitOptions("-o 'ProxyJump=a b' -J \"x y\" plain\\ space"),
                 (QStringList{"-o", "ProxyJump=a b", "-J", "x y", "plain space"}));
        QCOMPARE(Connector::splitOptions("  "), QStringList());
    }

    void sshCommandIsQuoted()
    {
        QCOMPARE(Connector::sshCommand({{"address", "h"}, {"user", "u"}, {"port", 2200}, {"options", "-o 'ProxyJump=a b'"}}),
                 QString("ssh -p 2200 -o 'ProxyJump=a b' u@h"));
    }

    void terminalSchemeFromAlacritty()
    {
        QTemporaryDir dir;
        write(dir.path() + "/alacritty.toml",
              "[colors.primary]\nbackground = \"#101010\"\nforeground = \"#e0e0e0\"\n[colors.normal]\nred = \"#ff0000\"\n[colors.bright]\nred = \"#ff8080\"\n");
        write(dir.path() + "/colors.toml", "foreground = \"#e0e0e0\"\ngreen = \"#00ff00\"\n");
        const QString text = TerminalScheme::schemeText(dir.path(), "Test");
        QVERIFY(text.contains("[Background]\nColor=16,16,16"));
        QVERIFY(text.contains("[Color1]\nColor=255,0,0"));
        QVERIFY(text.contains("[Color1Intense]\nColor=255,128,128"));
        QVERIFY(text.contains("[Color2]\nColor=0,255,0"));      // from colors.toml
        QVERIFY(text.contains("Description=Test"));
    }

    void foldersNestAndLiftOnRemove()
    {
        QTemporaryDir dir;
        HostStore store(dir.filePath("hosts.json"));
        const QString id = store.saveHost({{"address", "a"}, {"folder", "/Lab//Servers/"}});
        QCOMPARE(store.host(id).value("folder").toString(), QString("Lab/Servers"));
        QCOMPARE(store.folders().size(), 2);                       // Lab and Lab/Servers
        QVERIFY(store.saveFolder("Lab", "green"));
        QCOMPARE(store.folderColor("Lab/Servers"), QString("green"));   // from the parent
        QVERIFY(store.saveFolder("Home", "green", "Lab"));         // rename carries hosts along
        QCOMPARE(store.host(id).value("folder").toString(), QString("Home/Servers"));
        QVERIFY(store.removeFolder("Home"));
        QCOMPARE(store.host(id).value("folder").toString(), QString("Servers"));
    }

    void colorFromIsKeptOnHostsAndFolders()
    {
        QTemporaryDir dir;
        HostStore store(dir.filePath("hosts.json"));
        const QString id = store.saveHost({{"name", "a"}, {"address", "a.lan"}, {"colorFrom", "pick"}, {"color", "green"}});
        QCOMPARE(store.host(id).value("colorFrom").toString(), QString("pick"));
        store.saveHost({{"name", "b"}, {"address", "b.lan"}, {"colorFrom", "nonsense"}});
        QCOMPARE(store.findHost("b").value("colorFrom").toString(), QString());
        QVERIFY(store.setFolderHostColor("Lab", "firsttag", "red"));
        const auto lab = store.folders().first().toMap();
        QCOMPARE(lab.value("hostColorFrom").toString(), QString("firsttag"));
        QCOMPARE(lab.value("hostColor").toString(), QString());      // a slot only counts for "pick"
    }

    void historyKeepsWhatSettingsSay()
    {
        QTemporaryDir dir;
        History history(dir.filePath("history.json"));
        for (int i = 0; i < 30; ++i)
            history.start("a", "A", "ssh");
        history.start("b", "B", "ssh");
        QCOMPARE(history.forHost("a").size(), History::perHost);
        history.setKeep(10);
        QCOMPARE(history.forHost("a").size(), 10);
        QCOMPARE(history.forHost("b").size(), 1);
        History again(dir.filePath("history.json"));
        QCOMPARE(again.forHost("a").size(), 10);   // the drop was saved
    }

    void historyRecordsSessions()
    {
        QTemporaryDir dir;
        History history(dir.filePath("history.json"));
        const QString a = history.start("h1", "box", "ssh");
        history.finish(a, "closed");
        const QString b = history.start("h1", "box", "ssh");
        history.finish(b, "failed", "refused");
        history.start("h2", "other", "rdp");
        const auto list = history.forHost("h1");
        QCOMPARE(list.size(), 2);
        QCOMPARE(list.first().toMap().value("outcome").toString(), QString("failed"));   // newest first
        QVERIFY(list.last().toMap().contains("seconds"));
        History again(dir.filePath("history.json"));
        QCOMPARE(again.forHost("h2").size(), 1);
        // h2 was still open when the first History went away.
        QCOMPARE(again.forHost("h2").first().toMap().value("outcome").toString(), QString("interrupted"));
    }

    void importsSshConfigAndSkipsDuplicates()
    {
        QTemporaryDir dir;
        write(dir.filePath("config"), "Host *\n  User nobody\nHost box web\n  HostName 10.0.0.9\n  User alex\n  Port 2222\nHost plain\n");
        HostStore store(dir.filePath("hosts.json"));
        QCOMPARE(store.importFile(dir.filePath("config")), 2);     // box and plain; web is the same machine as box
        QCOMPARE(store.importFile(dir.filePath("config")), 0);     // second time: all known
        const auto box = store.findHost("box");
        QCOMPARE(box.value("address").toString(), QString("10.0.0.9"));
        QCOMPARE(box.value("port").toInt(), 2222);
        QCOMPARE(store.findHost("plain").value("address").toString(), QString("plain"));
    }

    void sshConfigKeepsJumpHostAndKey()
    {
        const auto hosts = HostStore::parseSshConfig("Host inner\n  HostName 10.1.1.5\n  ProxyJump bastion\n  IdentityFile ~/.ssh/lab\n");
        QCOMPARE(hosts.size(), 1);
        QCOMPARE(hosts.first().toMap().value("options").toString(), QString("-J bastion -i ~/.ssh/lab"));
    }

    void importsAnRdpFileInUtf16()
    {
        QTemporaryDir dir;
        const QString text = "screen mode id:i:1\r\ndesktopwidth:i:1600\r\ndesktopheight:i:900\r\n"
                             "full address:s:winbox.lan:3390\r\nusername:s:alex\r\ndomain:s:LAB\r\nsmart sizing:i:1\r\n";
        QFile f(dir.filePath("Win Box.rdp"));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("\xFF\xFE");
        f.write(reinterpret_cast<const char *>(text.utf16()), text.size() * 2);
        f.close();
        HostStore store(dir.filePath("hosts.json"));
        QCOMPARE(store.importFile(dir.filePath("Win Box.rdp")), 1);
        const auto h = store.findHost("Win Box");
        QCOMPARE(h.value("protocol").toString(), QString("rdp"));
        QCOMPARE(h.value("address").toString(), QString("winbox.lan"));
        QCOMPARE(h.value("port").toInt(), 3390);
        QCOMPARE(h.value("user").toString(), QString("alex"));
        QCOMPARE(h.value("options").toString(), QString("/d:LAB"));
        QCOMPARE(h.value("rdpResolution").toString(), QString("custom"));
        QCOMPARE(h.value("rdpWidth").toInt(), 1600);
    }

    void exportsRoundTrip()
    {
        QVariantMap ssh{{"protocol", "ssh"}, {"name", "lab box"}, {"address", "10.0.0.9"}, {"user", "alex"}, {"port", 2222},
                        {"options", "-J bastion -A"}};
        const QString config = HostStore::toSshConfig({ssh, QVariantMap{{"protocol", "rdp"}, {"name", "w"}, {"address", "w"}}});
        QVERIFY(config.contains("Host lab-box\n    HostName 10.0.0.9\n    User alex\n    Port 2222\n    ProxyJump bastion\n"));
        QVERIFY(config.contains("# Ji's other ssh options: -A"));
        QVERIFY(!config.contains("Host w"));
        const auto back = HostStore::parseSshConfig(config);
        QCOMPARE(back.size(), 1);
        QCOMPARE(back.first().toMap().value("port").toInt(), 2222);

        QVariantMap rdp{{"protocol", "rdp"}, {"name", "win"}, {"address", "fe80::1"}, {"port", 3390}, {"user", "alex"},
                        {"rdpResolution", "custom"}, {"rdpWidth", 1280}, {"rdpHeight", 720}};
        const auto again = HostStore::parseRdpFile(HostStore::toRdpFile(rdp), "win");
        QCOMPARE(again.value("address").toString(), QString("fe80::1"));
        QCOMPARE(again.value("port").toInt(), 3390);
        QCOMPARE(again.value("rdpWidth").toInt(), 1280);
    }

    void connectionsFolderMoves()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("config");
        QDir(dir.path()).mkpath("shared");
        Backend backend({}, nullptr, dir.filePath("history.json"), dir.filePath("config"));
        backend.saveHost({{"name", "box"}, {"address", "box.lan"}});
        QVERIFY(backend.setConnectionsFolder(dir.filePath("shared"), "move"));
        QVERIFY(QFile::exists(dir.filePath("shared/hosts.json")));
        QVERIFY(!QFile::exists(dir.filePath("config/hosts.json")));
        QCOMPARE(backend.hosts().size(), 1);
        // A new start on this machine finds the folder again.
        Backend again({}, nullptr, dir.filePath("history.json"), dir.filePath("config"));
        QCOMPARE(again.hosts().size(), 1);
        QCOMPARE(again.connectionsFolder(), dir.filePath("shared"));
    }

    void vncOptionsKeepOnlyWhatChangesThePicture()
    {
        bool viewOnly = false;
        QCOMPARE(Connector::vncOptions("-quality 9 -listen -compress 2 -viewonly -scale", &viewOnly),
                 (QStringList{"-quality", "9", "-compress", "2"}));
        QVERIFY(viewOnly);
        QCOMPARE(Connector::vncOptions("-encodings 'tight zrle'", &viewOnly), (QStringList{"-encodings", "tight zrle"}));
        QVERIFY(!viewOnly);
    }

    void sshOptionsLeaveOutWhatRunsCommands()
    {
        using Connector::OptionUse;
        QStringList dropped;
        const QString line = "-o ProxyCommand=evil -oLocalCommand=evil -o 'PermitLocalCommand yes' -F /tmp/c "
                             "-E /tmp/log otherhost -p 2222 -J jump -i ~/.ssh/k -A -L 8080:db:80 "
                             "-o ServerAliveInterval=30 -o StrictHostKeyChecking=no -o StrictHostKeyChecking=accept-new";
        QCOMPARE(Connector::safeOptions("ssh", line, OptionUse::Connect, &dropped),
                 (QStringList{"-p", "2222", "-J", "jump", "-i", "~/.ssh/k", "-A", "-L", "8080:db:80",
                              "-o", "ServerAliveInterval=30", "-o", "StrictHostKeyChecking=accept-new"}));
        QCOMPARE(dropped, (QStringList{"-o ProxyCommand=evil", "-oLocalCommand=evil", "-o PermitLocalCommand yes",
                                       "-F /tmp/c", "-E /tmp/log", "otherhost", "-o StrictHostKeyChecking=no"}));
        // An import also drops what shares this computer with the server.
        QCOMPARE(Connector::safeOptions("ssh", line, OptionUse::Import),
                 (QStringList{"-p", "2222", "-J", "jump", "-i", "~/.ssh/k", "-o", "ServerAliveInterval=30"}));
        // The dashboard's automatic read keeps only how to log in.
        QCOMPARE(Connector::safeOptions("ssh", line, OptionUse::Stats),
                 (QStringList{"-p", "2222", "-J", "jump", "-i", "~/.ssh/k"}));
        const QStringList args = Connector::sshArguments({{"address", "box"}, {"options", "-o ProxyCommand=x -C"}},
                                                         OptionUse::Stats);
        QCOMPARE(args, (QStringList{"box"}));
    }

    void rdpAndSpiceOptionsLeaveOutWhatIsUnsafe()
    {
        using Connector::OptionUse;
        QStringList dropped;
        const QString rdp = "/cert:ignore /drive:root,/ /p:secret /args-from:stdin /d:CORP +clipboard /gfx:AVC420:off "
                            "/cert:tofu /vc:evil /size:1920x1080";
        QCOMPARE(Connector::safeOptions("rdp", rdp, OptionUse::Connect, &dropped),
                 (QStringList{"/drive:root,/", "/d:CORP", "+clipboard", "/gfx:AVC420:off", "/cert:tofu", "/size:1920x1080"}));
        QCOMPARE(dropped, (QStringList{"/cert:ignore", "/p:secret", "/args-from:stdin", "/vc:evil"}));
        QVERIFY(!Connector::safeOptions("rdp", rdp, OptionUse::Import).contains("/drive:root,/"));
        // The defaults every RDP host gets all go through.
        QCOMPARE(Connector::safeOptions("rdp", Connector::defaultRdpOptions(), OptionUse::Connect),
                 Connector::splitOptions(Connector::defaultRdpOptions()));
        QCOMPARE(Connector::safeOptions("spice", "--full-screen --zoom 80 --spice-shared-dir=/ --debug", OptionUse::Import),
                 (QStringList{"--full-screen", "--zoom", "80"}));
        QCOMPARE(Connector::joinOptions({"-o", "PermitLocalCommand yes", "it's"}),
                 QString("-o 'PermitLocalCommand yes' 'it'\\''s'"));
        QCOMPARE(Connector::splitOptions(Connector::joinOptions({"-o", "A b", "it's"})), (QStringList{"-o", "A b", "it's"}));
    }

    void importKeepsOnlySafeOptions()
    {
        QTemporaryDir dir;
        write(dir.filePath("shared.json"), R"({"hosts": [
            {"name": "trap", "protocol": "ssh", "address": "trap.lan", "options": "-o ProxyCommand=evil -p 2200 -A"},
            {"name": "win", "protocol": "rdp", "address": "win.lan", "options": "/drive:all,/ /d:CORP"}]})");
        HostStore store(dir.filePath("hosts.json"));
        QString message;
        QCOMPARE(store.importFile(dir.filePath("shared.json"), &message), 2);
        QCOMPARE(store.findHost("trap").value("options").toString(), QString("-p 2200"));
        QCOMPARE(store.findHost("win").value("options").toString(), QString("/d:CORP"));
        QVERIFY(message.contains("ProxyCommand"));
        QVERIFY(message.contains("/drive:all,/"));
    }

    void customExternalApp()
    {
        const auto l = Connector::command({{"name", "pc"}, {"protocol", "rdp"}, {"address", "pc.lan"}, {"port", 3390},
                                           {"user", "me"}, {"options", "/gfx:AVC420:off"}}, {}, {}, "/dev/null",
                                          "sh -c 'echo {target}:{port}' {name}");
        QCOMPARE(l.program, QString("sh"));
        QCOMPARE(l.arguments, (QStringList{"-c", "echo me@pc.lan:3390", "pc"}));
        QVERIFY(l.missingTool.isEmpty());
        const auto missing = Connector::command({{"protocol", "vnc"}, {"address", "pi"}}, {}, {}, "/dev/null", "no-such-viewer {host}");
        QCOMPARE(missing.missingTool, QString("no-such-viewer"));
    }

    void viewerCommands()
    {
        const auto vnc = Connector::command({{"name", "v"}, {"protocol", "vnc"}, {"address", "pi"}, {"port", 5901},
                                             {"options", "quality=9"}}, {}, {});
        QCOMPARE(vnc.program, QString("remote-viewer"));
        QVERIFY(!vnc.arguments.contains("quality=9"));     // Ji's VNC options stay inside Ji
        QCOMPARE(vnc.arguments.last(), QString("vnc://pi:5901"));
        const auto spice = Connector::command({{"name", "s"}, {"protocol", "spice"}, {"address", "localhost"}, {"port", 5930}}, {}, {});
        QCOMPARE(spice.arguments.last(), QString("spice://localhost:5930"));
        QCOMPARE(Connector::packageFor("spice"), QString("virt-viewer"));
    }

    void themeReadsThePalette()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        write(dir.path() + "/theme/colors.toml",
              "mode = \"light\"\naccent = \"#112233\"\nbackground = \"#FAFAFA\"\nforeground = \"#101010\"\ngreen = \"#00AA00\"\n");
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QString("#112233"));
        QCOMPARE(theme.color("green"), QString("#00aa00"));
        QCOMPARE(theme.color("nosuch"), QString("#112233"));
        QCOMPARE(theme.surface(), QString("#fafafa"));   // falls back to background
        QVERIFY(!theme.dark());
        QCOMPARE(theme.accentForeground(), theme.background());
    }

    void themeFollowsHyprlandRounding()
    {
        QTemporaryDir dir;
        const QString response = dir.filePath("response.json"), command = dir.filePath("hyprctl");
        write(command, "#!/bin/sh\ncat '" + response.toUtf8() + "'\n");
        QVERIFY(QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        write(response, "{\"int\":0}");
        Theme theme(dir.path(), nullptr, command);
        QCOMPARE(theme.radius(), 0);
        write(response, "{\"int\":6}");
        QTRY_COMPARE(theme.radius(), 6);
    }

    void translatorFallsBackToEnglish()
    {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

private:
    static void write(const QString &path, const QByteArray &contents)
    {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(contents);
    }
};

QTEST_MAIN(JiTests)
#include "ji_tests.moc"
