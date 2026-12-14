#include "bridge.hpp"
#include "bar.hpp"
#include "desktop.hpp"
#include "layout.hpp"
#include <QCommandLineOption>
#include <QCommandLineParser>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QLockFile>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <memory>
#include <string_view>
#include <poll.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#ifndef FORMA_MAIN_QML
#define FORMA_MAIN_QML "qrc:/Workspace.qml"
#endif

namespace {
const QStringList supportedComponents = {
    QStringLiteral("workspaces"), QStringLiteral("shelf"), QStringLiteral("quickSettings"),
    QStringLiteral("layouts"), QStringLiteral("overview"), QStringLiteral("power"), QStringLiteral("calendar"),
    QStringLiteral("network"), QStringLiteral("sound"), QStringLiteral("notifications"), QStringLiteral("controls"), QStringLiteral("rofiKeyboard")
};

QString localEndpoint() {
    const auto runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (runtime.isEmpty()) return {};

    QByteArray scope = qgetenv("DISPLAY");
    if (scope.isEmpty()) scope = qgetenv("WAYLAND_DISPLAY");
    else {
        const auto screen = scope.lastIndexOf('.');
        if (screen > scope.lastIndexOf(':')) scope.truncate(screen);
    }
    const auto digest = QCryptographicHash::hash(scope, QCryptographicHash::Sha256).toHex().left(24);
    return QDir(runtime).filePath(QStringLiteral("forma-panel-") + QString::fromLatin1(digest));
}

bool notifyInstance(const QString &endpoint, const QByteArray &request) {
    sockaddr_un address{};
    const auto path = QFile::encodeName(endpoint);
    if (path.isEmpty() || path.size() >= sizeof(address.sun_path)) return false;
    address.sun_family = AF_UNIX;
    std::memcpy(address.sun_path, path.constData(), path.size());
    // The launcher needs neither an X connection nor a Qt event loop for a warm request.
    const int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
    if (fd < 0) return false;
    const bool sent = connect(fd, reinterpret_cast<const sockaddr *>(&address), sizeof(address)) == 0 &&
        send(fd, request.constData(), request.size(), MSG_NOSIGNAL) == request.size();
    // A reduced component set can explicitly decline controls. A delayed ACK
    // must not open a second panel after the first request was delivered.
    bool declined = false;
    if (sent && request == "show controls\n") {
        pollfd reply{fd,POLLIN,0};
        char flag = 0;
        if (poll(&reply,1,140)>0 && recv(fd,&flag,1,MSG_DONTWAIT)==1) declined = flag == '0';
    }
    close(fd);
    return sent && !declined;
}

void receiveInstanceRequests(QLocalServer &server, FormaBridge &bridge, QGuiApplication &app) {
    QObject::connect(&server, &QLocalServer::newConnection, &app, [&] {
        while (auto *socket = server.nextPendingConnection()) {
            socket->setReadBufferSize(48);
            QObject::connect(socket, &QLocalSocket::disconnected, socket, &QObject::deleteLater);
            const auto receive = [&bridge, socket] {
                if (!socket->canReadLine()) return;
                const auto message = socket->readLine();
                if (message == "show controls\n")
                    socket->write(bridge.componentEnabled(QStringLiteral("controls")) ? "1" : "0",1);
                socket->disconnectFromServer();
                if (message == "toggle\n") bridge.togglePresentation();
                else if (message == "quit\n") bridge.quitPresentation();
                else if (message == "dismiss-controls\n") emit bridge.launchPageRequested(QStringLiteral("dismiss-controls"));
                else if (message.startsWith("show ")) {
                    const auto page = QString::fromUtf8(message.mid(5).trimmed());
                    if (page == QStringLiteral("rofiKeyboard") || bridge.componentEnabled(page)) emit bridge.launchPageRequested(page);
                }
            };
            QObject::connect(socket, &QLocalSocket::readyRead, socket, receive);
            QTimer::singleShot(1000, socket, &QLocalSocket::disconnectFromServer);
            receive();
        }
    });
}
}

