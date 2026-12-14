#include "bridge.hpp"

#include <QDir>
#include <QCryptographicHash>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonObject>
#include <QPointer>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QtGui/qguiapplication_platform.h>
#include <xcb/shape.h>
#include <xcb/xcb.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <utility>
#include <unistd.h>

#ifndef FORMA_I3_MSG
#define FORMA_I3_MSG "i3-msg"
#endif

namespace {
constexpr int ipcTimeoutMs = 325;
constexpr qsizetype replyLimit = 8 * 1024 * 1024;
constexpr qsizetype headerSize = 14;
constexpr quint32 commandType = 0, workspaceType = 1, subscriptionType = 2, treeType = 4;
constexpr quint32 eventBit = 1u << 31;
constexpr int workspacesLimit = 256;
constexpr int windowsLimit = 3072;

QByteArray i3Frame(quint32 type, const QByteArray &payload) {
    QByteArray frame("i3-ipc", 6);
    // Both fields are in the i3 process's native byte order on the local socket.
    const quint32 length = payload.size();
    frame.append(reinterpret_cast<const char *>(&length), sizeof(length));
    frame.append(reinterpret_cast<const char *>(&type), sizeof(type));
    frame.append(payload);
    return frame;
}

enum class FrameStatus { Incomplete, Invalid, Ready };
FrameStatus readI3Frame(QLocalSocket &socket, quint32 &type, QByteArray &body) {
    const auto header = socket.peek(headerSize);
    if (header.size() < headerSize) return FrameStatus::Incomplete;
    if (!header.startsWith("i3-ipc")) return FrameStatus::Invalid;
    quint32 length;
    std::memcpy(&length, header.constData() + 6, sizeof(length));
    if (length > replyLimit) return FrameStatus::Invalid;
    if (socket.bytesAvailable() < headerSize + length) return FrameStatus::Incomplete;
    std::memcpy(&type, header.constData() + 10, sizeof(type));
    socket.read(headerSize);
    body = socket.read(length);
    return FrameStatus::Ready;
}
bool enabledEnv(const char *variable) {
    const auto value = qEnvironmentVariable(variable).trimmed().toLower();
    return value == "1" || value == "true" || value == "yes" || value == "on";
}
QString number(const QJsonValue &v) {
    const auto n = v.toInteger();
    return n > 0 ? QString::number(n) : QString();
}
QRect geometry(const QJsonValue &value) {
    const auto rect = value.toObject();
    return {rect.value(QStringLiteral("x")).toInt(), rect.value(QStringLiteral("y")).toInt(),
            rect.value(QStringLiteral("width")).toInt(), rect.value(QStringLiteral("height")).toInt()};
}
QVariantMap bounds(const QRect &rect) {
    return {{QStringLiteral("x"), rect.x()}, {QStringLiteral("y"), rect.y()},
            {QStringLiteral("width"), rect.width()}, {QStringLiteral("height"), rect.height()}};
}
xcb_connection_t *x11Connection() {
    if (auto *app = qobject_cast<QGuiApplication *>(QCoreApplication::instance())) {
        if (auto *native = app->nativeInterface<QNativeInterface::QX11Application>())
            return native->connection();
    }
    return nullptr;
}
xcb_window_t inputFocus(xcb_connection_t *connection) {
    std::unique_ptr<xcb_get_input_focus_reply_t, decltype(&std::free)> reply(
        xcb_get_input_focus_reply(connection, xcb_get_input_focus(connection), nullptr), &std::free);
    return reply ? reply->focus : xcb_window_t(XCB_NONE);
}
xcb_window_t rootWindow(xcb_connection_t *connection, xcb_window_t window) {
    std::unique_ptr<xcb_get_geometry_reply_t, decltype(&std::free)> reply(
        xcb_get_geometry_reply(connection, xcb_get_geometry(connection, window), nullptr), &std::free);
    return reply ? reply->root : xcb_window_t(XCB_NONE);
}
xcb_atom_t findAtom(xcb_connection_t *connection, const QByteArray &name, bool existingOnly = true) {
    std::unique_ptr<xcb_intern_atom_reply_t, decltype(&std::free)> reply(
        xcb_intern_atom_reply(connection, xcb_intern_atom(connection, existingOnly, name.size(), name.constData()), nullptr),
        &std::free);
    return reply ? reply->atom : xcb_atom_t(XCB_NONE);
}
QString x11SocketPath() {
    auto *connection = x11Connection();
    if (!connection) return {};
    const auto atom = findAtom(connection, "I3_SOCKET_PATH");
    if (!atom) return {};
    const auto display = qgetenv("DISPLAY");
    const auto dot = display.lastIndexOf('.');
    int screen = dot > display.lastIndexOf(':') ? display.mid(dot + 1).toInt() : 0;
    auto root = xcb_setup_roots_iterator(xcb_get_setup(connection));
    while (screen-- > 0 && root.rem) xcb_screen_next(&root);
    if (!root.rem) return {};
    std::unique_ptr<xcb_get_property_reply_t, decltype(&std::free)> reply(
        xcb_get_property_reply(connection,
            xcb_get_property(connection, false, root.data->root, atom, XCB_GET_PROPERTY_TYPE_ANY, 0, 1024), nullptr), &std::free);
    if (!reply || reply->format != 8 || reply->bytes_after) return {};
    return QFile::decodeName(QByteArray(static_cast<const char *>(xcb_get_property_value(reply.get())),
                                      xcb_get_property_value_length(reply.get()))).trimmed();
}
xcb_window_t activeX11Window(xcb_connection_t *connection, xcb_window_t window) {
    const auto root = rootWindow(connection, window);
    const auto activeAtom = findAtom(connection, "_NET_ACTIVE_WINDOW");
    if (!root || !activeAtom) return XCB_NONE;
    std::unique_ptr<xcb_get_property_reply_t, decltype(&std::free)> reply(
        xcb_get_property_reply(connection,
            xcb_get_property(connection, false, root, activeAtom, XCB_ATOM_WINDOW, 0, 1), nullptr),
        &std::free);
    if (!reply || reply->format != 32 || reply->length != 1) return XCB_NONE;
    return *static_cast<const xcb_window_t *>(xcb_get_property_value(reply.get()));
}
bool focusMappedWindow(xcb_connection_t *connection, xcb_window_t window) {
    std::unique_ptr<xcb_get_window_attributes_reply_t, decltype(&std::free)> attributes(
        xcb_get_window_attributes_reply(connection, xcb_get_window_attributes(connection, window), nullptr),
        &std::free);
    if (!attributes || attributes->map_state != XCB_MAP_STATE_VIEWABLE) return false;
    xcb_set_input_focus(connection, XCB_INPUT_FOCUS_POINTER_ROOT, window, XCB_CURRENT_TIME);
    xcb_flush(connection);
    return true;
}
bool setRegion(QWindow *window, const QVariantList &rectangles, xcb_shape_kind_t kind) {
    auto *connection = x11Connection();
    if (!window || !connection || rectangles.size() > 32) return false;
    const auto *extension = xcb_get_extension_data(connection, &xcb_shape_id);
    if (!extension || !extension->present) return false;

    QVector<xcb_rectangle_t> region;
    region.reserve(rectangles.size());
    const QRect limits(QPoint(0, 0), window->size());
    const qreal scale = window->devicePixelRatio();
    for (const auto &entry : rectangles) {
        const auto rect = entry.toRect().intersected(limits);
        if (rect.isEmpty()) continue;
        const int left = std::floor(rect.x() * scale);
        const int top = std::floor(rect.y() * scale);
        const int right = std::ceil((rect.x() + rect.width()) * scale);
        const int bottom = std::ceil((rect.y() + rect.height()) * scale);
        if (left > INT16_MAX || top > INT16_MAX || right - left > UINT16_MAX || bottom - top > UINT16_MAX)
            return false;
        region.append({static_cast<int16_t>(left), static_cast<int16_t>(top),
                       static_cast<uint16_t>(right - left), static_cast<uint16_t>(bottom - top)});
    }
    xcb_shape_rectangles(connection, XCB_SHAPE_SO_SET, kind, XCB_CLIP_ORDERING_UNSORTED,
                         static_cast<xcb_window_t>(window->winId()), 0, 0, region.size(), region.constData());
    xcb_flush(connection);
    return true;
}
QString caption(QString value, int limit = 180) {
    for (QChar &c : value) {
        if (c.category() == QChar::Other_Control || c.category() == QChar::Other_Format)
            c = QLatin1Char(' ');
        else if (c == QLatin1Char('<'))
            c = QChar(0x2039);
        else if (c == QLatin1Char('>'))
            c = QChar(0x203a);
    }
    value = value.simplified();
    if (value.size() <= limit) return value;
    value.truncate(limit - 1);
    if (!value.isEmpty() && value.back().isHighSurrogate()) value.chop(1);
    return value + QChar(0x2026);
}
bool overlay(const QString &id) {
    static const QStringList own{QStringLiteral("forma-overlay"), QStringLiteral("forma-native"),
                                QStringLiteral("forma-shell"), QStringLiteral("forma"),
                                QStringLiteral("forma-workspace-panel"), QStringLiteral("FormaWorkspacePanel")};
    return own.contains(id, Qt::CaseInsensitive);
}
bool commandOK(const QJsonDocument &reply) {
    const auto a = reply.array();
    if (!reply.isArray() || a.size() != 1) return false;
    return a.first().toObject().value(QStringLiteral("success")).toBool();
}
}

