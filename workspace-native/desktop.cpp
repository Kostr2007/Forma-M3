#include <gio/gdesktopappinfo.h>
#include "desktop.hpp"
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QTime>
#include <algorithm>

namespace {
using namespace Qt::StringLiterals;
constexpr auto NetworkName = "org.freedesktop.NetworkManager";
constexpr auto NetworkPath = "/org/freedesktop/NetworkManager";
constexpr auto Properties = "org.freedesktop.DBus.Properties";

QString string(const char *s) { return QString::fromUtf8(s ? s : ""); }
QString folded(const QString &s) { return s.normalized(QString::NormalizationForm_KC).toCaseFolded(); }
QString palettePath() {
    return QDir(QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)).filePath(u"m3/colors.json"_s);
}

QVariantList applications(const QString &query) {
    struct Match { int rank; QVariantMap row; };
    QList<Match> matches;
    QHash<QString, int> startupClasses;
    const auto terms = folded(query).simplified().split(u' ', Qt::SkipEmptyParts);
    GList *entries = g_app_info_get_all();
    for (const GList *entry = entries; entry; entry = entry->next) {
        auto *app = G_APP_INFO(entry->data);
        if (!G_IS_DESKTOP_APP_INFO(app) || !g_app_info_should_show(app)) continue;
        auto *desktop = G_DESKTOP_APP_INFO(app);
        const auto id = string(g_app_info_get_id(app));
        const auto name = string(g_app_info_get_display_name(app));
        const auto description = string(g_app_info_get_description(app));
        const auto startupClass = string(g_desktop_app_info_get_startup_wm_class(desktop));
        char *tryExec = g_desktop_app_info_get_string(desktop, "TryExec");
        const bool available = !tryExec || !QStandardPaths::findExecutable(string(tryExec)).isEmpty();
        g_free(tryExec);
        const auto title = folded(name);
        if (!available || id.isEmpty() || name.isEmpty()) continue;
        if (!startupClass.isEmpty()) ++startupClasses[folded(startupClass)];
        QString qualified = folded(name + u' ' + id + u' ' + description + u' ' + startupClass);
        const char * const *keywords = g_desktop_app_info_get_keywords(desktop);
        for (auto k = keywords; k && *k; ++k) qualified += u' ' + folded(string(*k));
        if (!std::all_of(terms.cbegin(), terms.cend(), [&](const QString &term) { return qualified.contains(term); })) continue;
        const int rank = terms.isEmpty() ? 0 : title.startsWith(terms.front()) ? 0 : title.contains(terms.front()) ? 1 : 2;
        matches.append({rank, {{u"id"_s, id}, {u"name"_s, name}, {u"description"_s, description}, {u"className"_s, startupClass}}});
    }
    g_list_free_full(entries, g_object_unref);
    std::sort(matches.begin(), matches.end(), [](const Match &a, const Match &b) {
        if (a.rank != b.rank) return a.rank < b.rank;
        const int alphabetical = QString::localeAwareCompare(a.row.value(u"name"_s).toString(), b.row.value(u"name"_s).toString());
        return alphabetical ? alphabetical < 0 : a.row.value(u"id"_s).toString() < b.row.value(u"id"_s).toString();
    });
    QVariantList result;
    const auto count = std::min<qsizetype>(matches.size(), 36);
    result.reserve(count);
    for (qsizetype i = 0; i < count; ++i) {
        auto &row = matches[i].row;
        row.insert(u"uniqueClass"_s, startupClasses.value(folded(row.value(u"className"_s).toString())) == 1);
        result.append(std::move(row));
    }
    return result;
}

QDBusMessage call(const QString &service, const QString &path, const QString &interface, const QString &method, const QVariantList &args = {}) {
    auto message = QDBusMessage::createMethodCall(service, path, interface, method);
    message.setArguments(args);
    return message;
}
}

DesktopTools::DesktopTools(bool networkControl, bool powerControl, QObject *parent, bool showClock)
    : QObject(parent), m_settings(u"Forma"_s, u"Desktop"_s), m_networkControl(networkControl), m_powerControl(powerControl) {
    m_searchPool.setMaxThreadCount(1);
    readPalette();
    connect(&m_paletteWatcher, &QFileSystemWatcher::directoryChanged, this, [this] { readPalette(); });
    if (showClock) {
        m_clock.setSingleShot(true);
        connect(&m_clock, &QTimer::timeout, this, &DesktopTools::updateClock);
        updateClock();
    }
}

DesktopTools::~DesktopTools() { m_searchPool.waitForDone(); }

void DesktopTools::updateClock() {
    const auto now = QTime::currentTime();
    const auto next = now.toString(u"HH:mm"_s);
    if (next != m_clockTime) { m_clockTime = next; emit clockChanged(); }
    m_clock.start(60005 - 1000 * now.second() - now.msec());
}