int main(int argc, char **argv) {
    const bool profiling = qEnvironmentVariableIsSet("FORMA_TRACE_STARTUP");
    const auto stamp = [profiling](const char *name) {
        if (!profiling) return;
        const auto nanos = std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now().time_since_epoch()).count();
        std::fprintf(stderr, "FORMA_STARTUP %s %lld\n", name, static_cast<long long>(nanos));
    };
    stamp("main");
    QCoreApplication::setApplicationName(QStringLiteral("forma-workspace-panel"));
    QCoreApplication::setApplicationVersion(QStringLiteral("0.2"));
    bool probe = false;
    for (int i=1;i<argc;++i) {
        const std::string_view flag(argv[i]);
        if (flag == "--") break;
        if (flag == "--probe") probe = true;
        if (flag == "--reduced-motion") qputenv("FORMA_REDUCE_MOTION","1");
    }
    if (probe) {
        // Read-only: no QGuiApplication, QML, visible window or persisted trace.
        QCoreApplication app(argc,argv);
        FormaBridge bridge(nullptr,false);
        QObject::connect(&bridge,&FormaBridge::bootstrapReady,&app,[&]{
            const QJsonObject data{{"connected",bridge.available()},
                                   {"workspaces",int(bridge.workspaceRows().size())},
                                   {"windows",int(bridge.windowRows().size())},
                                   {"error",bridge.available()?QString():QStringLiteral("Cannot query i3 IPC")}};
            const auto compact = QJsonDocument(data).toJson(QJsonDocument::Compact);
            std::puts(compact.constData());
            app.exit(bridge.available()?0:1);
        });
        QTimer::singleShot(0,&bridge,&FormaBridge::refresh);
        return app.exec();
    }

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Forma · панель рабочих столов i3"));
    const auto help = parser.addHelpOption();
    const auto version = parser.addVersionOption();
    const QCommandLineOption qml(QStringLiteral("qml"),QStringLiteral("Локальная точка входа QML"),QStringLiteral("path"));
    const QCommandLineOption motion(QStringLiteral("reduced-motion"),QStringLiteral("Открыть без пространственных анимаций"));
    const QCommandLineOption anchor(QStringLiteral("anchor"),QStringLiteral("Показать отдельную кнопку Forma"));
    const QCommandLineOption components(QStringLiteral("components"), QStringLiteral("Включить компоненты из списка через запятую"),
                                       QStringLiteral("list"), QStringLiteral("workspaces"));
    const QCommandLineOption standalone(QStringLiteral("standalone"), QStringLiteral("Открыть независимый экземпляр"));
    const QCommandLineOption quit(QStringLiteral("quit"), QStringLiteral("Закрыть соответствующий экземпляр Forma"));
    const QCommandLineOption resident(QStringLiteral("resident"), QStringLiteral("Запустить якорь сессии из диспетчера служб"));
    const QCommandLineOption bar(QStringLiteral("bar"), QStringLiteral("Зарезервировать верхнюю панель отдельной сессии i3"));
    const QCommandLineOption show(QStringLiteral("show"), QStringLiteral("Открыть указанную поверхность"), QStringLiteral("page"));
    const QCommandLineOption network(QStringLiteral("allow-network-control"), QStringLiteral("Разрешить управление Wi-Fi через NetworkManager"));
    const QCommandLineOption power(QStringLiteral("allow-power-actions"), QStringLiteral("Разрешить подтверждённые действия питания через logind"));
    parser.addOption(qml);
    parser.addOption(motion);
    parser.addOption(anchor);
    parser.addOption(components);
    parser.addOption(standalone);
    const QCommandLineOption dismissControls(QStringLiteral("dismiss-controls"),QStringLiteral("Закрыть Центр управления"));
    parser.addOption(dismissControls);
    parser.addOption(quit);
    parser.addOption(resident);
    parser.addOption(bar);
    parser.addOption(show);
    parser.addOption(network);
    parser.addOption(power);
    QStringList arguments;
    for (int i = 0; i < argc; ++i) arguments.append(QString::fromLocal8Bit(argv[i]));
    if (parser.parse(arguments) && !parser.isSet(help) && !parser.isSet(version) &&
        !parser.isSet(standalone) && !parser.isSet(qml) && !parser.isSet(resident) && !parser.isSet(bar)) {
        const auto endpoint = localEndpoint();
        if (parser.isSet(dismissControls)) return notifyInstance(endpoint, "dismiss-controls\n") ? 0 : 5;
        if (parser.isSet(quit)) { (void)notifyInstance(endpoint, "quit\n"); return 0; }
        const auto names = parser.value(components).split(QLatin1Char(','));
        const auto page = parser.value(show);
        if (std::all_of(names.cbegin(), names.cend(), [](const QString &name) { return supportedComponents.contains(name.trimmed()); }) &&
            (!parser.isSet(show) || supportedComponents.contains(page)) &&
            notifyInstance(endpoint, parser.isSet(show) ? "show " + page.toUtf8() + '\n' : "toggle\n")) return 0;
    }

    // Hotkey and m3-popup must fall through to Eww when the resident is absent.
    if (!parser.isSet(standalone) && !parser.isSet(bar) && !parser.isSet(resident) &&
        !parser.isSet(qml) && parser.value(show) == QStringLiteral("controls")) return 5;
    QGuiApplication app(argc,argv);
    stamp("qt_ready");
    app.setDesktopFileName(QStringLiteral("forma-workspace-panel"));
    app.setQuitOnLastWindowClosed(false);
    QQuickStyle::setStyle(QStringLiteral("Basic"));
    parser.process(app);
    const auto requestedPage = parser.value(show);
    if (parser.isSet(show) && !supportedComponents.contains(requestedPage)) return 2;

    auto selected = parser.value(components).split(QLatin1Char(','));
    for (auto &name : selected) {
        name = name.trimmed();
        if (!supportedComponents.contains(name)) {
            std::fprintf(stderr, "forma-workspace-panel: неизвестный компонент: %s\n", qPrintable(name));
            return 2;
        }
    }
    selected.removeDuplicates();
    selected.sort(Qt::CaseSensitive);
    QUrl url(QString::fromUtf8(FORMA_MAIN_QML));
    if (parser.isSet(qml)) url = QUrl::fromLocalFile(parser.value(qml));

    if (requestedPage == QStringLiteral("rofiKeyboard")) return 5; // No resident: the shortcut can use its original fallback.
    const bool barMode = parser.isSet(bar);
    FormaBridge bridge(nullptr, true, parser.isSet(anchor) || parser.isSet(resident) || barMode, selected, barMode);
    const auto endpoint = parser.isSet(standalone) || parser.isSet(qml)
        ? QString() : localEndpoint();
    std::unique_ptr<QLockFile> lock;
    QLocalServer server;
    if (parser.isSet(quit)) {
        if (endpoint.isEmpty()) return 2;
        (void) notifyInstance(endpoint, "quit\n");
        return 0;
    }
    if (!endpoint.isEmpty()) {
        const bool startOnly = parser.isSet(resident) || barMode;
        const auto request = startOnly ? QByteArray("ping\n") :
            parser.isSet(show) ? "show " + requestedPage.toUtf8() + '\n' : QByteArray("toggle\n");
        if (notifyInstance(endpoint, request)) return startOnly ? 1 : 0;
        lock = std::make_unique<QLockFile>(endpoint + QStringLiteral(".lock"));
        lock->setStaleLockTime(0);
        if (!lock->tryLock()) {
            if (notifyInstance(endpoint, request)) return startOnly ? 1 : 0;
            std::fputs("forma-workspace-panel: экземпляр запускается или завершается.\n", stderr);
            return 1;
        }
        QLocalServer::removeServer(endpoint);
        server.setSocketOptions(QLocalServer::UserAccessOption);
        if (!server.listen(endpoint)) {
            std::fputs("forma-workspace-panel: не удалось открыть локальный канал.\n", stderr);
            return 1;
        }
        receiveInstanceRequests(server, bridge, app);
    }

    LayoutController layoutController(&bridge);
    DesktopTools desktop(parser.isSet(network) && !parser.isSet(qml), parser.isSet(power) && !parser.isSet(qml) && (barMode ? parser.isSet(resident) : true),
                         nullptr, !barMode && selected.contains(QStringLiteral("quickSettings")));
    QObject::connect(&bridge,&FormaBridge::workspaceFocused,&desktop,&DesktopTools::playSpace);
    QObject::connect(&layoutController,&LayoutController::committed,&desktop,&DesktopTools::playSnap);
    BarState barState;
    QObject::connect(&barState,&BarState::launcherMapped,&desktop,&DesktopTools::playLauncher);
    QObject::connect(&barState,&BarState::switchConfirmed,&desktop,&DesktopTools::playSwitch);
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("bridge"), &bridge);
    engine.rootContext()->setContextProperty(QStringLiteral("layoutController"), &layoutController);
    engine.rootContext()->setContextProperty(QStringLiteral("desktop"), &desktop);
    engine.rootContext()->setContextProperty(QStringLiteral("barState"), &barState);
    engine.rootContext()->setContextProperty(QStringLiteral("initialPage"), requestedPage);
    QObject::connect(&bridge,&FormaBridge::dismissRequested,&app,&QCoreApplication::quit,Qt::QueuedConnection);
    if (profiling) QObject::connect(&bridge, &FormaBridge::bootstrapReady, &app, [stamp] { stamp("ipc_ready"); });
    stamp("qml_begin");
    engine.load(url);
    stamp("qml_ready");
    if (engine.rootObjects().isEmpty()) return 2;
    if (profiling) {
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
            QObject::connect(window, &QQuickWindow::frameSwapped, &app, [stamp] { stamp("first_frame"); }, Qt::SingleShotConnection);
    }
    if (barMode) QObject::connect(&bridge, &FormaBridge::bootstrapReady, &barState, &BarState::start);
    QTimer::singleShot(0, &bridge, &FormaBridge::refresh);
    return app.exec();
}