FormaBridge::FormaBridge(QObject *parent, bool persistence, bool anchorMode, QStringList components, bool barMode)
    : QObject(parent),
      m_reduceMotion(enabledEnv("FORMA_REDUCE_MOTION")),
      m_anchorMode(anchorMode),
      m_barMode(barMode),
      m_components(std::move(components)),
      m_persist(persistence && !enabledEnv("FORMA_DISABLE_TRAIL_PERSIST"))
{
    const QString configured = QString::fromUtf8(FORMA_I3_MSG);
    m_program = QFileInfo(configured).isAbsolute()
        ? configured : QStandardPaths::findExecutable(configured);
    m_eventRefresh.setSingleShot(true);
    connect(&m_eventRefresh, &QTimer::timeout, this, &FormaBridge::refresh);
    m_reconnect.setSingleShot(true);
    m_reconnect.setInterval(2500);
    connect(&m_reconnect, &QTimer::timeout, this, &FormaBridge::refresh);

    m_events.setReadBufferSize(replyLimit + headerSize);
    connect(&m_events, &QLocalSocket::connected, this, [this] {
        m_audibleWorkspace.clear();
        m_events.write(i3Frame(subscriptionType, R"(["workspace","output","window","shutdown"])"));
        // Include changes made between the initial snapshot and the subscription.
        queueRefresh();
    });
    connect(&m_events, &QLocalSocket::readyRead, this, [this] {
        while (true) {
            quint32 type;
            QByteArray body;
            switch (readI3Frame(m_events, type, body)) {
            case FrameStatus::Incomplete: return;
            case FrameStatus::Invalid: scheduleReconnect(); return;
            case FrameStatus::Ready:
                if (type == subscriptionType && !QJsonDocument::fromJson(body).object().value(QStringLiteral("success")).toBool()) {
                    scheduleReconnect();
                    return;
                }
                if (type & eventBit) queueRefresh();
                if (type == eventBit) workspaceEvent(QJsonDocument::fromJson(body).object());
                break;
            }
        }
    });
    connect(&m_events, &QLocalSocket::disconnected, this, &FormaBridge::scheduleReconnect);
    connect(&m_events, &QLocalSocket::errorOccurred, this, &FormaBridge::scheduleReconnect);
}

FormaBridge::~FormaBridge() {
    m_events.disconnect(this);
    m_events.abort();
    restoreOverlayFocus();
}

