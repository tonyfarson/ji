#include "rdpview.h"

#include <QKeyEvent>
#include <QKeySequence>

#include "connector.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QMetaObject>
#include <QPainter>
#include <QProcess>
#include <QQuickWindow>
#include <QScreen>

#include <freerdp/channels/cliprdr.h>
#include <freerdp/channels/disp.h>
#include <freerdp/client.h>
#include <freerdp/client/cliprdr.h>
#include <freerdp/client/cmdline.h>
#include <freerdp/client/disp.h>
#include <freerdp/freerdp.h>
#include <freerdp/gdi/gdi.h>
#include <freerdp/input.h>
#include <winpr/input.h>
#include <winpr/synch.h>
#include <winpr/user.h>

namespace {

struct HkContext {
    rdpClientContext common;
    RdpView *view;
};

RdpView *viewOf(rdpContext *context) { return reinterpret_cast<HkContext *>(context)->view; }

BOOL endPaint(rdpContext *context)
{
    rdpGdi *gdi = context->gdi;
    if (gdi && gdi->primary_buffer)
        viewOf(context)->frameFromRdp(gdi->primary_buffer, int(gdi->width), int(gdi->height),
                                      int(gdi->stride));
    return TRUE;
}

BOOL desktopResize(rdpContext *context)
{
    rdpSettings *s = context->settings;
    return gdi_resize(context->gdi, freerdp_settings_get_uint32(s, FreeRDP_DesktopWidth),
                      freerdp_settings_get_uint32(s, FreeRDP_DesktopHeight));
}

// FreeRDP's own handler sets up the graphics pipeline and the like; Ji
// then takes the clipboard and display-control channels for itself.
void onChannelConnected(void *context, const ChannelConnectedEventArgs *e)
{
    freerdp_client_OnChannelConnectedEventHandler(context, e);
    viewOf(static_cast<rdpContext *>(context))->channelConnected(e->name, e->pInterface);
}

void onChannelDisconnected(void *context, const ChannelDisconnectedEventArgs *e)
{
    viewOf(static_cast<rdpContext *>(context))->channelDisconnected(e->name);
    freerdp_client_OnChannelDisconnectedEventHandler(context, e);
}

BOOL preConnect(freerdp *instance)
{
    rdpContext *context = instance->context;
    rdpSettings *s = context->settings;
    if (!freerdp_settings_set_uint32(s, FreeRDP_OsMajorType, OSMAJORTYPE_UNIX)
        || !freerdp_settings_set_uint32(s, FreeRDP_OsMinorType, OSMINORTYPE_NATIVE_WAYLAND))
        return FALSE;
    PubSub_SubscribeChannelConnected(context->pubSub, onChannelConnected);
    PubSub_SubscribeChannelDisconnected(context->pubSub, onChannelDisconnected);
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

// The password is set before connecting; if the server asks again, stop
// (FreeRDP's error then says why).
BOOL authenticateEx(freerdp *, char **, char **, char **, rdp_auth_reason) { return FALSE; }

// Not reached with /cert:tofu (the default options), which trusts a new
// server the first time. Without it, refuse a certificate nobody checked.
DWORD verifyCertificateEx(freerdp *, const char *, UINT16, const char *, const char *,
                          const char *, const char *, DWORD)
{
    return 0;
}

// A known server whose certificate changed: always refuse.
DWORD verifyChangedCertificateEx(freerdp *, const char *, UINT16, const char *, const char *,
                                 const char *, const char *, const char *, const char *,
                                 const char *, DWORD)
{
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

// ---- Clipboard channel callbacks (FreeRDP thread) ----
RdpView *clipView(CliprdrClientContext *c) { return viewOf(static_cast<rdpContext *>(c->custom)); }
UINT clipServerCapabilities(CliprdrClientContext *, const CLIPRDR_CAPABILITIES *) { return CHANNEL_RC_OK; }
UINT clipMonitorReady(CliprdrClientContext *c, const CLIPRDR_MONITOR_READY *) { return clipView(c)->clipboardMonitorReady(); }
UINT clipServerFormatList(CliprdrClientContext *c, const CLIPRDR_FORMAT_LIST *l) { return clipView(c)->clipboardServerFormatList(l); }
UINT clipServerFormatListResponse(CliprdrClientContext *, const CLIPRDR_FORMAT_LIST_RESPONSE *) { return CHANNEL_RC_OK; }
UINT clipServerDataRequest(CliprdrClientContext *c, const CLIPRDR_FORMAT_DATA_REQUEST *r) { return clipView(c)->clipboardServerDataRequest(r); }
UINT clipServerDataResponse(CliprdrClientContext *c, const CLIPRDR_FORMAT_DATA_RESPONSE *r) { return clipView(c)->clipboardServerDataResponse(r); }

// ---- Display control (FreeRDP thread) ----
UINT dispCaps(DispClientContext *d, UINT32, UINT32, UINT32)
{
    viewOf(static_cast<rdpContext *>(d->custom))->displayControlReady();
    return CHANNEL_RC_OK;
}

// FreeRDP's names for a session the remote user ended on purpose.
bool endedNormally(const QString &errorName)
{
    return errorName.isEmpty() || errorName.contains("SUCCESS")
        || errorName.contains("LOGOFF_BY_USER") || errorName.contains("DISCONNECT_BYUSER")
        || errorName.contains("DISCONNECT_BY_USER") || errorName.contains("RPC_INITIATED_LOGOFF");
}

// Plain words for FreeRDP's error name, or the name itself when Ji
// doesn't know it yet, so a failure always says what FreeRDP said.
QString reasonFor(const QString &errorName)
{
    const QString known = Connector::rdpError(errorName, 1);
    if (errorName.isEmpty() || !known.contains(QLatin1String("(exit code")))
        return known;
    return QCoreApplication::translate("Connector", "FreeRDP stopped: %1").arg(errorName);
}

// Remote text size as the two factors RDP carries: the desktop's own scale
// (100 to 500 percent) and the device scale, which can only be 100, 140 or 180.
UINT32 deviceScaleFor(int percent) { return percent >= 180 ? 180 : percent >= 140 ? 140 : 100; }

} // namespace

RdpView::RdpView(QQuickItem *parent) : QQuickPaintedItem(parent)
{
    setAcceptedMouseButtons(Qt::AllButtons);
    setAcceptHoverEvents(true);
    setActiveFocusOnTab(true);
    // Ask the remote desktop for the new size once the window stops changing.
    m_layoutTimer.setSingleShot(true);
    m_layoutTimer.setInterval(400);
    connect(&m_layoutTimer, &QTimer::timeout, this, &RdpView::sendLayout);
    connect(QGuiApplication::clipboard(), &QClipboard::dataChanged, this, &RdpView::localClipboardChanged);
    m_localText = QGuiApplication::clipboard()->text();
}

RdpView::~RdpView() { stop(); }

void RdpView::start(const QStringList &arguments, const QString &address, const QString &user,
                    const QVariantMap &display)
{
    if (m_context)
        return;
    m_resolution = display.value("resolution", "window").toString();
    m_customSize = QSize(display.value("width").toInt(), display.value("height").toInt());
    m_textScale = qBound(100, display.value("textScale", 100).toInt(), 500);

    RDP_CLIENT_ENTRY_POINTS ep{};
    ep.Size = sizeof(ep);
    ep.Version = RDP_CLIENT_INTERFACE_VERSION;
    ep.ContextSize = sizeof(HkContext);
    ep.ClientNew = clientNew;
    m_context = freerdp_client_context_new(&ep);
    if (!m_context) {
        finishFromRdp(255, tr("Could not start the RDP client."));
        return;
    }
    reinterpret_cast<HkContext *>(m_context)->view = this;

    // The same options xfreerdp3 would get, parsed by the library.
    QList<QByteArray> words{"ji"};
    for (const QString &a : arguments)
        words << a.toUtf8();
    QList<char *> argv;
    for (QByteArray &w : words)
        argv << w.data();
    rdpSettings *s = m_context->settings;
    if (freerdp_client_settings_parse_command_line(s, int(argv.size()), argv.data(), FALSE) != 0) {
        finishFromRdp(255, tr("FreeRDP did not accept this host's options. Check them in the host editor or in Settings."));
        return;
    }
    // The host's display settings. A server that keeps its own size (like
    // KDE's KRDP) ignores the size asked for and is scaled to the window instead.
    const QSize size = wantedDesktopSize();
    freerdp_settings_set_uint32(s, FreeRDP_DesktopWidth, UINT32(size.width()));
    freerdp_settings_set_uint32(s, FreeRDP_DesktopHeight, UINT32(size.height()));
    freerdp_settings_set_uint32(s, FreeRDP_DesktopScaleFactor, UINT32(m_textScale));
    freerdp_settings_set_uint32(s, FreeRDP_DeviceScaleFactor, deviceScaleFor(m_textScale));
    if (m_resolution == "window") {
        freerdp_settings_set_bool(s, FreeRDP_SupportDisplayControl, TRUE);
        freerdp_settings_set_bool(s, FreeRDP_DynamicResolutionUpdate, TRUE);
    }
    freerdp_settings_set_uint32(s, FreeRDP_ColorDepth, 32);
    freerdp_settings_set_bool(s, FreeRDP_SoftwareGdi, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_SupportGraphicsPipeline, TRUE);
    m_lastLayout = size;

    m_stopping = false;
    m_thread = std::thread([this, address, user] { run(address, user); });
}

void RdpView::run(QString address, QString user)
{
    // Look the password up here, off the interface thread; it goes straight
    // into FreeRDP's settings.
    {
        QByteArray password = m_oncePassword;
        if (password.isEmpty()) {
            QProcess lookup;
            lookup.start("secret-tool", {"lookup", "service", "ji", "protocol", "rdp", "host",
                                         address, "user", user});
            lookup.waitForFinished(10000);
            password = lookup.readAllStandardOutput();
        }
        if (password.endsWith('\n'))
            password.chop(1);
        if (!password.isEmpty())
            freerdp_settings_set_string(m_context->settings, FreeRDP_Password, password.constData());
        password.fill('\0');
    }

    freerdp *instance = m_context->instance;
    if (!freerdp_connect(instance)) {
        if (m_stopping)
            return;
        const QString name = QString::fromUtf8(freerdp_get_last_error_name(freerdp_get_last_error(m_context)));
        finishFromRdp(255, reasonFor(name));
        return;
    }
    m_live = true;
    QMetaObject::invokeMethod(this, [this] { m_connected = true; emit connectedChanged(); },
                              Qt::QueuedConnection);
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
    m_live = false;
    m_clipReady = false;
    m_dispReady = false;
    const UINT32 err = freerdp_get_last_error(m_context);
    const QString name = err ? QString::fromUtf8(freerdp_get_last_error_name(err)) : QString();
    freerdp_disconnect(instance);
    if (m_stopping)
        return;
    if (endedNormally(name))
        finishFromRdp(0, {});
    else
        finishFromRdp(255, reasonFor(name));
}

void RdpView::finishFromRdp(int code, const QString &reason)
{
    QMetaObject::invokeMethod(
        this,
        [this, code, reason] {
            if (m_connected) {
                m_connected = false;
                emit connectedChanged();
            }
            emit finished(code, reason);
        },
        Qt::QueuedConnection);
}

void RdpView::stop()
{
    if (!m_context)
        return;
    m_stopping = true;
    freerdp_abort_connect_context(m_context);
    if (m_thread.joinable())
        m_thread.join();
    m_clip = nullptr;
    m_disp = nullptr;
    freerdp_client_context_free(m_context);
    m_context = nullptr;
    m_live = false;
}

// ---- Picture ----

void RdpView::frameFromRdp(const uchar *data, int width, int height, int stride)
{
    bool resized;
    {
        QMutexLocker lock(&m_frameLock);
        resized = m_frame.width() != width || m_frame.height() != height;
        // BGRX in memory is QImage::Format_RGB32 on little-endian machines.
        m_frame = QImage(data, width, height, stride, QImage::Format_RGB32).copy();
    }
    QMetaObject::invokeMethod(
        this,
        [this, resized, width, height] {
            if (resized) {
                m_frameSize = QSize(width, height);
                emit frameSizeChanged();
            }
            update();
        },
        Qt::QueuedConnection);
}

QSizeF RdpView::frameSizeInItem() const
{
    const qreal dpr = window() ? window()->devicePixelRatio() : 1.0;
    return QSizeF(m_frameSize) / dpr;
}

QRectF RdpView::targetRect() const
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

void RdpView::paint(QPainter *painter)
{
    QMutexLocker lock(&m_frameLock);
    if (m_frame.isNull())
        return;
    painter->setRenderHint(QPainter::SmoothPixmapTransform, m_scaling != "actual");
    painter->drawImage(targetRect(), m_frame);
}

void RdpView::setScaling(const QString &s)
{
    const QString v = (s == "stretch" || s == "actual") ? s : QStringLiteral("fit");
    if (v == m_scaling)
        return;
    m_scaling = v;
    emit scalingChanged();
    update();
}

void RdpView::cycleScaling()
{
    setScaling(m_scaling == "fit" ? "stretch" : m_scaling == "stretch" ? "actual" : "fit");
}

// ---- Display size ----

QSize RdpView::wantedDesktopSize() const
{
    const qreal dpr = window() ? window()->devicePixelRatio() : 1.0;
    QSize size;
    if (m_resolution == "custom" && m_customSize.width() > 0 && m_customSize.height() > 0)
        size = m_customSize;
    else if (m_resolution == "screen" && window() && window()->screen())
        size = (QSizeF(window()->screen()->size()) * dpr).toSize();
    else {
        const QSizeF view = m_viewport.isEmpty() ? QSizeF(width(), height()) : m_viewport;
        size = (view * dpr).toSize();
    }
    // RDP wants an even width, and 200 to 8192 pixels each way.
    size.setWidth(qBound(DISPLAY_CONTROL_MIN_MONITOR_WIDTH, size.width() & ~1, DISPLAY_CONTROL_MAX_MONITOR_WIDTH));
    size.setHeight(qBound(DISPLAY_CONTROL_MIN_MONITOR_HEIGHT, size.height(), DISPLAY_CONTROL_MAX_MONITOR_HEIGHT));
    return size;
}

void RdpView::setViewportSize(const QSizeF &size)
{
    if (size == m_viewport)
        return;
    m_viewport = size;
    emit viewportSizeChanged();
    if (m_resolution == "window" && m_live)
        m_layoutTimer.start();
}

void RdpView::displayControlReady()
{
    m_dispReady = true;
    QMetaObject::invokeMethod(this, [this] { sendLayout(); }, Qt::QueuedConnection);
}

// Ask the remote desktop to take the size Ji's window now gives it.
// Servers that keep their own size (KRDP) don't offer display control, so
// nothing is sent there.
void RdpView::sendLayout()
{
    DispClientContext *disp = m_disp;
    if (!m_live || !m_dispReady || !disp || m_resolution != "window")
        return;
    const QSize size = wantedDesktopSize();
    if (size == m_lastLayout && size == m_frameSize)
        return;
    DISPLAY_CONTROL_MONITOR_LAYOUT layout{};
    layout.Flags = DISPLAY_CONTROL_MONITOR_PRIMARY;
    layout.Width = UINT32(size.width());
    layout.Height = UINT32(size.height());
    // Physical size in millimetres, from this screen's own.
    if (window() && window()->screen()) {
        QScreen *screen = window()->screen();
        const qreal dpr = window()->devicePixelRatio();
        const qreal pxW = screen->size().width() * dpr, pxH = screen->size().height() * dpr;
        if (pxW > 0 && pxH > 0) {
            layout.PhysicalWidth = UINT32(qBound(10.0, screen->physicalSize().width() * size.width() / pxW, 10000.0));
            layout.PhysicalHeight = UINT32(qBound(10.0, screen->physicalSize().height() * size.height() / pxH, 10000.0));
        }
    }
    layout.Orientation = ORIENTATION_LANDSCAPE;
    layout.DesktopScaleFactor = UINT32(m_textScale);
    layout.DeviceScaleFactor = deviceScaleFor(m_textScale);
    if (disp->SendMonitorLayout(disp, 1, &layout) == CHANNEL_RC_OK)
        m_lastLayout = size;
}

// ---- Channels ----

void RdpView::channelConnected(const char *name, void *channel)
{
    if (!name || !channel)
        return;
    if (strcmp(name, CLIPRDR_SVC_CHANNEL_NAME) == 0) {
        auto *c = static_cast<CliprdrClientContext *>(channel);
        c->custom = m_context;
        c->ServerCapabilities = clipServerCapabilities;
        c->MonitorReady = clipMonitorReady;
        c->ServerFormatList = clipServerFormatList;
        c->ServerFormatListResponse = clipServerFormatListResponse;
        c->ServerFormatDataRequest = clipServerDataRequest;
        c->ServerFormatDataResponse = clipServerDataResponse;
        m_clip = c;
    } else if (strcmp(name, DISP_DVC_CHANNEL_NAME) == 0) {
        auto *d = static_cast<DispClientContext *>(channel);
        d->custom = m_context;
        d->DisplayControlCaps = dispCaps;
        m_disp = d;
    }
}

void RdpView::channelDisconnected(const char *name)
{
    if (!name)
        return;
    if (strcmp(name, CLIPRDR_SVC_CHANNEL_NAME) == 0) {
        m_clipReady = false;
        m_clip = nullptr;
    } else if (strcmp(name, DISP_DVC_CHANNEL_NAME) == 0) {
        m_dispReady = false;
        m_disp = nullptr;
    }
}

// ---- Clipboard (text both ways) ----
// This machine offers text when it has some; the remote fetches it only when
// pasted. When the remote copies text, Ji fetches it at once and puts it
// on this machine's clipboard.

unsigned RdpView::clipboardMonitorReady()
{
    CliprdrClientContext *c = m_clip;
    if (!c)
        return CHANNEL_RC_OK;
    CLIPRDR_GENERAL_CAPABILITY_SET general{};
    general.capabilitySetType = CB_CAPSTYPE_GENERAL;
    general.capabilitySetLength = CB_CAPSTYPE_GENERAL_LEN;
    general.version = CB_CAPS_VERSION_2;
    general.generalFlags = CB_USE_LONG_FORMAT_NAMES;
    CLIPRDR_CAPABILITIES caps{};
    caps.cCapabilitiesSets = 1;
    caps.capabilitySets = reinterpret_cast<CLIPRDR_CAPABILITY_SET *>(&general);
    const UINT rc = c->ClientCapabilities(c, &caps);
    if (rc != CHANNEL_RC_OK)
        return rc;
    m_clipReady = true;
    sendClipboardFormats();
    return CHANNEL_RC_OK;
}

void RdpView::sendClipboardFormats()
{
    CliprdrClientContext *c = m_clip;
    if (!c || !m_clipReady)
        return;
    bool hasText;
    {
        QMutexLocker lock(&m_clipLock);
        hasText = !m_localText.isEmpty();
    }
    CLIPRDR_FORMAT format{};
    format.formatId = CF_UNICODETEXT;
    CLIPRDR_FORMAT_LIST list{};
    list.common.msgType = CB_FORMAT_LIST;
    list.numFormats = hasText ? 1 : 0;
    list.formats = hasText ? &format : nullptr;
    (void)c->ClientFormatList(c, &list);
}

unsigned RdpView::clipboardServerFormatList(const void *data)
{
    CliprdrClientContext *c = m_clip;
    if (!c)
        return CHANNEL_RC_OK;
    const auto *list = static_cast<const CLIPRDR_FORMAT_LIST *>(data);
    CLIPRDR_FORMAT_LIST_RESPONSE response{};
    response.common.msgType = CB_FORMAT_LIST_RESPONSE;
    response.common.msgFlags = CB_RESPONSE_OK;
    UINT rc = c->ClientFormatListResponse(c, &response);
    if (rc != CHANNEL_RC_OK)
        return rc;
    for (UINT32 i = 0; i < list->numFormats; ++i) {
        if (list->formats[i].formatId == CF_UNICODETEXT) {
            CLIPRDR_FORMAT_DATA_REQUEST request{};
            request.common.msgType = CB_FORMAT_DATA_REQUEST;
            request.requestedFormatId = CF_UNICODETEXT;
            return c->ClientFormatDataRequest(c, &request);
        }
    }
    return CHANNEL_RC_OK;
}

unsigned RdpView::clipboardServerDataRequest(const void *data)
{
    CliprdrClientContext *c = m_clip;
    if (!c)
        return CHANNEL_RC_OK;
    const auto *request = static_cast<const CLIPRDR_FORMAT_DATA_REQUEST *>(data);
    QByteArray bytes;
    if (request->requestedFormatId == CF_UNICODETEXT) {
        QString text;
        {
            QMutexLocker lock(&m_clipLock);
            text = m_localText;
        }
        // Windows text: CRLF line ends, UTF-16, ending in a zero.
        text.replace("\r\n", "\n").replace("\n", "\r\n");
        bytes = QByteArray(reinterpret_cast<const char *>(text.utf16()), text.size() * 2);
        bytes.append(2, '\0');
    }
    CLIPRDR_FORMAT_DATA_RESPONSE response{};
    response.common.msgType = CB_FORMAT_DATA_RESPONSE;
    response.common.msgFlags = bytes.isEmpty() ? CB_RESPONSE_FAIL : CB_RESPONSE_OK;
    response.common.dataLen = UINT32(bytes.size());
    response.requestedFormatData = reinterpret_cast<const BYTE *>(bytes.constData());
    return c->ClientFormatDataResponse(c, &response);
}

unsigned RdpView::clipboardServerDataResponse(const void *data)
{
    const auto *response = static_cast<const CLIPRDR_FORMAT_DATA_RESPONSE *>(data);
    if (!(response->common.msgFlags & CB_RESPONSE_OK) || response->common.dataLen < 2
        || !response->requestedFormatData)
        return CHANNEL_RC_OK;
    QString text = QString::fromUtf16(reinterpret_cast<const char16_t *>(response->requestedFormatData),
                                      qsizetype(response->common.dataLen / 2));
    const qsizetype end = text.indexOf(QChar('\0'));
    if (end >= 0)
        text.truncate(end);
    text.replace("\r\n", "\n");
    QMetaObject::invokeMethod(
        this,
        [this, text] {
            if (QGuiApplication::clipboard()->text() == text)
                return;
            m_ignoreLocalChange = true;
            QGuiApplication::clipboard()->setText(text);
        },
        Qt::QueuedConnection);
    return CHANNEL_RC_OK;
}

void RdpView::localClipboardChanged()
{
    {
        QMutexLocker lock(&m_clipLock);
        m_localText = QGuiApplication::clipboard()->text();
    }
    // Text that just came from the remote isn't offered back to it.
    if (m_ignoreLocalChange) {
        m_ignoreLocalChange = false;
        return;
    }
    sendClipboardFormats();
}

// ---- Input ----

bool RdpView::event(QEvent *e)
{
    // With "keys to the remote" on, Ji's own shortcuts step aside, all but
    // the pass keys (Super+B), so the keyboard can always get back to Ji.
    if (e->type() == QEvent::ShortcutOverride && m_grabKeys && m_live && !passes(e)) {
        e->accept();
        return true;
    }
    // Another key while Super is held back: if a Ji shortcut takes it,
    // the remote must never see the Super press (it would open its Start menu).
    if (e->type() == QEvent::ShortcutOverride && m_heldSuper) {
        const int k = static_cast<QKeyEvent *>(e)->key();
        if (k != Qt::Key_Super_L && k != Qt::Key_Super_R && k != Qt::Key_Meta)
            m_superUsed = true;
    }
    return QQuickPaintedItem::event(e);
}

bool RdpView::passes(QEvent *e) const
{
    const auto *k = static_cast<QKeyEvent *>(e);
    const QKeySequence pressed(QKeyCombination(k->modifiers() & ~Qt::KeypadModifier, Qt::Key(k->key())));
    for (const QString &s : m_passKeys)
        if (QKeySequence::fromString(s, QKeySequence::PortableText).matches(pressed) == QKeySequence::ExactMatch)
            return true;
    return false;
}

void RdpView::setGrabKeys(bool on)
{
    if (on == m_grabKeys)
        return;
    m_grabKeys = on;
    emit grabKeysChanged();
}

bool RdpView::toRemote(QPointF p, int &x, int &y)
{
    QMutexLocker lock(&m_frameLock);
    const QRectF r = targetRect();
    if (r.isEmpty())
        return false;
    x = qBound(0, int((p.x() - r.x()) * m_frame.width() / r.width()), m_frame.width() - 1);
    y = qBound(0, int((p.y() - r.y()) * m_frame.height() / r.height()), m_frame.height() - 1);
    return true;
}

void RdpView::sendMouse(quint16 flags, QPointF p)
{
    int x, y;
    if (!m_live || !toRemote(p, x, y))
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

void RdpView::mousePressEvent(QMouseEvent *e)
{
    forceActiveFocus();
    if (quint16 f = buttonFlag(e->button()))
        sendMouse(f | PTR_FLAGS_DOWN, e->position());
    e->accept();
}

void RdpView::mouseReleaseEvent(QMouseEvent *e)
{
    if (quint16 f = buttonFlag(e->button()))
        sendMouse(f, e->position());
    e->accept();
}

void RdpView::mouseMoveEvent(QMouseEvent *e) { sendMouse(PTR_FLAGS_MOVE, e->position()); }
void RdpView::hoverMoveEvent(QHoverEvent *e) { sendMouse(PTR_FLAGS_MOVE, e->position()); }

void RdpView::wheelEvent(QWheelEvent *e)
{
    e->accept();
    if (!m_live)
        return;
    const int dy = e->angleDelta().y();
    if (dy == 0)
        return;
    const int step = qMin(qAbs(dy), 0xFF);
    quint16 flags = PTR_FLAGS_WHEEL;
    if (dy < 0)
        flags |= PTR_FLAGS_WHEEL_NEGATIVE | ((0x100 - step) & 0xFF);
    else
        flags |= step;
    freerdp_client_send_wheel_event(reinterpret_cast<rdpClientContext *>(m_context), flags);
}

void RdpView::sendScancode(quint32 sc, bool down)
{
    if (!m_live)
        return;
    freerdp_input_send_keyboard_event_ex(m_context->input, down, FALSE, sc);
}

void RdpView::sendCtrlAltDel()
{
    if (!m_live)
        return;
    sendScancode(RDP_SCANCODE_LCONTROL, true);
    sendScancode(RDP_SCANCODE_LMENU, true);
    sendScancode(RDP_SCANCODE_DELETE, true);
    sendScancode(RDP_SCANCODE_DELETE, false);
    sendScancode(RDP_SCANCODE_LMENU, false);
    sendScancode(RDP_SCANCODE_LCONTROL, false);
    forceActiveFocus();
}

void RdpView::sendKey(QKeyEvent *e, bool down)
{
    e->accept();
    if (!m_live)
        return;
    // Qt on Wayland gives the XKB keycode as the native scan code.
    const DWORD vk = GetVirtualKeyCodeFromKeycode(e->nativeScanCode(), WINPR_KEYCODE_TYPE_XKB);
    const DWORD sc = GetVirtualScanCodeFromVirtualKeyCode(vk, WINPR_KBD_TYPE_IBM_ENHANCED);
    if (sc == RDP_SCANCODE_UNKNOWN)
        return;
    static const QList<quint32> ctrl{RDP_SCANCODE_LCONTROL, RDP_SCANCODE_RCONTROL};
    static const QList<quint32> shift{RDP_SCANCODE_LSHIFT, RDP_SCANCODE_RSHIFT};
    static const QList<quint32> alt{RDP_SCANCODE_LMENU, RDP_SCANCODE_RMENU};
    if (sc == RDP_SCANCODE_LWIN || sc == RDP_SCANCODE_RWIN) {
        if (down) {
            if (!m_heldSuper && !m_downKeys.contains(sc)) { m_heldSuper = sc; m_superUsed = false; }
            if (m_heldSuper == sc)
                return;
        } else if (m_heldSuper == sc) {
            // Released while still held back: alone it is a tap for the
            // remote; after a key a Ji shortcut took, nothing at all.
            const bool tap = !m_superUsed;
            m_heldSuper = 0;
            m_superUsed = false;
            if (tap) {
                sendScancode(sc, true);
                sendScancode(sc, false);
            }
            return;
        }
    } else if (down) {
        flushSuper();
    }
    const bool isModifier = ctrl.contains(sc) || shift.contains(sc) || alt.contains(sc);
    // A key that arrives with a modifier the remote never saw go down (Omarchy
    // turns Super+C into Ctrl+C this way) gets that modifier around it.
    QList<quint32> added;
    if (down && !isModifier) {
        auto held = [this](const QList<quint32> &keys) {
            return std::any_of(keys.begin(), keys.end(), [this](quint32 k) { return m_downKeys.contains(k); });
        };
        if ((e->modifiers() & Qt::ControlModifier) && !held(ctrl)) added << RDP_SCANCODE_LCONTROL;
        if ((e->modifiers() & Qt::ShiftModifier) && !held(shift)) added << RDP_SCANCODE_LSHIFT;
        if ((e->modifiers() & Qt::AltModifier) && !held(alt)) added << RDP_SCANCODE_LMENU;
    }
    for (quint32 m : std::as_const(added))
        sendScancode(m, true);
    if (down && !m_downKeys.contains(sc))
        m_downKeys << sc;
    else if (!down)
        m_downKeys.removeAll(sc);
    freerdp_input_send_keyboard_event_ex(m_context->input, down, e->isAutoRepeat() && down, sc);
    for (auto it = added.crbegin(); it != added.crend(); ++it)
        sendScancode(*it, false);
}

void RdpView::flushSuper()
{
    if (!m_heldSuper)
        return;
    sendScancode(m_heldSuper, true);
    m_downKeys << m_heldSuper;
    m_heldSuper = 0;
    m_superUsed = false;
}

// Keys still held when focus leaves (Ji's own shortcuts, a click
// elsewhere) are released on the remote, so none stays stuck down there.
void RdpView::focusOutEvent(QFocusEvent *e)
{
    if (m_live)
        for (quint32 sc : std::as_const(m_downKeys))
            freerdp_input_send_keyboard_event_ex(m_context->input, FALSE, FALSE, sc);
    m_downKeys.clear();
    m_heldSuper = 0;            // Ji took the chord (Super+B moves focus)
    m_superUsed = false;
    QQuickPaintedItem::focusOutEvent(e);
}

void RdpView::keyPressEvent(QKeyEvent *e) { sendKey(e, true); }
void RdpView::keyReleaseEvent(QKeyEvent *e) { sendKey(e, false); }
