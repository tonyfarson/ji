#pragma once

#include <QStringList>

#include <QImage>
#include <QMutex>
#include <QQuickPaintedItem>
#include <QVector>
#include <atomic>
#include <thread>

struct _rfbClient;

// One VNC session drawn inside Ji with libvncclient (from LibVNCServer).
// The library runs in its own thread, which owns the connection: it draws
// into memory, every finished update is copied here and painted, and mouse
// and keys wait in a queue for that thread to send. Offers the same calls as
// RdpView, so sessions, tiles and the fullscreen bar treat both alike.
// The remote desktop keeps its own size for now: libvncclient 0.9.15 drops
// TigerVNC's resize replies (fixed upstream in 041ea57, not yet released).
class VncView : public QQuickPaintedItem {
    Q_OBJECT
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
    // Whether the link is encrypted (TLS or VeNCrypt); plain VNC is not.
    Q_PROPERTY(bool encrypted READ encrypted NOTIFY connectedChanged)
    // "fit" (whole desktop, shape kept), "stretch" (fills the item), "actual" (1:1).
    Q_PROPERTY(QString scaling READ scaling WRITE setScaling NOTIFY scalingChanged)
    // Every key goes to the remote, Ji's own shortcuts too.
    Q_PROPERTY(bool grabKeys READ grabKeys WRITE setGrabKeys NOTIFY grabKeysChanged)
    // Keys that reach Ji even with grabKeys on (Super+B: keyboard standard, rule 7).
    Q_PROPERTY(QStringList passKeys MEMBER m_passKeys)
    Q_PROPERTY(QSize frameSize READ frameSize NOTIFY frameSizeChanged)
    Q_PROPERTY(QSizeF frameSizeInItem READ frameSizeInItem NOTIFY frameSizeChanged)

public:
    explicit VncView(QQuickItem *parent = nullptr);
    ~VncView() override;

    // The password is looked up in the keyring entry for `address` and
    // `user` on the VNC thread, so it never passes through QML.
    // `options` is the host's options line: libvncclient's own -encodings,
    // -compress, -quality and -scale, plus Ji's -viewonly (see vncOptions()).
    Q_INVOKABLE void start(const QString &address, int port, const QString &user, const QString &options = QString());
    Q_INVOKABLE void stop();
    // A quick connection's password, typed for this connection only and never
    // saved: used instead of the keyring by the next start().
    Q_INVOKABLE void setOncePassword(const QString &password) { m_oncePassword = password.toUtf8(); }
    Q_INVOKABLE void sendCtrlAltDel();
    Q_INVOKABLE void cycleScaling();

    bool connected() const { return m_connected; }
    bool encrypted() const { return m_encrypted; }
    QString scaling() const { return m_scaling; }
    void setScaling(const QString &s);
    bool grabKeys() const { return m_grabKeys; }
    void setGrabKeys(bool on);
    QSize frameSize() const { return m_frameSize; }
    QSizeF frameSizeInItem() const;
    void paint(QPainter *painter) override;

    // Called from the VNC thread.
    bool resizeFromVnc(_rfbClient *client);
    void frameFromVnc(_rfbClient *client);
    char *passwordForVnc();

signals:
    void connectedChanged();
    void scalingChanged();
    void grabKeysChanged();
    void frameSizeChanged();
    // code 0: the session ended normally; 255: it failed or dropped, with a
    // plain-words reason.
    void finished(int code, const QString &reason);

protected:
    bool event(QEvent *e) override;
    void keyPressEvent(QKeyEvent *e) override;
    void keyReleaseEvent(QKeyEvent *e) override;
    void mousePressEvent(QMouseEvent *e) override;
    void mouseReleaseEvent(QMouseEvent *e) override;
    void mouseMoveEvent(QMouseEvent *e) override;
    void hoverMoveEvent(QHoverEvent *e) override;
    void wheelEvent(QWheelEvent *e) override;
    void focusOutEvent(QFocusEvent *e) override;

private:
    QByteArray m_oncePassword;
    struct Input { bool key; quint32 keysym; bool down; int x, y, buttons; };

    void run(QString address, int port, QString user, QStringList extra);
    void finishFromVnc(int code, const QString &reason);
    QRectF targetRect() const;
    bool toRemote(QPointF p, int &x, int &y);
    void queue(const Input &in);
    void sendKeysym(quint32 keysym, bool down);
    void sendKey(QKeyEvent *e, bool down);
    void sendPointer(QPointF p);
    void flushSuper();

    std::thread m_thread;
    std::atomic<bool> m_live{false};
    std::atomic<bool> m_viewOnly{false};
    std::atomic<bool> m_stopping{false};
    bool m_connected = false;
    bool m_encrypted = false;
    QByteArray m_password;          // VNC thread only
    bool m_passwordAsked = false;   // VNC thread only
    QMutex m_frameLock;
    QImage m_frame;
    QSize m_frameSize;
    QString m_scaling = QStringLiteral("fit");
    bool m_grabKeys = false;
    QStringList m_passKeys;
    bool passes(QEvent *e) const;
    int m_buttons = 0;
    QMutex m_inputLock;
    QVector<Input> m_input;
    QList<quint32> m_downKeys;
    // A Super press is held back until we know whether it belongs to one of
    // Ji's shortcuts (Super+B), as in RdpView.
    quint32 m_heldSuper = 0;
    bool m_superUsed = false;
};
