#include "rdpitem.h"

#include <QKeyEvent>
#include <QMetaObject>
#include <QPainter>
#include <QQuickWindow>

#include <freerdp/client.h>
#include <freerdp/client/cmdline.h>
#include <freerdp/freerdp.h>
#include <freerdp/gdi/gdi.h>
#include <freerdp/input.h>
#include <winpr/input.h>
#include <winpr/synch.h>

namespace {

struct HkContext {
    rdpClientContext common;
    RdpItem *item;
};

RdpItem *itemOf(rdpContext *context) { return reinterpret_cast<HkContext *>(context)->item; }

BOOL endPaint(rdpContext *context)
{
    rdpGdi *gdi = context->gdi;
    if (gdi && gdi->primary_buffer)
        itemOf(context)->frameFromRdp(gdi->primary_buffer, int(gdi->width), int(gdi->height),
                                      int(gdi->stride));
    return TRUE;
}

BOOL desktopResize(rdpContext *context)
{
    rdpSettings *s = context->settings;
    return gdi_resize(context->gdi, freerdp_settings_get_uint32(s, FreeRDP_DesktopWidth),
                      freerdp_settings_get_uint32(s, FreeRDP_DesktopHeight));
}

BOOL preConnect(freerdp *instance)
{
    rdpContext *context = instance->context;
    rdpSettings *s = context->settings;
    freerdp_settings_set_uint32(s, FreeRDP_OsMajorType, OSMAJORTYPE_UNIX);
    freerdp_settings_set_uint32(s, FreeRDP_OsMinorType, OSMINORTYPE_NATIVE_WAYLAND);
    PubSub_SubscribeChannelConnected(context->pubSub, freerdp_client_OnChannelConnectedEventHandler);
    PubSub_SubscribeChannelDisconnected(context->pubSub,
                                        freerdp_client_OnChannelDisconnectedEventHandler);
    return TRUE;
}

BOOL postConnect(freerdp *instance)
{
    if (!gdi_init(instance, PIXEL_FORMAT_BGRX32))
        return FALSE;
    rdpUpdate *update = instance->context->update;
    update->EndPaint = endPaint;
    update->DesktopResize = desktopResize;
    return TRUE;
}

void postDisconnect(freerdp *instance) { gdi_free(instance); }

// Credentials are set before connecting; if the server asks again, give up.
BOOL authenticateEx(freerdp *, char **, char **, char **, rdp_auth_reason) { return FALSE; }

// A server not yet in FreeRDP's known-hosts store: accept for this session only (spike).
DWORD verifyCertificateEx(freerdp *instance, const char *host, UINT16 port, const char *,
                          const char *, const char *, const char *fingerprint, DWORD)
{
    itemOf(instance->context)
        ->setStatusFromRdp(QStringLiteral("New certificate for %1:%2 accepted for this session (%3)")
                               .arg(QString::fromUtf8(host)).arg(port)
                               .arg(QString::fromUtf8(fingerprint)));
    return 2;
}

// A known server whose certificate changed: refuse.
DWORD verifyChangedCertificateEx(freerdp *instance, const char *host, UINT16, const char *,
                                 const char *, const char *, const char *, const char *,
                                 const char *, const char *, DWORD)
{
    itemOf(instance->context)
        ->setStatusFromRdp(QStringLiteral("Certificate for %1 CHANGED - refused")
                               .arg(QString::fromUtf8(host)));
    return 0;
}

BOOL clientNew(freerdp *instance, rdpContext *)
{
    instance->PreConnect = preConnect;
    instance->PostConnect = postConnect;
    instance->PostDisconnect = postDisconnect;
    instance->AuthenticateEx = authenticateEx;
    instance->VerifyCertificateEx = verifyCertificateEx;
    instance->VerifyChangedCertificateEx = verifyChangedCertificateEx;
    instance->LoadChannels = freerdp_client_load_channels;
    return TRUE;
}

} // namespace

RdpItem::RdpItem(QQuickItem *parent) : QQuickPaintedItem(parent)
{
    setAcceptedMouseButtons(Qt::AllButtons);
    setAcceptHoverEvents(true);
    setFlag(ItemIsFocusScope, false);
    setActiveFocusOnTab(true);
}

