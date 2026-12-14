#pragma once

#include <QObject>
#include <QFileSystemWatcher>
#include <QSettings>
#include <QThreadPool>
#include <QTimer>
#include <QVariantMap>

#include "sound.hpp"

class DesktopTools final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList results READ results NOTIFY catalogChanged)
    Q_PROPERTY(bool pending READ pending NOTIFY catalogChanged)
    Q_PROPERTY(int revision READ revision NOTIFY catalogChanged)
    Q_PROPERTY(QVariantMap palette READ palette NOTIFY preferencesChanged)
    Q_PROPERTY(bool dark READ dark NOTIFY preferencesChanged)
    Q_PROPERTY(bool reduced READ reduced NOTIFY preferencesChanged)
    Q_PROPERTY(bool sound READ sound NOTIFY preferencesChanged)
    Q_PROPERTY(int volume READ volume NOTIFY preferencesChanged)
    Q_PROPERTY(QString tone READ tone NOTIFY preferencesChanged)
    Q_PROPERTY(bool wifi READ wifi NOTIFY wifiChanged)
    Q_PROPERTY(bool wifiAvailable READ wifiAvailable NOTIFY wifiChanged)
    Q_PROPERTY(bool wifiBusy READ wifiBusy NOTIFY wifiChanged)
    Q_PROPERTY(bool simulatesPower READ simulatesPower CONSTANT)
    Q_PROPERTY(QString feedback READ feedback NOTIFY feedbackChanged)
    Q_PROPERTY(QString clockTime READ clockTime NOTIFY clockChanged)
public:
    explicit DesktopTools(bool networkControl, bool powerControl, QObject *parent = nullptr, bool showClock = false);
    ~DesktopTools() override;
    QVariantList results() const { return m_results; }
    bool pending() const { return m_pending; }
    int revision() const { return m_revision; }
    QVariantMap palette() const { return m_palette; }
    bool dark() const;
    bool reduced() const;
    bool sound() const;
    int volume() const;
    QString tone() const;
    bool wifi() const { return m_wifi; }
    bool wifiAvailable() const { return m_networkControl && m_wifiSupported; }
    bool wifiBusy() const { return m_wifiBusy; }
    bool simulatesPower() const { return !m_powerControl; }
    QString feedback() const { return m_feedback; }
    QString clockTime() const { return m_clockTime; }

    Q_INVOKABLE void search(const QString &query);
    Q_INVOKABLE bool launch(const QString &id, int revision);
    Q_INVOKABLE void setting(const QString &key, const QVariant &value);
    Q_INVOKABLE void readWifi();
    Q_INVOKABLE void setWifi(bool enabled);
    Q_INVOKABLE void commitPower(const QString &action);
    void playCommit();
    void playLauncher();
    void playSwitch();
    Q_INVOKABLE void playLevel(bool tick, int channel);
    Q_INVOKABLE void playPanel(bool opening);
    void playSpace(int travel);
    void playSnap();
    Q_INVOKABLE void clearFeedback();

signals:
    void catalogChanged();
    void preferencesChanged();
    void wifiChanged();
    void feedbackChanged();
    void clockChanged();
    void powerAccepted(const QString &action);

private:
    void status(QString value);
    void readPalette();
    void runSearch();
    void updateClock();
    QSettings m_settings;
    QFileSystemWatcher m_paletteWatcher;
    QVariantMap m_palette;
    QVariantList m_results;
    QThreadPool m_searchPool;
    QTimer m_clock;
    QString m_clockTime;
    QString m_feedback;
    QString m_searchQuery;
    int m_revision = 0;
    bool m_pending = false;
    bool m_searchRunning = false;
    bool m_wifi = false, m_wifiSupported = false, m_wifiBusy = false, m_powerBusy = false;
    bool m_wifiReadInFlight = false;
    const bool m_networkControl, m_powerControl;
    QElapsedTimer m_detent;
    SeamPlayer m_seam;
};