void FormaBridge::prepareOverlay(QWindow *window) {
    auto *connection = x11Connection();
    if (!window || !connection || !window->flags().testFlag(Qt::BypassWindowManagerHint)) return;
    const auto xid = static_cast<xcb_window_t>(window->winId());
    const auto typeProperty = findAtom(connection, "_NET_WM_WINDOW_TYPE", false);
    const auto type = findAtom(connection,
        m_anchorMode && !m_barMode ? "_NET_WM_WINDOW_TYPE_DOCK" : "_NET_WM_WINDOW_TYPE_POPUP_MENU", false);
    if (typeProperty && type)
        xcb_change_property(connection, XCB_PROP_MODE_REPLACE, xid, typeProperty, XCB_ATOM_ATOM, 32, 1, &type);

    // The persistent strip reserves no desktop area, and the QML contour
    // has its own shadow. Advertise the latter to compositors that honor it.
    const auto shadowProperty = findAtom(connection, "_COMPTON_SHADOW", false);
    const uint32_t shadow = 0;
    if (shadowProperty)
        xcb_change_property(connection, XCB_PROP_MODE_REPLACE, xid,
                            shadowProperty, XCB_ATOM_CARDINAL, 32, 1, &shadow);
    xcb_flush(connection);
}

bool FormaBridge::prepareDock(QWindow *window) {
    auto *connection = x11Connection();
    if (!window || !connection || !m_barMode || window->flags().testFlag(Qt::BypassWindowManagerHint)) return false;
    const auto xid = static_cast<xcb_window_t>(window->winId());
    std::unique_ptr<xcb_get_geometry_reply_t, decltype(&std::free)> geometry(
        xcb_get_geometry_reply(connection, xcb_get_geometry(connection, xid), nullptr), &std::free);
    // This stage supports the top edge of the primary output.
    if (!geometry || geometry->y != 0 || geometry->x < 0 || !geometry->width || !geometry->height) return false;
    const uint32_t first = geometry->x;
    const uint32_t last = first + geometry->width - 1;
    const auto partial = findAtom(connection, "_NET_WM_STRUT_PARTIAL", false);
    const auto basic = findAtom(connection, "_NET_WM_STRUT", false);
    const auto typeProperty = findAtom(connection, "_NET_WM_WINDOW_TYPE", false);
    const auto type = findAtom(connection, "_NET_WM_WINDOW_TYPE_DOCK", false);
    if (!partial || !basic || !typeProperty || !type) return false;

    // i3 docks are reparented and may be absent from _NET_CLIENT_LIST.
    // Refuse to reserve the same edge as another viewable dock.
    QVector<xcb_window_t> children;
    auto gather = [&](xcb_window_t parent) {
        std::unique_ptr<xcb_query_tree_reply_t, decltype(&std::free)> tree(
            xcb_query_tree_reply(connection, xcb_query_tree(connection, parent), nullptr), &std::free);
        if (!tree) return false;
        const auto *ids = xcb_query_tree_children(tree.get());
        const auto length = xcb_query_tree_children_length(tree.get());
        for (int i = 0; i < length; ++i) if (ids[i] != xid) children.append(ids[i]);
        return true;
    };
    if (!gather(geometry->root)) return false;
    const auto topLevel = children.size();
    for (qsizetype i = 0; i < topLevel; ++i) gather(children.at(i));
    QVector<xcb_get_property_cookie_t> pending;
    for (const auto id : std::as_const(children))
        pending.append(xcb_get_property(connection, false, id, partial, XCB_ATOM_CARDINAL, 0, 12));
    bool occupied = false;
    for (qsizetype i = 0; i < children.size(); ++i) {
        std::unique_ptr<xcb_get_property_reply_t, decltype(&std::free)> info(
            xcb_get_property_reply(connection, pending.at(i), nullptr), &std::free);
        if (!info || info->format != 32 || info->value_len < 12) continue;
        const auto *strut = static_cast<const uint32_t *>(xcb_get_property_value(info.get()));
        if (!strut[2] || strut[8] > last || strut[9] < first) continue;
        std::unique_ptr<xcb_get_window_attributes_reply_t, decltype(&std::free)> attributes(
            xcb_get_window_attributes_reply(connection, xcb_get_window_attributes(connection, children.at(i)), nullptr), &std::free);
        if (attributes && attributes->map_state == XCB_MAP_STATE_VIEWABLE) occupied = true;
    }
    if (occupied) return false;

    const uint32_t strut[] = {0, 0, geometry->height, 0, 0, 0, 0, 0, first, last, 0, 0};
    xcb_change_property(connection, XCB_PROP_MODE_REPLACE, xid, typeProperty, XCB_ATOM_ATOM, 32, 1, &type);
    xcb_change_property(connection, XCB_PROP_MODE_REPLACE, xid, partial, XCB_ATOM_CARDINAL, 32, 12, strut);
    xcb_change_property(connection, XCB_PROP_MODE_REPLACE, xid, basic, XCB_ATOM_CARDINAL, 32, 4, strut);
    xcb_flush(connection);
    return true;
}

void FormaBridge::acquireOverlayFocus(QWindow *window) {
    if (!window || !window->isVisible()) return;
    auto *connection = x11Connection();
    if (!connection || !window->flags().testFlag(Qt::BypassWindowManagerHint)) {
        window->requestActivate();
        return;
    }
    const auto target = static_cast<xcb_window_t>(window->winId());
    const auto previous = inputFocus(connection);
    if (previous == target) return;
    if (focusMappedWindow(connection, target)) {
        m_overlayFocusWindow = target;
        m_previousInputWindow = previous;
        m_previousInputWorkspace = activeWorkspace();
    }
}

void FormaBridge::releaseOverlayFocus(QWindow *window, bool restore) {
    if (!window || !m_overlayFocusWindow || window->winId() != m_overlayFocusWindow) return;
    if (restore) restoreOverlayFocus();
    else {
        m_overlayFocusWindow = XCB_NONE;
        m_previousInputWindow = XCB_NONE;
        m_previousInputWorkspace.clear();
    }
}

