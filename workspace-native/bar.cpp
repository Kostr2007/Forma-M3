#include <QCoreApplication>
#include "bar.hpp"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDateTime>
#include <QColor>
#include <QFileInfo>
#include <QJsonArray>
#include <QStorageInfo>
#include <QUrl>
#include <pwd.h>
#include <QProcessEnvironment>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QProcess>
#include <QStandardPaths>
#include <csignal>
#include <sys/prctl.h>
#include <unistd.h>

using namespace Qt::StringLiterals;
namespace {
constexpr auto notifications = "org.freedesktop.Notifications";
constexpr auto notificationPath = "/org/freedesktop/Notifications";
constexpr auto dunst = "org.dunstproject.cmd0";
}

BarState::BarState(QObject *parent) : QObject(parent) {
    QString initial = qEnvironmentVariable("FORMA_USER_INITIAL");
    if (initial.isEmpty()) {
        if (const auto *user = getpwuid(getuid())) initial = QString::fromLocal8Bit(user->pw_gecos).section(u',',0,0).trimmed();
    }
    if (initial.isEmpty()) initial = qEnvironmentVariable("USER",u"?"_s);
    m_data[u"initial"_s] = initial.left(1).toUpper();
    m_clock.setSingleShot(true);
    m_clock.setTimerType(Qt::PreciseTimer);
    connect(&m_clock, &QTimer::timeout, this, &BarState::updateClock);
    m_launcherRelease.setSingleShot(true);
    m_launcherRelease.setTimerType(Qt::PreciseTimer);
    connect(&m_launcherRelease, &QTimer::timeout, this, [this] {
        if (!m_launcher && m_launcherAttached) { m_launcherAttached = false; emit launcherChanged(); }
    });
}

BarState::~BarState() {
    for (auto *feed : m_feeds) {
        const auto pid = feed->processId();
        if (pid > 0) kill(-pid, SIGTERM);
    }
    for (auto *feed : m_feeds)
        if (feed->state() != QProcess::NotRunning && !feed->waitForFinished(80)) feed->kill();
}

void BarState::start() {
    if (m_started) return;
    m_started = true;
    updateClock();
    listen(u"config"_s, u"m3"_s, {u"follow"_s, u"bar"_s});
    for (const auto &key : {u"audio"_s, u"network"_s, u"keyboard"_s})
        listen(key, u"m3-eww"_s, {key});
    listen(u"media"_s, u"playerctl"_s, {u"--follow"_s, u"metadata"_s, u"--format"_s, u"{{status}}\t{{title}}\t{{artist}}\t{{mpris:artUrl}}\t{{playerName}}"_s});

    auto bus = QDBusConnection::sessionBus();
    // The global notification daemon emits changes for pause and queue sizes.
    bus.connect(QString::fromLatin1(notifications), QString::fromLatin1(notificationPath),
        u"org.freedesktop.DBus.Properties"_s, u"PropertiesChanged"_s,
        this, SLOT(onNotificationProperties(QString,QVariantMap,QStringList)));
    auto *watcher = new QDBusServiceWatcher(QString::fromLatin1(notifications), bus,
        QDBusServiceWatcher::WatchForOwnerChange, this);
    connect(watcher, &QDBusServiceWatcher::serviceOwnerChanged, this, [this] { readNotifications(); });
    readNotifications();
}