RdpItem::~RdpItem() { stop(); }

void RdpItem::start(const QString &host, int port, const QString &user, const QString &password)
{
    if (m_context)
        return;
    RDP_CLIENT_ENTRY_POINTS ep{};
    ep.Size = sizeof(ep);
    ep.Version = RDP_CLIENT_INTERFACE_VERSION;
    ep.ContextSize = sizeof(HkContext);
    ep.ClientNew = clientNew;
    m_context = freerdp_client_context_new(&ep);
    if (!m_context) {
        setStatusFromRdp(QStringLiteral("Could not create the FreeRDP context"));
        return;
    }
    reinterpret_cast<HkContext *>(m_context)->item = this;

    rdpSettings *s = m_context->settings;
    freerdp_settings_set_string(s, FreeRDP_ServerHostname, host.toUtf8().constData());
    freerdp_settings_set_uint32(s, FreeRDP_ServerPort, UINT32(port));
    freerdp_settings_set_string(s, FreeRDP_Username, user.toUtf8().constData());
    freerdp_settings_set_string(s, FreeRDP_Password, password.toUtf8().constData());
    // Follow the item's size, in device pixels.
    const qreal dpr = window() ? window()->devicePixelRatio() : 1.0;
    freerdp_settings_set_uint32(s, FreeRDP_DesktopWidth, UINT32(width() * dpr) & ~1u);
    freerdp_settings_set_uint32(s, FreeRDP_DesktopHeight, UINT32(height() * dpr));
    freerdp_settings_set_uint32(s, FreeRDP_ColorDepth, 32);
    freerdp_settings_set_bool(s, FreeRDP_SoftwareGdi, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_SupportGraphicsPipeline, TRUE);
    // VAAPI H.264 decode fails on some machines; stay with the non-AVC codecs.
    freerdp_settings_set_bool(s, FreeRDP_GfxH264, FALSE);
    freerdp_settings_set_bool(s, FreeRDP_GfxAVC444, FALSE);
    freerdp_settings_set_bool(s, FreeRDP_GfxAVC444v2, FALSE);

    setStatusFromRdp(QStringLiteral("Connecting to %1").arg(host));
    m_thread = std::thread([this] { run(); });
}

void RdpItem::run()
{
    freerdp *instance = m_context->instance;
    if (!freerdp_connect(instance)) {
        const UINT32 err = freerdp_get_last_error(m_context);
        setStatusFromRdp(QStringLiteral("Connection failed: %1")
                             .arg(QString::fromUtf8(freerdp_get_last_error_name(err))));
        return;
    }
    m_connected = true;
    setStatusFromRdp(QStringLiteral("Connected"));
    while (!freerdp_shall_disconnect_context(m_context)) {
        HANDLE handles[MAXIMUM_WAIT_OBJECTS] = {};
        const DWORD n = freerdp_get_event_handles(m_context, handles, ARRAYSIZE(handles));
        if (n == 0)
            break;
        if (WaitForMultipleObjects(n, handles, FALSE, 100) == WAIT_FAILED)
            break;
        if (!freerdp_check_event_handles(m_context))
            break;
    }
    m_connected = false;
    const UINT32 err = freerdp_get_last_error(m_context);
    freerdp_disconnect(instance);
    setStatusFromRdp(err ? QStringLiteral("Disconnected: %1")
                               .arg(QString::fromUtf8(freerdp_get_last_error_name(err)))
                         : QStringLiteral("Disconnected"));
}

void RdpItem::stop()
{
    if (!m_context)
        return;
    freerdp_abort_connect_context(m_context);
    if (m_thread.joinable())
        m_thread.join();
    freerdp_client_context_free(m_context);
    m_context = nullptr;
}

void RdpItem::frameFromRdp(const uchar *data, int width, int height, int stride)
{
    {
        QMutexLocker lock(&m_frameLock);
        // BGRX in memory is QImage::Format_RGB32 on little-endian machines.
        m_frame = QImage(data, width, height, stride, QImage::Format_RGB32).copy();
    }
    QMetaObject::invokeMethod(this, [this] { update(); }, Qt::QueuedConnection);
}