void FormaBridge::restoreOverlayFocus() {
    if (!m_overlayFocusWindow) return;
    const auto previous = std::exchange(m_previousInputWindow, XCB_NONE);
    const auto overlayWindow = std::exchange(m_overlayFocusWindow, XCB_NONE);
    const auto previousWorkspace = std::exchange(m_previousInputWorkspace, QString());
    auto *connection = x11Connection();
    if (!connection || inputFocus(connection) != overlayWindow) return;

    const auto x11Active = activeX11Window(connection, overlayWindow);
    const auto *confirmed = byId(m_snapshot, activeWindowId());
    const auto confirmedXid = confirmed ? confirmed->xid.toUInt() : XCB_NONE;
    if (confirmedXid && (!x11Active || x11Active == confirmedXid) && focusMappedWindow(connection, confirmedXid))
        return;
    // A dispatched workspace transition can publish its EWMH focus before the
    // next IPC snapshot. Only use an i3 application already known in this session.
    const bool knownActive = x11Active && std::any_of(m_snapshot.windows.begin(), m_snapshot.windows.end(),
        [x11Active](const Window &candidate) { return candidate.xid.toUInt() == x11Active; });
    if (knownActive && focusMappedWindow(connection, x11Active)) return;
    if (previous && previousWorkspace == activeWorkspace() && (!x11Active || x11Active == previous) &&
        focusMappedWindow(connection, previous))
        return;

    // The old application may have disappeared while the overlay was open.
    xcb_set_input_focus(connection, XCB_INPUT_FOCUS_POINTER_ROOT,
                        XCB_INPUT_FOCUS_POINTER_ROOT, XCB_CURRENT_TIME);
    xcb_flush(connection);
}

bool FormaBridge::setOverlayInputRegion(QWindow *window, int x, int y, int width, int height) {
    return setOverlayInputRegions(window, {QRect(x, y, width, height)});
}

bool FormaBridge::setOverlayInputRegions(QWindow *window, const QVariantList &rectangles) {
    return setRegion(window, rectangles, XCB_SHAPE_SK_INPUT);
}

bool FormaBridge::setOverlayPaintRegion(QWindow *window, const QVariantList &rectangles) {
    return setRegion(window, rectangles, XCB_SHAPE_SK_BOUNDING);
}

bool FormaBridge::hasX11Compositor(QWindow *window) const {
    auto *connection = x11Connection();
    if (!window || !connection) return false;
    const auto root = rootWindow(connection, static_cast<xcb_window_t>(window->winId()));
    int number = 0;
    for (auto screen = xcb_setup_roots_iterator(xcb_get_setup(connection)); screen.rem;
         xcb_screen_next(&screen), ++number) {
        if (screen.data->root != root) continue;
        const auto compositor = findAtom(connection, "_NET_WM_CM_S" + QByteArray::number(number));
        if (!compositor) return false;
        std::unique_ptr<xcb_get_selection_owner_reply_t, decltype(&std::free)> owner(
            xcb_get_selection_owner_reply(connection, xcb_get_selection_owner(connection, compositor), nullptr),
            &std::free);
        return owner && owner->owner != XCB_NONE;
    }
    return false;
}

void FormaBridge::run(const QString &type, const QString &payload, Reply callback) {
    if (m_socket.isEmpty()) {
        QTimer::singleShot(0, this, [call = std::move(callback)] { call({}); });
        return;
    }
    const quint32 expected = type == QStringLiteral("command") ? commandType :
        type == QStringLiteral("get_tree") ? treeType : workspaceType;
    auto *socket = new QLocalSocket(this);
    socket->setReadBufferSize(replyLimit + headerSize);
    auto *deadline = new QTimer(socket);
    deadline->setSingleShot(true);
    auto ended = std::make_shared<bool>(false);
    const auto finish = [socket, deadline, ended, callback = std::move(callback)](QJsonDocument reply = {}) {
        if (std::exchange(*ended, true)) return;
        deadline->stop();
        socket->deleteLater();
        callback(std::move(reply));
    };
    connect(socket, &QLocalSocket::connected, this, [socket, request = i3Frame(expected, payload.toUtf8())] {
        socket->write(request);
    });
    connect(socket, &QLocalSocket::readyRead, this, [socket, expected, finish] {
        quint32 type;
        QByteArray body;
        const auto status = readI3Frame(*socket, type, body);
        if (status == FrameStatus::Invalid) finish();
        if (status == FrameStatus::Ready) finish(type == expected ? QJsonDocument::fromJson(body) : QJsonDocument());
    });
    connect(socket, &QLocalSocket::errorOccurred, this, [finish] { finish(); });
    connect(socket, &QLocalSocket::disconnected, this, [finish] { finish(); });
    connect(deadline, &QTimer::timeout, this, [finish] { finish(); });
    deadline->start(ipcTimeoutMs);
    socket->connectToServer(m_socket);
}

void FormaBridge::discoverSocket(std::function<void()> ready) {
    m_socket.clear();
    auto socket = qEnvironmentVariable("I3SOCK").trimmed();
    if (!QFileInfo(socket).isAbsolute()) socket = x11SocketPath();
    if (QFileInfo(socket).isAbsolute()) {
        m_socket = QDir::cleanPath(socket);
        m_socketResolved = true;
        m_anchor = loadTrail();
        ready();
        return;
    }
    const auto sibling = QFileInfo(m_program).absoluteDir().filePath(QStringLiteral("i3"));
    auto program = QFileInfo(sibling).isExecutable() ? sibling : QStandardPaths::findExecutable(QStringLiteral("i3"));
    if (program.isEmpty()) {
        m_socketResolved = true;
        ready();  // Never connect through i3-msg's implicit /tmp fallback.
        return;
    }
    auto *process = new QProcess(this);
    auto *timer = new QTimer(process);
    timer->setSingleShot(true);
    timer->setTimerType(Qt::PreciseTimer);
    const auto finished = std::make_shared<bool>(false);
    auto done = [this,process,timer,ready=std::move(ready),finished](bool ok) {
        if (std::exchange(*finished,true)) return;
        timer->stop();
        if (ok) {
            const auto path = QString::fromLocal8Bit(process->readAllStandardOutput()).trimmed();
            if (path.size() < 1024 && !path.contains(QLatin1Char('\n')) && QFileInfo(path).isAbsolute())
                m_socket = QDir::cleanPath(path);
        }
        if (process->state()!=QProcess::NotRunning) process->kill();
        process->deleteLater();
        m_socketResolved = true;
        m_anchor = loadTrail();
        ready();
    };
    QObject::connect(timer,&QTimer::timeout,this,[done]{done(false);});
    QObject::connect(process,&QProcess::errorOccurred,this,[done](QProcess::ProcessError){done(false);});
    QObject::connect(process,qOverload<int,QProcess::ExitStatus>(&QProcess::finished),this,
        [done](int code,QProcess::ExitStatus status){done(code==0&&status==QProcess::NormalExit);});
    timer->start(175);
    process->start(program,{QStringLiteral("--get-socketpath")},QIODevice::ReadOnly);
}

