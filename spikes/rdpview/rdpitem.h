// RdpItem: a Qt Quick item that runs one FreeRDP client and paints its screen.
#pragma once

#include <QImage>
#include <QMutex>
#include <QQuickPaintedItem>
#include <atomic>
#include <thread>

struct rdp_context;
struct rdp_freerdp;

class RdpItem : public QQuickPaintedItem {
    Q_OBJECT
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)

public:
    explicit RdpItem(QQuickItem *parent = nullptr);
    ~RdpItem() override;

    Q_INVOKABLE void start(const QString &host, int port, const QString &user,
                           const QString &password);
    Q_INVOKABLE void stop();

    QString status() const { return m_status; }
    void paint(QPainter *painter) override;

    // Called from the FreeRDP thread.
    void frameFromRdp(const uchar *data, int width, int height, int stride);
    void setStatusFromRdp(const QString &text);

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

private:
    void run();
    QRectF targetRect() const;
    bool toRemote(QPointF p, int &x, int &y) const;
    void sendKey(QKeyEvent *e, bool down);
    void sendMouse(quint16 flags, QPointF p);

    rdp_context *m_context = nullptr;
    std::thread m_thread;
    std::atomic<bool> m_connected{false};
    QMutex m_frameLock;
    QImage m_frame;
    QString m_status = QStringLiteral("Not connected");
};
