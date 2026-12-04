#pragma once

#include <QImage>
#include <QMutex>
#include <QQuickPaintedItem>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>
#include <atomic>
#include <thread>

struct rdp_context;
struct s_cliprdr_client_context;
struct s_disp_client_context;

// One RDP session drawn inside Ji with the FreeRDP library. FreeRDP runs
// in its own thread and draws into memory (its software GDI); every finished
// frame is copied here and painted. Mouse, wheel and keys go to the remote
// desktop while the item has focus; text on the clipboard is shared both
// ways; with "follow the window" the remote desktop resizes with Ji.
class RdpView : public QQuickPaintedItem {
    Q_OBJECT
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
    // "fit" (whole desktop, shape kept), "stretch" (fills the item), "actual" (1:1).
    Q_PROPERTY(QString scaling READ scaling WRITE setScaling NOTIFY scalingChanged)
    // Every key goes to the remote, Ji's own shortcuts too.
    Q_PROPERTY(bool grabKeys READ grabKeys WRITE setGrabKeys NOTIFY grabKeysChanged)
    // Keys that reach Ji even with grabKeys on (Super+B: keyboard standard, rule 7).
    Q_PROPERTY(QStringList passKeys MEMBER m_passKeys)
    // The remote desktop's size in pixels, and in this item's units (for 1:1).
    Q_PROPERTY(QSize frameSize READ frameSize NOTIFY frameSizeChanged)
    Q_PROPERTY(QSizeF frameSizeInItem READ frameSizeInItem NOTIFY frameSizeChanged)
    // The space the session has on screen; with "follow the window" the
    // remote desktop is asked for this size (the item itself can be larger at 1:1).
    Q_PROPERTY(QSizeF viewportSize READ viewportSize WRITE setViewportSize NOTIFY viewportSizeChanged)

public:
    explicit RdpView(QQuickItem *parent = nullptr);
    ~RdpView() override;

    // `arguments` are FreeRDP options (Connector::rdpArguments); the password
    // is looked up in the keyring entry for `address` and `user` on the
    // FreeRDP thread, so it never passes through QML. `display` holds
    // resolution ("window", "screen", "custom"), width, height, textScale.
    Q_INVOKABLE void start(const QStringList &arguments, const QString &address,
                           const QString &user, const QVariantMap &display);
    Q_INVOKABLE void stop();
    // A quick connection's password, typed for this connection only and never
    // saved: used instead of the keyring by the next start().
    Q_INVOKABLE void setOncePassword(const QString &password) { m_oncePassword = password.toUtf8(); }
    Q_INVOKABLE void sendCtrlAltDel();
    Q_INVOKABLE void cycleScaling();

    bool connected() const { return m_connected; }
    QString scaling() const { return m_scaling; }
    void setScaling(const QString &s);
    bool grabKeys() const { return m_grabKeys; }
    void setGrabKeys(bool on);
    QSize frameSize() const { return m_frameSize; }
    QSizeF frameSizeInItem() const;
    QSizeF viewportSize() const { return m_viewport; }
    void setViewportSize(const QSizeF &size);
    void paint(QPainter *painter) override;

    // Called from the FreeRDP thread.
    void frameFromRdp(const uchar *data, int width, int height, int stride);
    void channelConnected(const char *name, void *channel);
    void channelDisconnected(const char *name);
    unsigned clipboardMonitorReady();
    unsigned clipboardServerFormatList(const void *list);
    unsigned clipboardServerDataRequest(const void *request);
    unsigned clipboardServerDataResponse(const void *response);
    void displayControlReady();

signals:
    void connectedChanged();
    void scalingChanged();
    void grabKeysChanged();
    void frameSizeChanged();
    void viewportSizeChanged();
    // code 0: the session ended normally (logged off, closed there);
    // 255: it failed or dropped, with a plain-words reason.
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
    void run(QString address, QString user);
    void finishFromRdp(int code, const QString &reason);
    QRectF targetRect() const;
    bool toRemote(QPointF p, int &x, int &y);
    void sendKey(QKeyEvent *e, bool down);
    void sendScancode(quint32 sc, bool down);
    void sendMouse(quint16 flags, QPointF p);
    QSize wantedDesktopSize() const;
    void sendLayout();
    void localClipboardChanged();
    void sendClipboardFormats();

    rdp_context *m_context = nullptr;
    std::thread m_thread;
    std::atomic<bool> m_live{false};
    std::atomic<bool> m_stopping{false};
    bool m_connected = false;
    QMutex m_frameLock;
    QImage m_frame;
    QSize m_frameSize;
    QString m_scaling = QStringLiteral("fit");
    bool m_grabKeys = false;
    QStringList m_passKeys;
    bool passes(QEvent *e) const;
    QList<quint32> m_downKeys;
    // A Super press is held back until we know whether it belongs to one of
    // Ji's shortcuts (Super+B): sent with the next key that reaches the
    // remote, sent as a tap if released alone, dropped if Ji took the chord.
    quint32 m_heldSuper = 0;
    bool m_superUsed = false;
    void flushSuper();

    // Display
    QString m_resolution = QStringLiteral("window");
    QSize m_customSize;
    int m_textScale = 100;
    QSizeF m_viewport;
    QTimer m_layoutTimer;
    std::atomic<s_disp_client_context *> m_disp{nullptr};
    std::atomic<bool> m_dispReady{false};
    QSize m_lastLayout;

    // Clipboard (text): what this machine has, for the remote to fetch.
    std::atomic<s_cliprdr_client_context *> m_clip{nullptr};
    std::atomic<bool> m_clipReady{false};
    QMutex m_clipLock;
    QString m_localText;
    bool m_ignoreLocalChange = false;
};