void FormaBridge::snapshot(SnapshotReply ready) {
    run(QStringLiteral("get_workspaces"), {}, [this, ready = std::move(ready)](const QJsonDocument &spaces) {
        if (!spaces.isArray() || spaces.array().size() > workspacesLimit) { ready(false, {}); return; }
        run(QStringLiteral("get_tree"), {}, [ready, spaces](const QJsonDocument &tree) {
            const auto root = tree.object();
            if (!tree.isObject() || root.value(QStringLiteral("type")).toString() != QStringLiteral("root")) {
                ready(false, {}); return;
            }
            Snapshot snap;
            snap.rootId = number(root.value(QStringLiteral("id")));
            if (snap.rootId.isEmpty()) { ready(false, {}); return; }
            for (const auto &raw : spaces.array()) {
                const auto o = raw.toObject();
                Space s;
                s.id = number(o.value(QStringLiteral("id")));
                s.name = o.value(QStringLiteral("name")).toString();
                s.number = o.value(QStringLiteral("num")).toInt(-1);
                if (s.name.isEmpty() || s.name == QStringLiteral("__i3_scratch") || s.name.size() > 256) continue;
                s.label = caption(s.name, 58);
                s.output = caption(o.value(QStringLiteral("output")).toString(), 52);
                s.rect = geometry(o.value(QStringLiteral("rect")));
                s.focused = o.value(QStringLiteral("focused")).toBool();
                s.urgent = o.value(QStringLiteral("urgent")).toBool();
                s.visible = o.value(QStringLiteral("visible")).toBool();
                if (s.focused) snap.activeWorkspace = s.name;
                snap.workspaces.append(std::move(s));
            }
            // Traverse each container in i3's focus order (including floating children).
            // When Forma itself has input focus, take the most recently focused other
            // client on that same workspace rather than guessing another workspace.
            QVector<Window> windows;
            std::function<void(const QJsonObject&,const QString&,int)> visit;
            visit = [&](const QJsonObject &o, const QString &parentWorkspace, int depth) {
                if (depth > 96 || windows.size() >= windowsLimit) return;
                const auto type = o.value(QStringLiteral("type")).toString();
                const auto nodeName = o.value(QStringLiteral("name")).toString();
                if (type == QStringLiteral("dockarea") || nodeName == QStringLiteral("__i3") ||
                    nodeName == QStringLiteral("__i3_scratch")) return;
                const auto workspace = type == QStringLiteral("workspace") ? nodeName : parentWorkspace;
                const auto id = number(o.value(QStringLiteral("id")));
                const auto xid = number(o.value(QStringLiteral("window")));
                const auto props = o.value(QStringLiteral("window_properties")).toObject();
                const auto klass = props.value(QStringLiteral("class")).toString();
                const auto instance = props.value(QStringLiteral("instance")).toString();
                if (!workspace.isEmpty() && !id.isEmpty() && !xid.isEmpty() &&
                    !overlay(klass) && !overlay(instance)) {
                    Window w;
                    w.id = id; w.xid = xid; w.workspace = workspace;
                    w.rect = geometry(o.value(QStringLiteral("rect")));
                    w.appClass = klass;
                    w.appInstance = instance;
                    w.appId = o.value(QStringLiteral("app_id")).toString();
                    w.app = caption(klass.isEmpty() ? instance : klass, 46);
                    if (w.app.isEmpty()) w.app = QStringLiteral("Приложение");
                    w.title = caption(nodeName);
                    if (w.title.isEmpty()) w.title = w.app;
                    w.focused = o.value(QStringLiteral("focused")).toBool();
                    if (w.focused) snap.focusedId = id;
                    windows.append(std::move(w));
                }
                QVector<QJsonObject> children;
                for (const auto &child : o.value(QStringLiteral("nodes")).toArray()) children.append(child.toObject());
                for (const auto &child : o.value(QStringLiteral("floating_nodes")).toArray()) children.append(child.toObject());
                for (const auto &fid : o.value(QStringLiteral("focus")).toArray()) {
                    const auto f = fid.toInteger();
                    for (auto &child : children) {
                        if (!child.isEmpty() && child.value(QStringLiteral("id")).toInteger() == f) {
                            const auto selected = std::exchange(child,QJsonObject{});
                            visit(selected,workspace,depth+1);
                            break;
                        }
                    }
                }
                for (const auto &child : children) if (!child.isEmpty()) visit(child,workspace,depth+1);
            };
            visit(root, {}, 0);
            if (snap.focusedId.isEmpty()) {
                for (const auto &window : windows) if (window.workspace == snap.activeWorkspace) {
                    snap.focusedId = window.id;
                    break;
                }
            }
            for (auto &window : windows) window.focused = window.id == snap.focusedId;
            // i3's focus traversal determines the active fallback, but changing focus
            // must not reorder the displayed windows or move the marker's targets.
            std::sort(windows.begin(), windows.end(), [](const Window &a, const Window &b) {
                return a.workspace == b.workspace ? a.id < b.id : a.workspace < b.workspace;
            });
            snap.windows = std::move(windows);
            ready(true,std::move(snap));
        });
    });
}

void FormaBridge::finishBootstrap() {
    if (m_bootstrapped) return;
    m_bootstrapped = true;
    emit bootstrapReady();
}

void FormaBridge::queueRefresh() {
    m_dirty = true;
    if (!m_refreshing && !m_mutation && !m_dismissed && !m_eventRefresh.isActive()) m_eventRefresh.start(35);
}

