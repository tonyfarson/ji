#include "vncitem.h"

#include <QHoverEvent>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QPainter>
#include <QQuickWindow>
#include <QWheelEvent>
#include <cstdlib>
#include <cstring>
#include <rfb/rfbclient.h>

namespace {
int s_tag; // key for rfbClientSetClientData

VncItem *itemOf(rfbClient *client)
{
    return static_cast<VncItem *>(rfbClientGetClientData(client, &s_tag));
}

char *passwordCb(rfbClient *client)
{
    return strdup(itemOf(client)->password().constData()); // libvncclient frees it
}

rfbBool mallocFrameBufferCb(rfbClient *client)
{
    return itemOf(client)->resizeFromVnc(client) ? TRUE : FALSE;
}

void finishedUpdateCb(rfbClient *client)
{
    itemOf(client)->frameFromVnc(client);
}
} // namespace

VncItem::VncItem(QQuickItem *parent) : QQuickPaintedItem(parent)
{
    setAcceptedMouseButtons(Qt::AllButtons);
    setAcceptHoverEvents(true);
    setFlag(ItemAcceptsInputMethod, false);
    m_resizeTimer.setSingleShot(true);
    m_resizeTimer.setInterval(300);
    connect(&m_resizeTimer, &QTimer::timeout, this, &VncItem::askForSize);
}

void VncItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickPaintedItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size()) m_resizeTimer.start();
}

void VncItem::askForSize()
{
    const qreal dpr = window() ? window()->devicePixelRatio() : 1.0;
    m_wantW = qBound(200, int(width() * dpr), 8192);
    m_wantH = qBound(200, int(height() * dpr), 8192);
    m_resizeWanted = true;
}

VncItem::~VncItem() { stop(); }

void VncItem::start(const QString &host, int port, const QString &password)
{
    stop();
    m_password = password.toUtf8();
    m_running = true;
    setStatusFromVnc(QStringLiteral("Connecting to %1:%2").arg(host).arg(port));
    m_thread = std::thread([this, host, port] { run(host, port); });
}

void VncItem::stop()
{
    m_running = false;
    if (m_thread.joinable()) m_thread.join();
}

void VncItem::run(QString host, int port)
{
    rfbClient *client = rfbGetClient(8, 3, 4);
    rfbClientSetClientData(client, &s_tag, this);
    client->serverHost = strdup(host.toUtf8().constData());
    client->serverPort = port;
    client->GetPassword = passwordCb;
    client->MallocFrameBuffer = mallocFrameBufferCb;
    client->FinishedFrameBufferUpdate = finishedUpdateCb;
    client->canHandleNewFBSize = TRUE;
    // 0x00RRGGBB per pixel, the layout of QImage::Format_RGB32.
    client->format.redShift = 16;
    client->format.greenShift = 8;
    client->format.blueShift = 0;
    // Debug: VNCVIEW_ENCODINGS="zrle raw" picks the encodings to offer.
    static QByteArray encodings = qgetenv("VNCVIEW_ENCODINGS");
    if (!encodings.isEmpty()) client->appData.encodingsString = encodings.constData();

    int argc = 1;
    char name[] = "vncview";
    char *argv[] = {name, nullptr};
    if (!rfbInitClient(client, &argc, argv)) { // frees the client itself on failure
        setStatusFromVnc(QStringLiteral("Could not connect (wrong password, or no server?)"));
        m_running = false;
        return;
    }
    setStatusFromVnc(QStringLiteral("Connected: %1 (%2 x %3)")
                         .arg(QString::fromUtf8(client->desktopName ? client->desktopName : ""))
                         .arg(client->width).arg(client->height));
    QMetaObject::invokeMethod(this, [this] { askForSize(); }, Qt::QueuedConnection);

    while (m_running) {
        const int n = WaitForMessage(client, 20000); // 20 ms
        if (n < 0 || (n > 0 && !HandleRFBServerMessage(client))) {
            setStatusFromVnc(QStringLiteral("Disconnected"));
            break;
        }
        // The server only takes a new size once it has said it can
        // (its ExtendedDesktopSize reply fills client->screen).
        if (m_resizeWanted && client->screen.width) {
            m_resizeWanted = false;
            if (m_wantW != client->width || m_wantH != client->height)
                SendExtDesktopSize(client, uint16_t(m_wantW), uint16_t(m_wantH));
        }
        QVector<Input> pending;
        {
            QMutexLocker lock(&m_inputLock);
            pending.swap(m_input);
        }
        for (const Input &in : pending) {
            if (in.key) SendKeyEvent(client, in.keysym, in.down ? TRUE : FALSE);
            else SendPointerEvent(client, in.x, in.y, in.buttons);
        }
    }
    free(client->frameBuffer); // rfbClientCleanup leaves it alone
    client->frameBuffer = nullptr;
    rfbClientCleanup(client);
    m_running = false;
}