void DesktopTools::readPalette() {
    const auto path = palettePath();
    const auto directory = QFileInfo(path).absolutePath();
    if (QDir(directory).exists() && !m_paletteWatcher.directories().contains(directory)) m_paletteWatcher.addPath(directory);
    QFile source(path);
    if (!source.open(QIODevice::ReadOnly) || source.size() > 262144) return;
    const auto json = QJsonDocument::fromJson(source.readAll()).object();
    const auto next = json.value(u"colors"_s).toObject().toVariantMap();
    if (next != m_palette) { m_palette = next; emit preferencesChanged(); }
}

bool DesktopTools::dark() const { return m_settings.value(u"dark"_s, m_palette.value(u"mode"_s).toString() == u"dark").toBool(); }
bool DesktopTools::reduced() const { return m_settings.value(u"reduced"_s, false).toBool(); }
bool DesktopTools::sound() const { return m_settings.value(u"sound"_s, false).toBool(); }
int DesktopTools::volume() const { return qBound(0, m_settings.value(u"volume"_s, 32).toInt(), 100); }
QString DesktopTools::tone() const { return m_settings.value(u"tone"_s, u"system"_s).toString(); }

void DesktopTools::search(const QString &query) {
    m_searchQuery = query.left(128);
    ++m_revision;
    m_pending = true;
    emit catalogChanged();
    if (m_searchRunning) return;
    runSearch();
}

void DesktopTools::runSearch() {
    m_searchRunning = true;
    m_searchPool.start([this, revision = m_revision, value = m_searchQuery] {
        auto rows = applications(value);
        QMetaObject::invokeMethod(this, [this, revision, rows = std::move(rows)]() mutable {
            m_searchRunning = false;
            if (revision != m_revision) { runSearch(); return; }
            m_results = std::move(rows);
            m_pending = false;
            emit catalogChanged();
        }, Qt::QueuedConnection);
    });
}

bool DesktopTools::launch(const QString &id, int revision) {
    if (m_pending || revision != m_revision || !std::any_of(m_results.cbegin(), m_results.cend(), [&](const QVariant &row) {
        return row.toMap().value(u"id"_s) == id;
    })) return false;

    auto *app = g_desktop_app_info_new(id.toUtf8().constData());
    if (!app) { status(u"Приложение исчезло из каталога."_s); return false; }
    GError *error = nullptr;
    const bool ok = g_app_info_launch(G_APP_INFO(app), nullptr, nullptr, &error);
    g_object_unref(app);
    if (error) g_error_free(error);
    status(ok ? QString() : u"Запустить приложение не удалось."_s);
    if (ok && sound()) m_seam.play(u"launch"_s,volume());
    return ok;
}

void DesktopTools::setting(const QString &key, const QVariant &value) {
    if (key == u"tone") {
        const QStringList tones = {u"system"_s, u"leaf"_s, u"iris"_s, u"clay"_s};
        if (!tones.contains(value.toString())) return;
    } else if (key == u"volume") {
        if (value.toInt() < 0 || value.toInt() > 100) return;
    } else if (key != u"dark" && key != u"reduced" && key != u"sound") {
        return;
    }
    if ((key == u"tone" && tone() == value.toString()) ||
        (key == u"volume" && volume() == value.toInt()) ||
        (key == u"reduced" && reduced() == value.toBool()) ||
        (key == u"sound" && sound() == value.toBool()) ||
        (key == u"dark" && dark() == value.toBool())) return;
    m_settings.setValue(key, value);
    m_settings.sync();
    if (m_settings.status() != QSettings::NoError) { status(u"Сохранить параметры Forma не удалось."_s); return; }
    if (!sound() || !volume()) m_seam.silence();
    emit preferencesChanged();
    if (key == u"tone") playCommit();
    else if (key != u"volume") playSwitch();
}

void DesktopTools::status(QString value) {
    if (m_feedback == value) return;
    m_feedback = std::move(value);
    emit feedbackChanged();
}
void DesktopTools::clearFeedback() { status({}); }

void DesktopTools::readWifi() {
    if (m_wifiReadInFlight) return;
    m_wifiReadInFlight = true;
    auto bus = QDBusConnection::systemBus();
    auto message = call(string(NetworkName), string(NetworkPath), string(Properties), u"GetAll"_s, {string(NetworkName)});
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(message, 1500), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *finished) {
        QDBusPendingReply<QVariantMap> reply = *finished;
        finished->deleteLater();
        m_wifiReadInFlight = false;
        const auto values = reply.isError() ? QVariantMap{} : reply.value();
        m_wifi = values.value(u"WirelessEnabled"_s).toBool();
        m_wifiSupported = values.value(u"WirelessHardwareEnabled"_s).toBool();
        emit wifiChanged();
    });
}