void FormaBridge::workspaceEvent(const QJsonObject &event)
{
    // i3 workspace::focus is the confirmation. Parse every frame before merging
    // refreshes. Snapshot load, reconnect, rename and window::focus are silent.
    if (event.value(QStringLiteral("change")).toString() != QStringLiteral("focus")) return;
    const auto old = event.value(QStringLiteral("old")).toObject();
    const auto current = event.value(QStringLiteral("current")).toObject();
    const auto from = number(old.value(QStringLiteral("id")));
    const auto to = number(current.value(QStringLiteral("id")));
    if (to.isEmpty() || to == m_audibleWorkspace) return;
    m_audibleWorkspace = to;
    if (m_eventRefresh.isActive()) m_eventRefresh.start(0);
    if (from.isEmpty() || from == to || m_dismissed) return;

    // Use actual positions only when the event and the last i3 order agree.
    // Focus IPC has no wrap flag. Endpoints are ordinary positions on this output.
    int distance = 0;
    const QString output = old.value(QStringLiteral("output")).toString();
    if (!output.isEmpty() && output == current.value(QStringLiteral("output")).toString()) {
        int a = -1, b = -1, count = 0, last = 0;
        bool ordered = true;
        for (const auto &s : m_snapshot.workspaces) {
            if (s.output != output) continue;
            if (s.number <= last) ordered = false;
            last = s.number;
            if (s.id == from && s.number == old.value(QStringLiteral("num")).toInt(-1)) a=count;
            if (s.id == to && s.number == current.value(QStringLiteral("num")).toInt(-1)) b=count;
            ++count;
        }
        if (ordered && a>=0 && b>=0) distance=b-a;
    }
    emit workspaceFocused(distance);
}

void FormaBridge::scheduleReconnect() {
    if (!qobject_cast<QGuiApplication *>(QCoreApplication::instance()) || m_dismissed) return;
    if (!m_reconnect.isActive()) {
        m_reconnect.start();
        m_socketResolved = false;
        m_events.abort();
    }
}

void FormaBridge::watchEvents() {
    if (!qobject_cast<QGuiApplication *>(QCoreApplication::instance()) || m_dismissed || m_socket.isEmpty() ||
        m_events.state() != QLocalSocket::UnconnectedState) return;
    m_reconnect.stop();
    m_events.connectToServer(m_socket);
}

void FormaBridge::refresh() {
    if (m_refreshing || m_mutation || m_dismissed) return;
    m_dirty = false;
    m_refreshing = true;
    auto read = [this] { snapshot([this](bool ok, Snapshot s) {
        m_refreshing = false;
        if (ok) { applySnapshot(std::move(s)); watchEvents(); }
        else { unavailable(); scheduleReconnect(); }
        finishBootstrap();
        advancePending();
        if (m_dirty) queueRefresh();
    }); };
    if (m_socketResolved && !m_socket.isEmpty() && QFileInfo::exists(m_socket)) read();
    else discoverSocket(read);
}

void FormaBridge::applySnapshot(Snapshot s) {
    const auto previousWorkspace = m_snapshot.activeWorkspace;
    const auto previousWindow = m_snapshot.focusedId;
    const auto previousTrail = trailWindowId();
    m_snapshot = std::move(s);
    QVariantList workspaceRows, windowRows;
    for (const auto &w : m_snapshot.workspaces) workspaceRows.append(QVariantMap{
        {QStringLiteral("id"),w.id}, {QStringLiteral("name"),w.name}, {QStringLiteral("label"),w.label},
        {QStringLiteral("number"),w.number},
        {QStringLiteral("focused"),w.focused}, {QStringLiteral("urgent"),w.urgent},
        {QStringLiteral("visible"),w.visible}, {QStringLiteral("output"),w.output},
        {QStringLiteral("rect"),bounds(w.rect)}});
    for (const auto &w : m_snapshot.windows) windowRows.append(QVariantMap{
        {QStringLiteral("id"),w.id}, {QStringLiteral("xid"),w.xid}, {QStringLiteral("title"),w.title},
        {QStringLiteral("focused"),w.focused}, {QStringLiteral("app"),w.app},
        {QStringLiteral("appClass"),w.appClass}, {QStringLiteral("appInstance"),w.appInstance},
        {QStringLiteral("appId"),w.appId},
        {QStringLiteral("workspace"),caption(w.workspace,58)}, {QStringLiteral("workspaceName"),w.workspace},
        {QStringLiteral("rect"),bounds(w.rect)}});
    const auto *trail = findAnchor(m_snapshot,m_anchor);
    const bool lostTrail = m_anchor.valid() && !trail;
    if (lostTrail) {
        m_anchor = {};
        m_trailUnavailable = true;
        m_notification = QStringLiteral("Исходное окно больше недоступно.");
        saveTrail();
    }
    const bool hasTrail = trail && trail->id != m_snapshot.focusedId;
    const auto *current = byId(m_snapshot,m_snapshot.focusedId);
    const auto *subject = hasTrail ? trail : current;
    const auto task = subject ? subject->title : QStringLiteral("Нет активного окна");
    const auto status = QStringLiteral("i3 · подключено");
    const bool publish = !m_available || m_hasTrail != hasTrail || m_taskLabel != task || lostTrail ||
                         m_availability != status || m_workspaceRows != workspaceRows || m_windowRows != windowRows ||
                         previousWorkspace != activeWorkspace() || previousWindow != activeWindowId() ||
                         (hasTrail && previousTrail != trail->id);
    m_available = true;
    m_hasTrail = hasTrail;
    m_taskLabel = task;
    m_availability = status;
    m_workspaceRows = std::move(workspaceRows);
    m_windowRows = std::move(windowRows);
    if (publish) emit changed();
}

void FormaBridge::unavailable() {
    const auto status = QStringLiteral("Нет соединения с i3");
    const bool publish = m_available || m_hasTrail || !m_workspaceRows.isEmpty() ||
                         !m_windowRows.isEmpty() || m_availability != status;
    m_snapshot = {};
    m_available = false;
    m_hasTrail = false;
    m_workspaceRows.clear();
    m_windowRows.clear();
    m_availability = status;
    m_taskLabel = QStringLiteral("Нет активного окна");
    if (publish) emit changed();
}