void BarState::listen(const QString &key, const QString &program, const QStringList &arguments) {
    const auto path = QStandardPaths::findExecutable(program);
    const auto shell = QStandardPaths::findExecutable(u"bash"_s);
    if (path.isEmpty() || shell.isEmpty()) return;
    auto *feed = new QProcess(this);
    m_feeds.append(feed);
    QProcess::UnixProcessParameters process;
    process.flags = QProcess::UnixProcessFlag::CreateNewSession;
    feed->setUnixProcessParameters(process);
    // The existing providers can run pipelines. Stop the entire group after a crash,
    // while leaving applications launched separately through GIO alive.
    const auto parentPid = getpid();
    feed->setChildProcessModifier([parentPid] {
        if (prctl(PR_SET_PDEATHSIG, SIGTERM) < 0 || getppid() != parentPid) _exit(125);
    });
    feed->setStandardErrorFile(QProcess::nullDevice());
    connect(feed, &QProcess::readyReadStandardOutput, this, [this, feed, key] {
        while (feed->canReadLine()) {
            const auto line = feed->readLine().trimmed();
            if (line.size() > 32768) continue;
            if (key == u"keyboard") {
                if (line.size() > 0 && line.size() <= 8) update(key, QString::fromUtf8(line));
                continue;
            }
            if (key == u"media") {
                const auto fields = QString::fromUtf8(line).split(u'\t');
                const auto title = fields.value(1).left(96);
                update(key, QVariantMap{{u"active"_s, !title.isEmpty()}, {u"title"_s, title},
                    {u"artist"_s, fields.value(2).left(96)}, {u"player"_s,fields.value(4).left(40)},
                    {u"art"_s, QUrl(fields.value(3)).isLocalFile() ? fields.value(3) : QString()},
                    {u"playing"_s, fields.value(0) == u"Playing"}});
                continue;
            }
            const auto document = QJsonDocument::fromJson(line);
            if (document.isObject()) update(key, document.object().toVariantMap());
        }
        if (feed->bytesAvailable() > 32768) feed->readAllStandardOutput();
    });
    const QString guard = u"trap 'trap - TERM; kill -TERM 0' TERM; \"$@\" & wait"_s;
    feed->start(shell, QStringList{u"-c"_s, guard, u"forma-status"_s, path} + arguments, QIODevice::ReadOnly);
}

void BarState::update(const QString &key, const QVariant &value) {
    if (m_data.value(key) == value) return;
    if (!value.isValid()) m_data.remove(key);
    else m_data.insert(key, value);
    // Detached commands only register intent. Require a changed provider state.
    bool confirmed = false;
    m_expected.removeIf([&](const Expected &e) {
        if (e.expires < QDateTime::currentMSecsSinceEpoch()) return true;
        if (key != e.source) return false;
        const auto next = value.toMap().value(e.field);
        if (!next.isValid() || next.toBool() == e.initial) return false;
        confirmed = true;
        return true;
    });
    if (confirmed) emit switchConfirmed();
    if (key == u"config") updateClock();
    emit changed();
}

void BarState::updateClock() {
    const auto now = QDateTime::currentDateTime();
    const auto time = now.time();
    const bool seconds = m_data.value(u"config"_s).toMap().value(u"seconds"_s).toBool();
    m_time = time.toString(seconds ? u"HH:mm:ss"_s : u"HH:mm"_s);
    m_date = QLocale(QLocale::Russian).toString(now.date(), u"ddd, d MMM"_s);
    emit clockChanged();
    m_clock.start((seconds ? 1000 : 60000 - time.second() * 1000) - time.msec() + 8);
}

void BarState::readNotifications() {
    auto message = QDBusMessage::createMethodCall(QString::fromLatin1(notifications), QString::fromLatin1(notificationPath),
        u"org.freedesktop.DBus.Properties"_s, u"GetAll"_s);
    message.setArguments({QString::fromLatin1(dunst)});
    auto *reply = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message, 1000), this);
    connect(reply, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *done) {
        const QDBusPendingReply<QVariantMap> result = *done;
        done->deleteLater();
        update(u"notifications"_s, result.isError() ? QVariantMap{} : result.value());
    });
}

void BarState::onNotificationProperties(const QString &interface, const QVariantMap &values, const QStringList &invalidated) {
    if (interface != QString::fromLatin1(dunst)) return;
    if (!invalidated.isEmpty()) { readNotifications(); return; }
    auto state = m_data.value(u"notifications"_s).toMap();
    for (auto it = values.cbegin(); it != values.cend(); ++it) state.insert(it.key(), it.value());
    update(u"notifications"_s, state);
}

