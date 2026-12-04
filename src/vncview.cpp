#include "vncview.h"

#include <QKeyEvent>
#include <QKeySequence>
#include "connector.h"

#include <QHoverEvent>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QPainter>
#include <QProcess>
#include <QQuickWindow>
#include <QWheelEvent>
#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <rfb/rfbclient.h>

namespace {
int s_tag; // key for rfbClientSetClientData

// X keysyms (XK_*) come from rfb/keysym.h, through rfbclient.h.

VncView *viewOf(rfbClient *client)
{
    return static_cast<VncView *>(rfbClientGetClientData(client, &s_tag));
}
char *passwordCb(rfbClient *client) { return viewOf(client)->passwordForVnc(); }
rfbBool mallocFrameBufferCb(rfbClient *client) { return viewOf(client)->resizeFromVnc(client) ? TRUE : FALSE; }
void finishedUpdateCb(rfbClient *client) { viewOf(client)->frameFromVnc(client); }
// libvncclient's chatter goes to stderr by default; only errors are kept.
void quietLog(const char *, ...) {}
} // namespace

VncView::VncView(QQuickItem *parent) : QQuickPaintedItem(parent)
{
    setAcceptedMouseButtons(Qt::AllButtons);
    setAcceptHoverEvents(true);
    rfbClientLog = quietLog;
}

VncView::~VncView() { stop(); }

void VncView::start(const QString &address, int port, const QString &user, const QString &options)
{
    stop();
    m_stopping = false;
    bool viewOnly = false;
    const QStringList extra = Connector::vncOptions(options, &viewOnly);
    m_viewOnly = viewOnly;
    m_thread = std::thread([this, address, port, user, extra] { run(address, port, user, extra); });
}

void VncView::run(QString address, int port, QString user, QStringList extra)
{
    // Look the password up here, off the interface thread. A missing one is
    // fine: many VNC servers ask for none.
    if (!m_oncePassword.isEmpty()) {
        m_password = m_oncePassword;
    } else {
        QProcess lookup;
        lookup.start("secret-tool", {"lookup", "service", "ji", "protocol", "vnc", "host",
                                     address, "user", user});
        lookup.waitForFinished(10000);
        m_password = lookup.readAllStandardOutput();
        if (m_password.endsWith('\n'))
            m_password.chop(1);
    }
    m_passwordAsked = false;

    rfbClient *client = rfbGetClient(8, 3, 4);
    rfbClientSetClientData(client, &s_tag, this);
    client->serverHost = strdup(address.toUtf8().constData());
    client->serverPort = port;
    client->connectTimeout = 15;
    client->GetPassword = passwordCb;
    client->MallocFrameBuffer = mallocFrameBufferCb;
    client->FinishedFrameBufferUpdate = finishedUpdateCb;
    client->canHandleNewFBSize = TRUE;
    // 0x00RRGGBB per pixel, the layout of QImage::Format_RGB32.
    client->format.redShift = 16;
    client->format.greenShift = 8;
    client->format.blueShift = 0;

    // The host's options go in as libvncclient's own command-line words.
    QList<QByteArray> words{"ji"};
    for (const QString &w : extra)
        words << w.toUtf8();
    QList<char *> argvList;
    for (QByteArray &w : words)
        argvList << w.data();
    argvList << nullptr;
    int argc = int(words.size());
    const bool ok = rfbInitClient(client, &argc, argvList.data()); // frees the client itself on failure
    const bool hadPassword = !m_password.isEmpty();
    m_password.fill('\0');
    m_password.clear();
    if (!ok) {
        if (m_stopping)
            return;
        if (m_passwordAsked && !hadPassword)
            finishFromVnc(255, tr("The VNC server wants a password. Save one for this host, then reconnect."));
        else if (m_passwordAsked)
            finishFromVnc(255, tr("The VNC server refused the password."));
        else
            finishFromVnc(255, tr("No VNC server answered at %1, port %2.").arg(address).arg(port));
        return;
    }

    m_live = true;
    // libvncclient keeps a TLS session only when the link is encrypted.
    const bool encrypted = client->tlsSession != nullptr;
    QMetaObject::invokeMethod(this, [this, encrypted] {
        m_encrypted = encrypted;
        m_connected = true;
        emit connectedChanged();
    }, Qt::QueuedConnection);

    bool dropped = false;
    while (!m_stopping) {
        const int n = WaitForMessage(client, 20000); // 20 ms
        if (n < 0 || (n > 0 && !HandleRFBServerMessage(client))) {
            dropped = true;
            break;
        }
        QVector<Input> pending;
        {
            QMutexLocker lock(&m_inputLock);
            pending.swap(m_input);
        }
        for (const Input &in : std::as_const(pending)) {
            if (in.key)
                SendKeyEvent(client, in.keysym, in.down ? TRUE : FALSE);
            else
                SendPointerEvent(client, in.x, in.y, in.buttons);
        }
    }
    m_live = false;
    free(client->frameBuffer); // rfbClientCleanup leaves it alone
    client->frameBuffer = nullptr;
    rfbClientCleanup(client);
    if (dropped && !m_stopping)
        finishFromVnc(255, tr("The VNC server closed the connection."));
}