bool FormaBridge::validId(const QString &id) {
    static const QRegularExpression digits(QStringLiteral("\\A[1-9][0-9]{0,18}\\z"));
    bool ok = false;
    const auto n = id.toLongLong(&ok);
    return ok && n > 0 && digits.match(id).hasMatch();
}

bool FormaBridge::safeWorkspace(const QString &name) {
    if (name.isEmpty() || name.size() > 256 || name.startsWith(QStringLiteral("__i3"))) return false;
    // We only send an exact, existing name. Reject control chars and command
    // punctuation rather than attempting to escape i3's statement grammar.
    for (const auto c : name) {
        if (!c.isPrint() && c.category() != QChar::Other_Format && !c.isHighSurrogate() && !c.isLowSurrogate())
            return false;
        if (QStringLiteral("\\\";,[]").contains(c)) return false;
    }
    return true;
}

const FormaBridge::Window *FormaBridge::byId(const Snapshot &s, const QString &id) {
    if (id.isEmpty()) return nullptr;
    for (const auto &w : s.windows) if (w.id == id) return &w;
    return nullptr;
}
const FormaBridge::Window *FormaBridge::findAnchor(const Snapshot &s,const Anchor &anchor) {
    if (!anchor.valid() || s.rootId != anchor.rootId) return nullptr;
    const auto *w = byId(s,anchor.id);
    return w && w->xid == anchor.xid ? w : nullptr;
}
FormaBridge::Anchor FormaBridge::identify(const Snapshot &s,const Window *w) {
    return w ? Anchor{s.rootId,w->id,w->xid} : Anchor{};
}

void FormaBridge::activateWorkspace(const QString &name) {
    if (!safeWorkspace(name)) { m_notification = QStringLiteral("Это имя рабочего стола не поддерживается."); emit changed(); return; }
    action(Action::Workspace,name);
}
void FormaBridge::activateWorkspaceNumber(int number) {
    if (number > 0) action(Action::WorkspaceNumber, QString::number(number));
}
void FormaBridge::activateWindow(const QString &id) {
    if (!validId(id)) { m_notification = QStringLiteral("Окно не найдено."); emit changed(); return; }
    action(Action::Window,id);
}
void FormaBridge::returnToTask() { action(Action::Return); }
void FormaBridge::dismiss() {
    if (m_anchorMode) cancelPendingAction();
    else quitPresentation();
}

void FormaBridge::quitPresentation() {
    cancelPendingAction();
    m_dismissed = true;
    m_eventRefresh.stop();
    m_reconnect.stop();
    m_events.abort();
    if (!m_mutation) emit dismissRequested();
}

void FormaBridge::cancelPendingAction() {
    const bool hadPending = m_pending.has_value();
    m_pending.reset();
    if (m_mutation && !m_dispatched) m_cancelCurrent = true;
    if (hadPending) emit changed();
}

void FormaBridge::togglePresentation() {
    if (!m_anchorMode && m_dismissed) {
        m_dismissed = false;
        queueRefresh();
    }
    emit launchToggleRequested();
}

void FormaBridge::action(Action type,const QString &value) {
    if (m_dismissed) return;
    if (m_refreshing || m_mutation) {
        // Serialize real changes. A workspace target replaces stale queued workspace
        // targets, while Return always applies to the specific confirmed trail.
        if (m_mutation && type != Action::Workspace && type != Action::WorkspaceNumber) return;
        m_pending.emplace(type,value);
        emit changed();
        return;
    }
    m_mutation = true;
    m_cancelCurrent = false;
    m_dispatched = false;
    m_notification.clear();
    emit changed();
    snapshot([this,type,value](bool ok,Snapshot s) {
        if (m_cancelCurrent) { endAction({}); return; }
        if (!ok) { unavailable(); endAction(QStringLiteral("i3 не ответил. Ничего не переключено.")); return; }
        applySnapshot(std::move(s));
        const auto *source = byId(m_snapshot,m_snapshot.focusedId);
        // A successful explicit transition remembers the immediately departed
        // task, never an older task from a prior leg of the route.
        auto candidate = identify(m_snapshot,source);
        const auto rootId = m_snapshot.rootId;
        const int targetNumber = type == Action::WorkspaceNumber ? value.toInt() : -1;
        QString targetId, targetXid, targetWorkspace, command;
        if (targetNumber > 0) {
            if (std::any_of(m_snapshot.workspaces.cbegin(), m_snapshot.workspaces.cend(),
                [targetNumber](const auto &space) { return space.focused && space.number == targetNumber; })) {
                endAction(QStringLiteral("Этот рабочий стол уже активен."));
                return;
            }
            command = QStringLiteral("workspace --no-auto-back-and-forth number ") + QString::number(targetNumber);
        } else if (type == Action::Workspace) {
            for (const auto &space : m_snapshot.workspaces) if (space.name == value) targetWorkspace = value;
            if (targetWorkspace.isEmpty()) { endAction(QStringLiteral("Рабочий стол больше недоступен.")); return; }
            if (targetWorkspace == m_snapshot.activeWorkspace) { endAction(QStringLiteral("Этот рабочий стол уже активен.")); return; }
            command = QStringLiteral("workspace --no-auto-back-and-forth \"") + targetWorkspace + QLatin1Char('"');
        } else {
            const auto *target = type == Action::Return ? findAnchor(m_snapshot,m_anchor) : byId(m_snapshot,value);
            if (!target || !validId(target->id)) {
                if (type == Action::Return) {
                    m_anchor = {};
                    m_trailUnavailable = true;
                    saveTrail();
                    applySnapshot(m_snapshot);
                }
                endAction(type == Action::Return ? QStringLiteral("Исходное окно больше недоступно.") : QStringLiteral("Окно больше недоступно."));
                return;
            }
            targetId = target->id; targetXid = target->xid;
            if (targetId == m_snapshot.focusedId && type == Action::Return) {
                m_anchor = {}; saveTrail(); applySnapshot(m_snapshot);
                endAction(QStringLiteral("Ты уже в исходном окне."));
                return;
            }
            if (targetId == m_snapshot.focusedId) candidate = m_anchor;
            command = QStringLiteral("[con_id=") + targetId + QStringLiteral("] focus");
        }
        m_dispatched = true;
        run(QStringLiteral("command"),command,[this,type,targetId,targetXid,targetWorkspace,targetNumber,rootId,candidate](const QJsonDocument &reply) {
            if (!reply.isNull() && !commandOK(reply)) {
                endAction(QStringLiteral("i3 не подтвердил переключение."));
                return;
            }
            // A transport timeout can happen after i3 acted. Check the real state
            // before settling the UI and never replay an uncertain command.
            snapshot([this,type,targetId,targetXid,targetWorkspace,targetNumber,rootId,candidate](bool refreshed,Snapshot updated) {
                if (!refreshed || updated.rootId != rootId) {
                    unavailable(); endAction(QStringLiteral("Не удалось проверить результат переключения.")); return;
                }
                const auto *seen = byId(updated,targetId);
                const bool arrived = targetNumber > 0 ? std::any_of(updated.workspaces.cbegin(), updated.workspaces.cend(),
                    [targetNumber](const auto &space) { return space.focused && space.number == targetNumber; }) : targetWorkspace.isEmpty()
                    ? seen && seen->xid == targetXid && updated.focusedId == targetId
                    : updated.activeWorkspace == targetWorkspace;
                if (arrived) {
                    m_anchor = candidate.id == updated.focusedId ? Anchor{} : candidate;
                    m_trailUnavailable = false;
                    auto *connection = x11Connection();
                    if (connection && m_overlayFocusWindow) {
                        const auto nativeInput = inputFocus(connection);
                        if (!targetId.isEmpty()) {
                            // i3 may be focusing the same container in its tree.
                            if (nativeInput == m_overlayFocusWindow)
                                focusMappedWindow(connection, static_cast<xcb_window_t>(targetXid.toUInt()));
                        } else if (nativeInput != m_overlayFocusWindow &&
                                   focusMappedWindow(connection, m_overlayFocusWindow)) {
                            // Keyboard interaction continues on the confirmed desk until
                            // Escape or the next explicit window selection.
                            m_previousInputWindow = nativeInput;
                            m_previousInputWorkspace = updated.activeWorkspace;
                        }
                    }
                    saveTrail();
                }
                applySnapshot(std::move(updated));
                if (!arrived) { endAction(QStringLiteral("Выбранное окно или стол больше не активны.")); return; }
                endAction(type == Action::Return ? QStringLiteral("Возврат к предыдущему делу.") :
                          targetId.isEmpty() ? QStringLiteral("Рабочий стол открыт.") :
                          QStringLiteral("Окно в фокусе."),type);
            });
        });
    });
}

