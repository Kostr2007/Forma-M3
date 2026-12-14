#pragma once

#include <QJsonDocument>
#include <QObject>
#include <QRect>
#include <QString>
#include <QVariantMap>
#include <functional>

class FormaBridge;

class LayoutController final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap options READ options NOTIFY changed)
    Q_PROPERTY(QString selected READ selected NOTIFY changed)
    Q_PROPERTY(QString applied READ applied NOTIFY changed)
    Q_PROPERTY(QString feedback READ feedback NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)

public:
    explicit LayoutController(FormaBridge *bridge);

    QVariantMap options() const;
    QString selected() const { return m_selected; }
    QString applied() const;
    QString feedback() const { return m_feedback; }
    bool busy() const { return m_busy; }

    Q_INVOKABLE void inspect();
    Q_INVOKABLE void preview(const QString &mode);
    Q_INVOKABLE void apply();
    Q_INVOKABLE void cancel();

signals:
    void changed();
    void committed(const QString &mode);

private:
    struct Target {
        qint64 root = 0, output = 0, workspace = 0, window = 0, xid = 0;
        qint64 parent = 0, left = 0, right = 0;
        QRect outputBounds, workspaceBounds, pairBounds;
        double share = 0.0, seam = 0.0;
        bool floating = false, fullscreen = false, blockedFullscreen = false, visibleSeam = false;
        QString error;
    };

    static Target snapshot(const QJsonDocument &tree);
    static QString unavailable(const Target &target, const QString &mode);
    static bool sameWindow(const Target &first, const Target &second);
    static bool samePair(const Target &first, const Target &second);
    static bool matches(const Target &target, const QString &mode);
    static QString command(const Target &target, const QString &mode);
    void query(quint64 revision, std::function<void(Target)> ready);
    void finish(Target target, const QString &feedback, const QString &committedMode = {});

    FormaBridge *m_bridge;
    Target m_target;
    QString m_selected, m_feedback;
    quint64 m_revision = 0;
    bool m_busy = false, m_dispatched = false;
};