void DesktopTools::setWifi(bool enabled) {
    if (!wifiAvailable() || m_wifiBusy || enabled == m_wifi) return;
    m_wifiBusy = true;
    emit wifiChanged();
    auto bus = QDBusConnection::systemBus();
    auto set = call(string(NetworkName), string(NetworkPath), string(Properties), u"Set"_s,
                    {string(NetworkName), u"WirelessEnabled"_s, QVariant::fromValue(QDBusVariant(enabled))});
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(set, 3000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, enabled](QDBusPendingCallWatcher *finished) {
        const auto reply = finished->reply();
        finished->deleteLater();
        auto bus = QDBusConnection::systemBus();
        auto get = call(string(NetworkName), string(NetworkPath), string(Properties), u"Get"_s,
                        {string(NetworkName), u"WirelessEnabled"_s});
        auto *read = new QDBusPendingCallWatcher(bus.asyncCall(get, 1500), this);
        connect(read, &QDBusPendingCallWatcher::finished, this, [this, enabled, sent = reply.type() != QDBusMessage::ErrorMessage](QDBusPendingCallWatcher *done) {
            QDBusPendingReply<QDBusVariant> reply = *done;
            done->deleteLater();
            m_wifiBusy = false;
            if (!reply.isError()) m_wifi = reply.value().variant().toBool();
            const bool confirmed = sent && !reply.isError() && m_wifi == enabled;
            status(confirmed ? QString() : u"NetworkManager не подтвердил изменение Wi-Fi."_s);
            emit wifiChanged();
            if (confirmed) playSwitch();
        });
    });
}

void DesktopTools::commitPower(const QString &action) {
    if (m_powerBusy) return;
    const QMap<QString, QString> methods = {{u"suspend"_s, u"Suspend"_s}, {u"restart"_s, u"Reboot"_s},
        {u"off"_s, u"PowerOff"_s}, {u"signout"_s, u"TerminateSession"_s}};
    if (!methods.contains(action)) return;
    if (simulatesPower()) { emit powerAccepted(action); if (sound()) m_seam.play(u"confirm"_s,volume()); return; }
    const auto session = qEnvironmentVariable("XDG_SESSION_ID");
    if (action == u"signout" && session.isEmpty()) { status(u"Не удалось определить текущий сеанс."_s); return; }
    const auto args = action == u"signout" ? QVariantList{session} : QVariantList{false};
    auto message = call(u"org.freedesktop.login1"_s, u"/org/freedesktop/login1"_s, u"org.freedesktop.login1.Manager"_s, methods.value(action), args);
    m_powerBusy = true;
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(message, 4000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, action](QDBusPendingCallWatcher *done) {
        const auto reply = done->reply();
        done->deleteLater();
        m_powerBusy = false;
        if (reply.type() == QDBusMessage::ErrorMessage) { status(u"Система отклонила действие."_s); return; }
        emit powerAccepted(action);
        if (sound()) m_seam.play(u"confirm"_s,volume());
    });
}

void DesktopTools::playLauncher() {
    if (sound() && volume()) m_seam.play(u"launch"_s,volume());
}

void DesktopTools::playCommit() {
    if (sound()) m_seam.play(u"contact"_s,volume());
}

void DesktopTools::playSwitch() {
    if (sound()) m_seam.play(u"switch"_s,volume());
}

void DesktopTools::playPanel(bool opening) {
    if (sound() && volume()) m_seam.play(opening ? u"open"_s : u"close"_s, volume());
}

void DesktopTools::playLevel(bool tick, int channel) {
    if (!sound() || !volume()) return;
    if (tick && m_detent.isValid() && m_detent.elapsed() < 110) return;
    m_detent.start();
    m_seam.play(channel == 2 ? (tick ? u"uiTick"_s : u"uiEnd"_s) : channel == 1 ? (tick ? u"micTick"_s : u"micEnd"_s) : tick ? u"tick"_s : u"settle"_s,volume());
}

void DesktopTools::playSnap() {
    if (sound()) m_seam.play(u"snap"_s,volume());
}

void DesktopTools::playSpace(int travel) {
    if (!sound() || !volume()) return;
    QString cue = u"space"_s;
    // Opt-in until the distance steps have passed a human listening test.
    if (qEnvironmentVariableIntValue("FORMA_SPACE_DISTANCE")==1 && travel) {
        cue = qAbs(travel)==1 ? u"near"_s : travel>0 ? u"far"_s : u"back"_s;
    }
    m_seam.play(cue,volume(),true);
}