void FormaBridge::endAction(const QString &feedback, std::optional<Action> success) {
    m_mutation = false;
    m_dispatched = false;
    m_cancelCurrent = false;
    m_notification = feedback;
    emit changed();
    if (success && !m_dismissed) {
        QString kind;
        switch (*success) {
        case Action::Workspace:
        case Action::WorkspaceNumber: kind = QStringLiteral("workspace"); break;
        case Action::Window: kind = QStringLiteral("window"); break;
        case Action::Return: kind = QStringLiteral("return"); break;
        }
        emit actionCommitted(kind, activeWorkspace(), activeWindowId());
        emit actionSucceeded();
    }
    if (m_dismissed) emit dismissRequested();
    else {
        advancePending();
        if (m_dirty) queueRefresh();
    }
}

void FormaBridge::advancePending() {
    if (!m_pending || m_mutation || m_refreshing || m_dismissed) return;
    const auto next = std::exchange(m_pending, std::nullopt);
    action(next->first, next->second);
}

QString FormaBridge::trailPath() const {
    if (m_socket.isEmpty()) return {};
    const QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    const QFileInfo dir(runtime);
    if (runtime.isEmpty() || !dir.isDir() || dir.isSymLink() || dir.ownerId() != getuid() ||
        dir.permission(QFileDevice::WriteGroup) || dir.permission(QFileDevice::WriteOther)) return {};
    const auto digest = QCryptographicHash::hash(m_socket.toUtf8(),QCryptographicHash::Sha256).toHex().left(20);
    return QDir(runtime).filePath(QStringLiteral("forma-i3-trail-")+QString::fromLatin1(digest)+QStringLiteral(".json"));
}
FormaBridge::Anchor FormaBridge::loadTrail() const {
    if (!m_persist) return {};
    const auto path = trailPath();
    if (path.isEmpty()) return {};
    const QFileInfo info(path);
    if (!info.isFile() || info.isSymLink() || info.ownerId() != getuid() || info.size() > 2048) return {};
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) return {};
    const auto object = QJsonDocument::fromJson(file.read(2048)).object();
    if (object.value(QStringLiteral("version")).toInt() != 1) return {};
    Anchor a{object.value(QStringLiteral("root")).toString(),object.value(QStringLiteral("container")).toString(),object.value(QStringLiteral("window")).toString()};
    return validId(a.rootId) && validId(a.id) && validId(a.xid) ? a : Anchor{};
}
void FormaBridge::saveTrail() const {
    if (!m_persist) return;
    const auto path = trailPath();
    if (path.isEmpty()) return;
    const QFileInfo info(path);
    if (info.isSymLink() || (info.exists() && (!info.isFile() || info.ownerId()!=getuid()))) return;
    if (!m_anchor.valid()) {
        if (loadTrail().valid()) QFile::remove(path);
        return;
    }
    QSaveFile file(path);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly)) return;
    if (!file.setPermissions(QFileDevice::ReadOwner|QFileDevice::WriteOwner)) { file.cancelWriting(); return; }
    const QJsonObject data{{QStringLiteral("version"),1},{QStringLiteral("root"),m_anchor.rootId},
      {QStringLiteral("container"),m_anchor.id},{QStringLiteral("window"),m_anchor.xid}};
    if (const auto payload = QJsonDocument(data).toJson(QJsonDocument::Compact); file.write(payload) == payload.size()) (void)file.commit();
}