void BarState::refreshToggles() {
    if (m_toggles) return;
    const auto path = QStandardPaths::findExecutable(u"m3-eww"_s);
    if (path.isEmpty()) return;
    auto *poll = new QProcess(this);
    m_toggles = poll;
    poll->setStandardErrorFile(QProcess::nullDevice());
    const auto dispose = [this, poll] { if (m_toggles == poll) m_toggles = nullptr; poll->deleteLater(); };
    QObject::connect(poll, &QProcess::finished, this, [this,poll,dispose](int code) {
        const auto json = QJsonDocument::fromJson(poll->readAllStandardOutput().left(16384));
        if (code == 0 && json.isObject()) update(u"toggles"_s,json.object().toVariantMap());
        dispose();
    });
    QObject::connect(poll, &QProcess::errorOccurred, this, [dispose](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) dispose();
    });
    QTimer::singleShot(1600, poll, [poll] { if (poll->state() != QProcess::NotRunning) poll->kill(); });
    poll->start(path, {u"toggles"_s}, QIODevice::ReadOnly);
}
// A fallback opened before the bar started may still own Eww's full-screen closer.
void BarState::closeLegacyPopup() {
    const auto path = QStandardPaths::findExecutable(u"m3-popup"_s);
    if (path.isEmpty()) return;
    QProcess cmd;
    auto env = QProcessEnvironment::systemEnvironment();
    env.insert(u"FORMA_CLOSE_EWW_ONLY"_s,u"1"_s);
    cmd.setProcessEnvironment(env);
    cmd.setProgram(path);
    cmd.setArguments({u"close"_s});
    cmd.setStandardOutputFile(QProcess::nullDevice());
    cmd.setStandardErrorFile(QProcess::nullDevice());
    cmd.startDetached();
}

// Read the same small JSON contracts as control-center.yuck, only while visible.
// Don't accumulate polls when a provider or GPU query stalls.
void BarState::pollCenter(int tab) {
    if (tab < 0 || tab > 3) {
        m_centerTab = -1;
        update(u"notif-history"_s, QVariant{});
        return;
    }
    const bool opening = m_centerTab < 0;
    m_centerTab = tab;
    const auto request = [this](const QString &key) {
        if (m_polls.contains(key)) return;
        const bool theme = key == u"theme";
        const auto path = QStandardPaths::findExecutable(theme ? u"m3-theme"_s : u"m3-eww"_s);
        if (path.isEmpty()) return;
        m_polls.insert(key);
        auto *poll = new QProcess(this);
        poll->setStandardErrorFile(QProcess::nullDevice());
        const auto done = [this, poll, key] { m_polls.remove(key); poll->deleteLater(); };
        connect(poll, &QProcess::errorOccurred, this, [done](QProcess::ProcessError e) {
            if (e == QProcess::FailedToStart) done();
        });
        connect(poll, &QProcess::finished, this, [this, key, poll, done](int code) {
            done();
            if (m_centerTab < 0 || (key == u"notif-history" && m_centerTab != 3)) return;
            const auto bytes = poll->readAllStandardOutput();
            const auto doc = QJsonDocument::fromJson(bytes.left(262144));
            QVariant value;
            if (code == 0) {
                if (key == u"media-pos") value = qBound(0,bytes.trimmed().toInt(),100);
                else if (doc.isObject()) value = doc.object().toVariantMap();
                else if (doc.isArray()) value = doc.array().toVariantList();
            }
            update(key,value);
        });
        QTimer::singleShot(1900, poll, [poll] { if (poll->state() != QProcess::NotRunning) poll->kill(); });
        poll->start(path, {theme ? u"state"_s : key}, QIODevice::ReadOnly);
    };
    if (opening || tab == 0) request(u"sys"_s);
    if (tab == 1) request(u"media-pos"_s);
    if (tab == 2) request(u"theme"_s);
    if (tab == 3) request(u"notif-history"_s);
    else update(u"notif-history"_s, QVariant{});
    if (tab != 0) return;
    if (opening) {
        m_cpuAll = 0;
        QTimer::singleShot(210, this, [this] {
            if (m_centerTab == 0) pollCenter(0);
        });
    }
    refreshToggles();
    QVariantMap stats;
    QFile cpu(u"/proc/stat"_s);
    if (cpu.open(QIODevice::ReadOnly)) {
        const auto row = cpu.readLine().simplified().split(' ');
        qint64 all = 0;
        for (int i=1; i<=8; ++i) all += row.value(i).toLongLong();
        const qint64 idle = row.value(4).toLongLong() + row.value(5).toLongLong();
        if (m_cpuAll && all > m_cpuAll)
            stats[u"cpu"_s] = qBound(0, qRound(100.0*(1.-double(idle-m_cpuIdle)/(all-m_cpuAll))), 100);
        else stats[u"cpu"_s] = m_data.value(u"loads"_s).toMap().value(u"cpu"_s);
        m_cpuAll = all;
        m_cpuIdle = idle;
    }
    QFile mem(u"/proc/meminfo"_s);
    if (mem.open(QIODevice::ReadOnly)) {
        qint64 total = 0, available = -1;
        for (const auto &line : mem.readAll().split('\n')) {
            if (line.startsWith("MemTotal:")) total = line.simplified().split(' ').value(1).toLongLong();
            if (line.startsWith("MemAvailable:")) available = line.simplified().split(' ').value(1).toLongLong();
        }
        if (total && available >= 0) stats[u"ram"_s] = qRound(100.*(total-available)/total);
    }
    QStorageInfo disk(u"/"_s);
    if (disk.bytesTotal()>0) stats[u"disk"_s] = qRound(100.*(disk.bytesTotal()-disk.bytesFree())/disk.bytesTotal());
    update(u"loads"_s,stats);
}