char *VncView::passwordForVnc()
{
    m_passwordAsked = true;
    return strdup(m_password.constData()); // libvncclient frees it
}

void VncView::finishFromVnc(int code, const QString &reason)
{
    QMetaObject::invokeMethod(this, [this, code, reason] {
        if (m_connected) {
            m_connected = false;
            emit connectedChanged();
        }
        emit finished(code, reason);
    }, Qt::QueuedConnection);
}

void VncView::stop()
{
    m_stopping = true;
    if (m_thread.joinable())
        m_thread.join();
    m_live = false;
}

// ---- Picture ----

bool VncView::resizeFromVnc(rfbClient *client)
{
    free(client->frameBuffer);
    client->frameBuffer = static_cast<uint8_t *>(calloc(1, size_t(client->width) * client->height * 4));
    return client->frameBuffer != nullptr;
}

void VncView::frameFromVnc(rfbClient *client)
{
    const int w = client->width, h = client->height;
    bool resized;
    {
        QMutexLocker lock(&m_frameLock);
        resized = m_frame.width() != w || m_frame.height() != h;
        m_frame = QImage(client->frameBuffer, w, h, w * 4, QImage::Format_RGB32).copy();
        // VNC leaves the spare byte at 0, but Format_RGB32 needs 0xff there,
        // or the scene graph treats those pixels as see-through.
        auto *px = reinterpret_cast<quint32 *>(m_frame.bits());
        for (qsizetype i = 0, n = m_frame.sizeInBytes() / 4; i < n; ++i)
            px[i] |= 0xff000000u;
    }
    QMetaObject::invokeMethod(this, [this, resized, w, h] {
        if (resized) {
            m_frameSize = QSize(w, h);
            emit frameSizeChanged();
        }
        update();
    }, Qt::QueuedConnection);
}

QSizeF VncView::frameSizeInItem() const
{
    const qreal dpr = window() ? window()->devicePixelRatio() : 1.0;
    return QSizeF(m_frameSize) / dpr;
}

QRectF VncView::targetRect() const
{
    if (m_frame.isNull())
        return {};
    if (m_scaling == "stretch")
        return boundingRect();
    if (m_scaling == "actual") {
        const QSizeF size = frameSizeInItem();
        return QRectF(QPointF(qMax(0.0, (width() - size.width()) / 2), qMax(0.0, (height() - size.height()) / 2)), size);
    }
    const QSizeF size = QSizeF(m_frame.size()).scaled(boundingRect().size(), Qt::KeepAspectRatio);
    return QRectF(QPointF((width() - size.width()) / 2, (height() - size.height()) / 2), size);
}

void VncView::paint(QPainter *painter)
{
    QMutexLocker lock(&m_frameLock);
    if (m_frame.isNull())
        return;
    painter->setRenderHint(QPainter::SmoothPixmapTransform, m_scaling != "actual");
    painter->drawImage(targetRect(), m_frame);
}