void RdpItem::setStatusFromRdp(const QString &text)
{
    QMetaObject::invokeMethod(
        this,
        [this, text] {
            m_status = text;
            emit statusChanged();
        },
        Qt::QueuedConnection);
}

QRectF RdpItem::targetRect() const
{
    if (m_frame.isNull())
        return {};
    QSizeF size = QSizeF(m_frame.size()).scaled(boundingRect().size(), Qt::KeepAspectRatio);
    return QRectF(QPointF((width() - size.width()) / 2, (height() - size.height()) / 2), size);
}

void RdpItem::paint(QPainter *painter)
{
    QMutexLocker lock(&m_frameLock);
    if (m_frame.isNull())
        return;
    painter->setRenderHint(QPainter::SmoothPixmapTransform);
    painter->drawImage(targetRect(), m_frame);
}

bool RdpItem::toRemote(QPointF p, int &x, int &y) const
{
    QMutexLocker lock(const_cast<QMutex *>(&m_frameLock));
    const QRectF r = targetRect();
    if (r.isEmpty())
        return false;
    x = qBound(0, int((p.x() - r.x()) * m_frame.width() / r.width()), m_frame.width() - 1);
    y = qBound(0, int((p.y() - r.y()) * m_frame.height() / r.height()), m_frame.height() - 1);
    return true;
}

void RdpItem::sendMouse(quint16 flags, QPointF p)
{
    int x, y;
    if (!m_connected || !toRemote(p, x, y))
        return;
    freerdp_client_send_button_event(reinterpret_cast<rdpClientContext *>(m_context), FALSE,
                                     flags, x, y);
}

static quint16 buttonFlag(Qt::MouseButton b)
{
    switch (b) {
    case Qt::LeftButton: return PTR_FLAGS_BUTTON1;
    case Qt::RightButton: return PTR_FLAGS_BUTTON2;
    case Qt::MiddleButton: return PTR_FLAGS_BUTTON3;
    default: return 0;
    }
}

void RdpItem::mousePressEvent(QMouseEvent *e)
{
    forceActiveFocus();
    if (quint16 f = buttonFlag(e->button()))
        sendMouse(f | PTR_FLAGS_DOWN, e->position());
    e->accept();
}

void RdpItem::mouseReleaseEvent(QMouseEvent *e)
{
    if (quint16 f = buttonFlag(e->button()))
        sendMouse(f, e->position());
    e->accept();
}

void RdpItem::mouseMoveEvent(QMouseEvent *e) { sendMouse(PTR_FLAGS_MOVE, e->position()); }
void RdpItem::hoverMoveEvent(QHoverEvent *e) { sendMouse(PTR_FLAGS_MOVE, e->position()); }

void RdpItem::wheelEvent(QWheelEvent *e)
{
    if (!m_connected)
        return;
    const int dy = e->angleDelta().y();
    if (dy == 0)
        return;
    quint16 flags = PTR_FLAGS_WHEEL;
    const int step = qMin(qAbs(dy), 0xFF);
    if (dy < 0)
        flags |= PTR_FLAGS_WHEEL_NEGATIVE | ((0x100 - step) & 0xFF);
    else
        flags |= step;
    freerdp_client_send_wheel_event(reinterpret_cast<rdpClientContext *>(m_context), flags);
    e->accept();
}

void RdpItem::sendKey(QKeyEvent *e, bool down)
{
    if (!m_connected)
        return;
    // Qt on Wayland gives the XKB keycode as the native scan code.
    const DWORD vk = GetVirtualKeyCodeFromKeycode(e->nativeScanCode(), WINPR_KEYCODE_TYPE_XKB);
    const DWORD sc = GetVirtualScanCodeFromVirtualKeyCode(vk, WINPR_KBD_TYPE_IBM_ENHANCED);
    if (sc == RDP_SCANCODE_UNKNOWN)
        return;
    freerdp_input_send_keyboard_event_ex(m_context->input, down, e->isAutoRepeat() && down, sc);
    e->accept();
}

void RdpItem::keyPressEvent(QKeyEvent *e) { sendKey(e, true); }
void RdpItem::keyReleaseEvent(QKeyEvent *e) { sendKey(e, false); }