bool VncItem::resizeFromVnc(rfbClient *client)
{
    qInfo("vnc frame %d x %d", client->width, client->height);
    free(client->frameBuffer);
    const size_t bytes = size_t(client->width) * client->height * 4;
    client->frameBuffer = static_cast<uint8_t *>(calloc(1, bytes));
    return client->frameBuffer != nullptr;
}

void VncItem::frameFromVnc(rfbClient *client)
{
    const QImage view(client->frameBuffer, client->width, client->height,
                      client->width * 4, QImage::Format_RGB32);
    {
        QMutexLocker lock(&m_frameLock);
        m_frame = view.copy();
        // VNC leaves the spare byte at 0, but Format_RGB32 needs 0xff there,
        // or the scene graph treats those pixels as see-through.
        auto *px = reinterpret_cast<quint32 *>(m_frame.bits());
        for (qsizetype i = 0, n = m_frame.sizeInBytes() / 4; i < n; ++i) px[i] |= 0xff000000u;
    }
    // Debug: VNCVIEW_DUMP=/path.png saves the latest frame, after every update (slow; debug only).
    static const QString dump = qEnvironmentVariable("VNCVIEW_DUMP");
    if (!dump.isEmpty()) {
        QMutexLocker lock(&m_frameLock);
        m_frame.save(dump);
    }
    QMetaObject::invokeMethod(this, [this] { update(); }, Qt::QueuedConnection);
}

void VncItem::setStatusFromVnc(const QString &text)
{
    QMetaObject::invokeMethod(this, [this, text] {
        m_status = text;
        emit statusChanged();
    }, Qt::QueuedConnection);
}

QRectF VncItem::targetRect() const
{
    QSizeF s = m_frame.size();
    if (s.isEmpty()) return {};
    s.scale(size(), Qt::KeepAspectRatio);
    return QRectF(QPointF((width() - s.width()) / 2, (height() - s.height()) / 2), s);
}

void VncItem::paint(QPainter *painter)
{
    QMutexLocker lock(&m_frameLock);
    if (m_frame.isNull()) return;
    painter->setRenderHint(QPainter::SmoothPixmapTransform);
    painter->drawImage(targetRect(), m_frame);
}

bool VncItem::toRemote(QPointF p, int &x, int &y) const
{
    const QRectF r = targetRect();
    if (r.isEmpty() || !r.contains(p)) return false;
    x = int((p.x() - r.x()) * m_frame.width() / r.width());
    y = int((p.y() - r.y()) * m_frame.height() / r.height());
    return true;
}

void VncItem::queue(const Input &in)
{
    if (!m_running) return;
    QMutexLocker lock(&m_inputLock);
    m_input.append(in);
}

int VncItem::buttonMask(Qt::MouseButtons b) const
{
    return (b & Qt::LeftButton ? 1 : 0) | (b & Qt::MiddleButton ? 2 : 0)
         | (b & Qt::RightButton ? 4 : 0);
}

void VncItem::sendPointer(QPointF p, int buttons)
{
    int x, y;
    if (toRemote(p, x, y)) queue({false, 0, false, x, y, buttons});
}

void VncItem::sendKey(QKeyEvent *e, bool down)
{
    // Qt gives the X keysym on both X11 and Wayland; fall back to the text.
    quint32 keysym = e->nativeVirtualKey();
    if (!keysym && !e->text().isEmpty()) {
        const uint ucs = e->text().toUcs4().value(0);
        keysym = ucs < 0x100 ? ucs : 0x1000000 | ucs;
    }
    if (keysym) queue({true, keysym, down, 0, 0, 0});
    e->accept();
}

void VncItem::keyPressEvent(QKeyEvent *e) { sendKey(e, true); }
void VncItem::keyReleaseEvent(QKeyEvent *e)
{
    if (!e->isAutoRepeat()) sendKey(e, false);
}

void VncItem::mousePressEvent(QMouseEvent *e)
{
    forceActiveFocus();
    sendPointer(e->position(), buttonMask(e->buttons()));
}
void VncItem::mouseReleaseEvent(QMouseEvent *e) { sendPointer(e->position(), buttonMask(e->buttons())); }
void VncItem::mouseMoveEvent(QMouseEvent *e) { sendPointer(e->position(), buttonMask(e->buttons())); }
void VncItem::hoverMoveEvent(QHoverEvent *e) { sendPointer(e->position(), 0); }

void VncItem::wheelEvent(QWheelEvent *e)
{
    // Wheel up is button 4, down is button 5: a press and a release each.
    const int dy = e->angleDelta().y();
    if (!dy) return;
    const int wheel = dy > 0 ? 8 : 16;
    const int held = buttonMask(e->buttons());
    for (int i = 0; i < qMax(1, qAbs(dy) / 120); ++i) {
        sendPointer(e->position(), held | wheel);
        sendPointer(e->position(), held);
    }
}