bool BarState::history(int id, bool remove) {
    if (id <= 0) return false;
    const auto path = QStandardPaths::findExecutable(u"dunstctl"_s);
    return !path.isEmpty() && QProcess::startDetached(path, {
        remove ? u"history-rm"_s : u"history-pop"_s, QString::number(id)});
}


bool BarState::launcher(bool keyboard, bool reduced, int x, int screen, const QString &surface, bool attached, int capWidth) {
    if (m_launcher) { m_launcher->setProperty("cancelled",true); m_launcher->terminate(); return true; }
    const QColor fill(surface);
    const auto dockBinary = qEnvironmentVariable("FORMA_DOCK_ROFI");
    const bool custom = !keyboard && attached && fill.isValid() && QFileInfo(dockBinary).isExecutable();
    const bool reports = custom || (keyboard && QFileInfo(dockBinary).isExecutable());
    const auto path = reports ? dockBinary : QStandardPaths::findExecutable(u"rofi"_s);
    if (path.isEmpty()) return false;
    m_launcherRelease.stop();
    const bool joined = !keyboard && attached && fill.isValid();
    if (!joined && m_launcherAttached) { m_launcherAttached = false; emit launcherChanged(); }
    // Meet the dock directly. No texture, secondary window or disconnected strip.
    const auto y = keyboard ? u"20%"_s : joined ? u"48px"_s : u"68px"_s;
    const auto place = keyboard ? u"north"_s : u"northwest"_s;
    const auto paper = fill.isValid() ? fill.name(QColor::HexRgb) : u"@surface-container"_s;
    auto theme = u"* { panel-color: %7; } window { location: %1; anchor: %1; x-offset: %2px; y-offset: %3; "_s
        u"width: %4px; background-color: @panel-color; border-radius: 22px; transparency: \"real\"; "_s
        u"open-animation: \"%5\"; open-animation-spring: \"spatial-fast\"; open-animation-scale: %6; } "_s
        u"mainbox { background-color: @panel-color; }\n"_s;
    theme = theme.arg(place).arg(keyboard ? 0 : qBound(0,x,96)).arg(y).arg(keyboard ? 720 : 580)
        .arg(reduced ? u"none"_s : u"expand"_s, keyboard ? u"0.88"_s : u"0.98"_s).arg(paper);
    // Reveal fully contrasted rows under the moving clip, without a second alpha ramp.
    // Both launch paths use the same selection and search anatomy. Leave the
    // dock cutout, mapping handshake and compositor clip to native Rofi.
    theme += u"mainbox { padding: 18px; spacing: 14px; }\n"
             u"inputbar { padding: 10px 15px; spacing: 12px; border: 0; border-radius: 32px 32px 12px 32px; background-color: @secondary-container; }\n"
             u"entry { placeholder: \"Найти приложение\"; text-color: @on-secondary-container; placeholder-color: @on-secondary-container; }\n"
             u"textbox-search { text-color: @on-secondary-container; }\n"
             u"num-filtered-rows { padding: 2px 10px; border-radius: 20px; background-color: @primary; text-color: @on-primary; }\n"
             u"listview { columns: 3; lines: 4; spacing: 7px; selection-indicator: true; selection-indicator-stretch: true; selection-indicator-spring: \"320 0.65\"; }\n"
             u"element { orientation: vertical; spacing: 6px; padding: 10px 5px; border-radius: 24px; background-color: @surface-container-high; }\n"
             u"element-icon { size: 52px; shape: \"squircle\"; shape-color: @surface-container-highest; icon-scale: 0.64;\n shape-spring: \"270 0.58\"; }\n"
             u"element-icon selected { shape: \"cookie-9\"; shape-color: @primary; shape-rotation: 35; icon-scale: 0.78; }\n"
             u"element-text { color-animation: false; horizontal-align: 0.5; vertical-align: 0.5; }\n"
             u"element selected.normal { border-radius: 38px 38px 12px 38px; background-color: @secondary-container; }\n"
             u"element-text selected.normal { text-color: @on-surface; }\n"_s;
    theme += reduced ? u"listview { entrance-animation: false; }\n"_s : u"listview { entrance-animation: true; }\n"_s;
    if (joined && !custom)
        theme += u" window { border: 0; border-radius: 0 22px 22px 22px; } "
            u"mainbox { border: 0; border-radius: 0 22px 22px 22px; } "_s;
    if (custom) {
        const auto shape = u"\nwindow { padding: 21px 0px 0px 0px; border: 0; border-radius: 0; "_s
               + u"background-color: transparent; forma-anchor-fill: %1; forma-anchor-width: %2; open-animation: \"none\"; }\n"_s;
        theme += shape.arg(paper).arg(qBound(34,capWidth,104));
        theme += u"mainbox { background-color: transparent; border: 0; border-radius: 0; }"_s;
    }
    // Keep media overrides on their own lines. A following inline selector
    // can otherwise reinstate launcher.rasi's 14% offset at 850 px.
    theme += QStringLiteral("\n@media (max-width: 650px) { window { width: 90%; } listview { columns: 2; lines: 4; } element-icon { size: 42px; } }\n"
                            "@media (max-height: 960px) { window { y-offset: %1; } }\n"
                            "@media (max-height: 700px) { window { y-offset: %1; } listview { lines: 3; } }\n").arg(y);
    QStringList args{u"-show-icons"_s, u"-application-fallback-icon"_s, QCoreApplication::applicationDirPath()+u"/../share/icons/hicolor/scalable/apps/forma-workspace-panel.svg"_s, u"-show"_s, u"drun"_s, u"-theme"_s, u"launcher"_s, u"-theme-str"_s, theme};
    if (!keyboard && screen >= 0) args << u"-monitor"_s << QString::number(screen);
    if (reduced) args << u"-no-animations"_s;
    auto *process = new QProcess(this);
    m_launcher = process;
    process->setStandardOutputFile(QProcess::nullDevice());
    if (!reports) process->setStandardErrorFile(QProcess::nullDevice());
    else {
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert(u"FORMA_REPORT_MAP"_s,reduced ? u"still"_s : u"motion"_s);
        env.remove(u"FORMA_DOCK_ROFI_MODE"_s);
        if (custom) env.insert(u"FORMA_DOCK_ROFI_MODE"_s, reduced ? u"still"_s : u"motion"_s);
        process->setProcessEnvironment(env);
        process->setReadChannel(QProcess::StandardError);
        QObject::connect(process, &QProcess::readyReadStandardError, this, [this,process,custom] {
            while (process->canReadLine()) {
                const auto row = process->readLine();
                if (row.isEmpty()) break;
                if (row.trimmed() == "FORMA_DOCK_MAPPED" && m_launcher == process &&
                    !process->property("cancelled").toBool() && !process->property("reported").toBool()) {
                    process->setProperty("reported",true);
                    if (custom && !m_launcherAttached) {
                        m_launcherAttached = true;
                        emit launcherChanged();
                    }
                    emit launcherMapped();
                }
            }

        });
    }
    const auto ended = [this, process, custom, reduced] {
        if (m_launcher != process) return;
        m_launcher = nullptr;
        // The compositor keeps painting the exiting Rofi pixmap for 140 ms.
        // Leave the cap in its joined state until the last cropped frame is gone.
        if (custom && !reduced && m_launcherAttached) m_launcherRelease.start(155);
        else if (m_launcherAttached) { m_launcherAttached = false; emit launcherChanged(); }
        process->deleteLater();
    };
    QObject::connect(process, &QProcess::started, this, [this, joined, custom] {
        if (!custom && m_launcherAttached != joined) { m_launcherAttached = joined; emit launcherChanged(); }
    });
    QObject::connect(process, &QProcess::finished, this, ended);
    QObject::connect(process, &QProcess::errorOccurred, this, [ended](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) ended();
    });
    process->start(path, args, QIODevice::ReadOnly);
    return true;
}
bool BarState::volume(int percent, bool microphone) {
    const auto path = QStandardPaths::findExecutable(u"wpctl"_s);
    return !path.isEmpty() && QProcess::startDetached(path, {u"set-volume"_s, u"-l"_s, u"1.0"_s,
        microphone ? u"@DEFAULT_AUDIO_SOURCE@"_s : u"@DEFAULT_AUDIO_SINK@"_s, QString::number(qBound(0,percent,100)) + u"%"_s});
}
bool BarState::action(const QString &name) {
    static const QHash<QString, QStringList> commands = {
        {u"system"_s, {u"m3-settings"_s}},
        {u"capture"_s, {u"m3-screenshot"_s, u"area"_s}},
        {u"lock"_s, {u"m3-lock"_s}},
        {u"power"_s, {u"m3-power"_s}},
        {u"wifi"_s, {u"m3-toggle"_s, u"wifi"_s}},
        {u"network-page"_s, {u"m3-settings"_s, u"--page"_s, u"network"_s}},
        {u"bluetooth-page"_s, {u"m3-settings"_s, u"--page"_s, u"bluetooth"_s}},
        {u"display-page"_s, {u"m3-settings"_s, u"--page"_s, u"display"_s}},
        {u"windows-page"_s, {u"m3-settings"_s, u"--page"_s, u"windows"_s}},
        {u"wallpaper"_s, {u"m3-wallpicker"_s}},
        {u"random"_s, {u"m3-theme"_s, u"random"_s}},
        {u"clear-history"_s, {u"dunstctl"_s, u"history-clear"_s}},
        {u"bluetooth"_s, {u"m3-toggle"_s, u"bt"_s}},
        {u"autotiling"_s, {u"m3-toggle"_s, u"autotiling"_s}},
        {u"night"_s, {u"m3-toggle"_s, u"night"_s}},
        {u"caffeine"_s, {u"m3-toggle"_s, u"caffeine"_s}},
        {u"mic"_s, {u"m3-toggle"_s, u"mic"_s}},
        {u"theme-toggle"_s, {u"m3"_s, u"theme"_s, u"mode"_s, u"toggle"_s}},
        {u"calendar"_s, {u"m3-popup"_s, u"calendar"_s}},
        {u"controls"_s, {u"m3-popup"_s, u"control-center"_s}},
        {u"network-settings"_s, {u"nm-connection-editor"_s}},
        {u"sound-mixer"_s, {u"pavucontrol"_s}},
        {u"sound-down"_s, {u"wpctl"_s, u"set-volume"_s, u"@DEFAULT_AUDIO_SINK@"_s, u"5%-"_s}},
        {u"sound-up"_s, {u"wpctl"_s, u"set-volume"_s, u"-l"_s, u"1.0"_s, u"@DEFAULT_AUDIO_SINK@"_s, u"5%+"_s}},
        {u"sound-mute"_s, {u"wpctl"_s, u"set-mute"_s, u"@DEFAULT_AUDIO_SINK@"_s, u"toggle"_s}},
        {u"notifications-pause"_s, {u"dunstctl"_s, u"set-paused"_s, u"toggle"_s}},
        {u"notifications-last"_s, {u"dunstctl"_s, u"history-pop"_s}},
        {u"close-popups"_s, {u"m3-popup"_s, u"close"_s}},
        {u"appearance"_s, {u"m3-settings"_s, u"--page"_s, u"appearance"_s}},
        {u"sound-settings"_s, {u"m3-settings"_s, u"--page"_s, u"sound"_s}},
        {u"input-settings"_s, {u"m3-settings"_s, u"--page"_s, u"input"_s}},
        {u"volume-up"_s, {u"m3-osd"_s, u"up"_s}},
        {u"volume-down"_s, {u"m3-osd"_s, u"down"_s}},
        {u"keyboard-next"_s, {u"xkb-switch"_s, u"-n"_s}},
        {u"play-pause"_s, {u"playerctl"_s, u"play-pause"_s}},
        {u"previous"_s, {u"playerctl"_s, u"previous"_s}},
        {u"next"_s, {u"playerctl"_s, u"next"_s}}
    };
    static const QStringList schemes = {u"tonal-spot"_s, u"vibrant"_s, u"expressive"_s,
        u"fidelity"_s, u"content"_s, u"rainbow"_s, u"fruit-salad"_s, u"monochrome"_s, u"neutral"_s};
    auto command = commands.value(name);
    if (schemes.contains(name)) {
        if (name == m_data.value(u"theme"_s).toMap().value(u"scheme"_s)) return false;
        command = {u"m3-theme"_s,u"scheme"_s,name};
    }
    if (command.isEmpty()) return false;
    const auto path = QStandardPaths::findExecutable(command.front());
    if (name == u"close-popups") { closeLegacyPopup(); return !path.isEmpty(); }
    const bool dispatched = !path.isEmpty() && QProcess::startDetached(path, command.mid(1));
    if (dispatched && (command.front() == u"m3-toggle" || name == u"theme-toggle"))
        QTimer::singleShot(400, this, &BarState::refreshToggles);
    if (dispatched) {
        QString source, field;
        if (name == u"mic" || name == u"sound-mute") {
            source = u"audio"_s;
            field = name == u"mic" ? u"micmuted"_s : u"muted"_s;
        } else if (name == u"notifications-pause") {
            source = u"notifications"_s;
            field = u"paused"_s;
        } else if (command.front() == u"m3-toggle" || name == u"theme-toggle") {
            source = u"toggles"_s;
            field = name == u"theme-toggle" ? u"dark"_s : command.value(1);
        }
        const auto initial = m_data.value(source).toMap().value(field);
        if (initial.isValid()) {
            m_expected.removeIf([&](const Expected &e){ return e.source == source && e.field == field; });
            m_expected.append({source, field, initial.toBool(), QDateTime::currentMSecsSinceEpoch()+1500});
        }
    }
    return dispatched;
}