void VncView::setScaling(const QString &s)
{
    const QString v = (s == "stretch" || s == "actual") ? s : QStringLiteral("fit");
    if (v == m_scaling)
        return;
    m_scaling = v;
    emit scalingChanged();
    update();
}

void VncView::cycleScaling()
{
    setScaling(m_scaling == "fit" ? "actual" : m_scaling == "actual" ? "stretch" : "fit");
    forceActiveFocus();
}

// ---- Input ----

bool VncView::event(QEvent *e)
{
    // With "keys to the remote" on, Ji's own shortcuts step aside, all but
    // the pass keys (Super+B), so the keyboard can always get back to Ji.
    if (e->type() == QEvent::ShortcutOverride && m_grabKeys && m_live && !passes(e)) {
        e->accept();
        return true;
    }
    // Another key while Super is held back: if a Ji shortcut takes it,
    // the remote must never see the Super press.
    if (e->type() == QEvent::ShortcutOverride && m_heldSuper) {
        const int k = static_cast<QKeyEvent *>(e)->key();
        if (k != Qt::Key_Super_L && k != Qt::Key_Super_R && k != Qt::Key_Meta)
            m_superUsed = true;
    }
    return QQuickPaintedItem::event(e);
}

bool VncView::passes(QEvent *e) const
{
    const auto *k = static_cast<QKeyEvent *>(e);
    const QKeySequence pressed(QKeyCombination(k->modifiers() & ~Qt::KeypadModifier, Qt::Key(k->key())));
    for (const QString &s : m_passKeys)
        if (QKeySequence::fromString(s, QKeySequence::PortableText).matches(pressed) == QKeySequence::ExactMatch)
            return true;
    return false;
}

void VncView::setGrabKeys(bool on)
{
    if (on == m_grabKeys)
        return;
    m_grabKeys = on;
    emit grabKeysChanged();
}

void VncView::queue(const Input &in)
{
    if (!m_live || m_viewOnly)
        return;
    QMutexLocker lock(&m_inputLock);
    m_input.append(in);
}

bool VncView::toRemote(QPointF p, int &x, int &y)
{
    QMutexLocker lock(&m_frameLock);
    const QRectF r = targetRect();
    if (r.isEmpty())
        return false;
    x = qBound(0, int((p.x() - r.x()) * m_frame.width() / r.width()), m_frame.width() - 1);
    y = qBound(0, int((p.y() - r.y()) * m_frame.height() / r.height()), m_frame.height() - 1);
    return true;
}

void VncView::sendPointer(QPointF p)
{
    int x, y;
    if (toRemote(p, x, y))
        queue({false, 0, false, x, y, m_buttons});
}

static int buttonBit(Qt::MouseButton b)
{
    switch (b) {
    case Qt::LeftButton: return 1;
    case Qt::MiddleButton: return 2;
    case Qt::RightButton: return 4;
    default: return 0;
    }
}

void VncView::mousePressEvent(QMouseEvent *e)
{
    forceActiveFocus();
    m_buttons |= buttonBit(e->button());
    sendPointer(e->position());
}
void VncView::mouseReleaseEvent(QMouseEvent *e)
{
    m_buttons &= ~buttonBit(e->button());
    sendPointer(e->position());
}
void VncView::mouseMoveEvent(QMouseEvent *e) { sendPointer(e->position()); }
void VncView::hoverMoveEvent(QHoverEvent *e) { sendPointer(e->position()); }

void VncView::wheelEvent(QWheelEvent *e)
{
    // Wheel up is button 4, down button 5: a press and a release for each notch.
    const int dy = e->angleDelta().y();
    int x, y;
    if (!dy || !toRemote(e->position(), x, y))
        return;
    const int wheel = dy > 0 ? 8 : 16;
    for (int i = 0; i < qMax(1, qAbs(dy) / 120); ++i) {
        queue({false, 0, false, x, y, m_buttons | wheel});
        queue({false, 0, false, x, y, m_buttons});
    }
}

