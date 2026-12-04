// VncItem: a Qt Quick item that runs one libvncclient connection and paints its screen.
#pragma once

#include <QImage>
#include <QMutex>
#include <QQuickPaintedItem>
#include <QTimer>
#include <QVector>
#include <atomic>
#include <thread>

struct _rfbClient;

class VncItem : public QQuickPaintedItem {
    Q_OBJECT
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)

public:
    explicit VncItem(QQuickItem *parent = nullptr);
    ~VncItem() override;

    Q_INVOKABLE void start(const QString &host, int port, const QString &password);
    Q_INVOKABLE void stop();

    QString status() const { return m_status; }
    void paint(QPainter *painter) override;

    // Called from the VNC thread.
    bool resizeFromVnc(_rfbClient *client);
    void frameFromVnc(_rfbClient *client);
    void setStatusFromVnc(const QString &text);
    QByteArray password() const { return m_password; }

signals:
    void statusChanged();

protected:
    void keyPressEvent(QKeyEvent *e) override;
    void keyReleaseEvent(QKeyEvent *e) override;
    void mousePressEvent(QMouseEvent *e) override;
    void mouseReleaseEvent(QMouseEvent *e) override;
    void mouseMoveEvent(QMouseEvent *e) override;
    void hoverMoveEvent(QHoverEvent *e) override;
    void wheelEvent(QWheelEvent *e) override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;

private:
    // Input waits here and is sent from the VNC thread, which owns the socket.
    struct Input { bool key; quint32 keysym; bool down; int x, y, buttons; };

    void run(QString host, int port);
    QRectF targetRect() const;
    bool toRemote(QPointF p, int &x, int &y) const;
    void queue(const Input &in);
    void sendKey(QKeyEvent *e, bool down);
    void sendPointer(QPointF p, int buttons);
    int buttonMask(Qt::MouseButtons b) const;
    void askForSize();

    std::thread m_thread;
    std::atomic<bool> m_running{false};
    QByteArray m_password;
    QMutex m_frameLock;
    QImage m_frame;
    QMutex m_inputLock;
    QVector<Input> m_input;
    // "Follow the window": the remote desktop is asked for the item's size
    // (in real pixels) a moment after the item stops changing size.
    QTimer m_resizeTimer;
    std::atomic<bool> m_resizeWanted{false};
    std::atomic<int> m_wantW{0}, m_wantH{0};
    QString m_status = QStringLiteral("Not connected");
};
