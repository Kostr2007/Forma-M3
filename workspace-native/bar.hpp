#pragma once

#include <QObject>
#include <QTimer>
#include <QSet>
#include <QVariantMap>

class QProcess;

class BarState final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap data READ data NOTIFY changed)
    Q_PROPERTY(bool launcherAttached READ launcherAttached NOTIFY launcherChanged)
    Q_PROPERTY(QString time READ time NOTIFY clockChanged)
    Q_PROPERTY(QString date READ date NOTIFY clockChanged)
public:
    explicit BarState(QObject *parent = nullptr);
    ~BarState() override;
    QVariantMap data() const { return m_data; }
    QString time() const { return m_time; }
    QString date() const { return m_date; }
    void start();
    bool launcherAttached() const { return m_launcherAttached; }
    Q_INVOKABLE bool launcher(bool keyboard, bool reduced, int x, int screen, const QString &surface, bool attached, int capWidth);
    Q_INVOKABLE void refreshToggles();
    Q_INVOKABLE void pollCenter(int tab);
    Q_INVOKABLE void closeLegacyPopup();
    Q_INVOKABLE bool history(int id, bool remove);
    Q_INVOKABLE bool volume(int percent, bool microphone = false);
    Q_INVOKABLE bool action(const QString &name);

signals:
    void changed();
    void switchConfirmed();
    void launcherChanged();
    void launcherMapped();
    void clockChanged();

private slots:
    void onNotificationProperties(const QString &interface, const QVariantMap &values, const QStringList &invalidated);

private:
    void listen(const QString &key, const QString &program, const QStringList &arguments);
    void update(const QString &key, const QVariant &value);
    void readNotifications();
    void updateClock();
    struct Expected { QString source, field; bool initial; qint64 expires; };
    QList<Expected> m_expected;
    QVariantMap m_data;
    QList<QProcess *> m_feeds;
    QSet<QString> m_polls;
    int m_centerTab = -1;
    qint64 m_cpuAll = 0, m_cpuIdle = 0;
    QTimer m_clock;
    QTimer m_launcherRelease;
    QString m_time, m_date;
    QProcess *m_toggles = nullptr;
    QProcess *m_launcher = nullptr;
    bool m_launcherAttached = false;
    bool m_started = false;
};