void VncView::sendKeysym(quint32 keysym, bool down) { queue({true, keysym, down, 0, 0, 0}); }

void VncView::sendCtrlAltDel()
{
    sendKeysym(XK_Control_L, true);
    sendKeysym(XK_Alt_L, true);
    sendKeysym(XK_Delete, true);
    sendKeysym(XK_Delete, false);
    sendKeysym(XK_Alt_L, false);
    sendKeysym(XK_Control_L, false);
    forceActiveFocus();
}

void VncView::sendKey(QKeyEvent *e, bool down)
{
    e->accept();
    if (!m_live)
        return;
    // Qt gives the X keysym as the native virtual key, on Wayland and X11.
    quint32 ks = e->nativeVirtualKey();
    if (!ks && !e->text().isEmpty()) {
        const uint ucs = e->text().toUcs4().value(0);
        ks = ucs < 0x100 ? ucs : 0x1000000 | ucs;
    }
    if (!ks)
        return;
    static const QList<quint32> ctrl{XK_Control_L, XK_Control_R};
    static const QList<quint32> shift{XK_Shift_L, XK_Shift_R};
    static const QList<quint32> alt{XK_Alt_L, XK_Alt_R};
    if (ks == XK_Super_L || ks == XK_Super_R) {
        if (down) {
            if (!m_heldSuper && !m_downKeys.contains(ks)) { m_heldSuper = ks; m_superUsed = false; }
            if (m_heldSuper == ks)
                return;
        } else if (m_heldSuper == ks) {
            // Released while still held back: alone it is a tap for the
            // remote; after a key a Ji shortcut took, nothing at all.
            const bool tap = !m_superUsed;
            m_heldSuper = 0;
            m_superUsed = false;
            if (tap) {
                sendKeysym(ks, true);
                sendKeysym(ks, false);
            }
            return;
        }
    } else if (down) {
        flushSuper();
    }
    const bool isModifier = ctrl.contains(ks) || shift.contains(ks) || alt.contains(ks);
    // A key that arrives with a modifier the remote never saw go down (Omarchy
    // turns Super+C into Ctrl+C this way) gets that modifier around it.
    QList<quint32> added;
    if (down && !isModifier) {
        auto held = [this](const QList<quint32> &keys) {
            return std::any_of(keys.begin(), keys.end(), [this](quint32 k) { return m_downKeys.contains(k); });
        };
        if ((e->modifiers() & Qt::ControlModifier) && !held(ctrl)) added << XK_Control_L;
        if ((e->modifiers() & Qt::ShiftModifier) && !held(shift)) added << XK_Shift_L;
        if ((e->modifiers() & Qt::AltModifier) && !held(alt)) added << XK_Alt_L;
    }
    for (quint32 m : std::as_const(added))
        sendKeysym(m, true);
    if (down && !m_downKeys.contains(ks))
        m_downKeys << ks;
    else if (!down)
        m_downKeys.removeAll(ks);
    sendKeysym(ks, down);
    for (auto it = added.crbegin(); it != added.crend(); ++it)
        sendKeysym(*it, false);
}

void VncView::flushSuper()
{
    if (!m_heldSuper)
        return;
    sendKeysym(m_heldSuper, true);
    m_downKeys << m_heldSuper;
    m_heldSuper = 0;
    m_superUsed = false;
}

// Keys still held when focus leaves are released on the remote, so none
// stays stuck down there.
void VncView::focusOutEvent(QFocusEvent *e)
{
    for (quint32 ks : std::as_const(m_downKeys))
        sendKeysym(ks, false);
    m_downKeys.clear();
    m_heldSuper = 0;
    m_superUsed = false;
    m_buttons = 0;
    QQuickPaintedItem::focusOutEvent(e);
}

void VncView::keyPressEvent(QKeyEvent *e) { sendKey(e, true); }
void VncView::keyReleaseEvent(QKeyEvent *e)
{
    // Auto-repeat sends press after press; the release comes once at the end.
    if (e->isAutoRepeat())
        return e->accept();
    sendKey(e, false);
}
