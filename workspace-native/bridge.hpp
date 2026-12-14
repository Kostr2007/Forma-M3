#pragma once

#include <QObject>
#include <QLocalSocket>
#include <QRect>
#include <QStringList>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QJsonDocument>
#include <QVector>
#include <QWindow>
#include <functional>
#include <optional>
#include <utility>

class FormaBridge final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList workspaceRows READ workspaceRows NOTIFY changed)
    Q_PROPERTY(QVariantList windowRows READ windowRows NOTIFY changed)
    Q_PROPERTY(QString taskLabel READ taskLabel NOTIFY changed)
    Q_PROPERTY(QString availability READ availability NOTIFY changed)
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool hasTrail READ hasTrail NOTIFY changed)
    Q_PROPERTY(bool trailUnavailable READ trailUnavailable NOTIFY changed)
    Q_PROPERTY(QString trailWindowId READ trailWindowId NOTIFY changed)
    Q_PROPERTY(QString activeWorkspace READ activeWorkspace NOTIFY changed)
    Q_PROPERTY(QString activeWindowId READ activeWindowId NOTIFY changed)
    Q_PROPERTY(bool anchorMode READ anchorMode CONSTANT)
    Q_PROPERTY(bool barMode READ barMode CONSTANT)
    Q_PROPERTY(QStringList components READ components CONSTANT)
    Q_PROPERTY(bool reduceMotion READ reduceMotion CONSTANT)
    Q_PROPERTY(QString notifyLabel READ notifyLabel NOTIFY changed)
public:
    explicit FormaBridge(QObject *parent = nullptr, bool persistence = true,
                         bool anchorMode = false, QStringList components = {QStringLiteral("workspaces")}, bool barMode = false);
    ~FormaBridge() override;
    QVariantList workspaceRows() const { return m_workspaceRows; }
    QVariantList windowRows() const { return m_windowRows; }
    QString taskLabel() const { return m_taskLabel; }
    QString availability() const { return m_availability; }
    bool available() const { return m_available; }
    bool busy() const { return m_mutation || m_pending.has_value(); }
    bool hasTrail() const { return m_hasTrail; }
    bool trailUnavailable() const { return m_trailUnavailable; }
    QString trailWindowId() const { return m_hasTrail ? m_anchor.id : QString(); }
    QString activeWorkspace() const { return m_snapshot.activeWorkspace; }
    QString activeWindowId() const { return m_snapshot.focusedId; }
    bool anchorMode() const { return m_anchorMode; }
    bool barMode() const { return m_barMode; }
    QStringList components() const { return m_components; }
    bool reduceMotion() const { return m_reduceMotion; }
    QString notifyLabel() const { return m_notification; }

    Q_INVOKABLE void activateWorkspace(const QString &name);
    Q_INVOKABLE void activateWorkspaceNumber(int number);
    Q_INVOKABLE void activateWindow(const QString &id);
    Q_INVOKABLE void returnToTask();
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void dismiss();
    Q_INVOKABLE void cancelPendingAction();
    Q_INVOKABLE bool componentEnabled(const QString &name) const { return m_components.contains(name); }
    Q_INVOKABLE void prepareOverlay(QWindow *window);
    Q_INVOKABLE bool prepareDock(QWindow *window);
    Q_INVOKABLE void acquireOverlayFocus(QWindow *window);
    Q_INVOKABLE void releaseOverlayFocus(QWindow *window, bool restore);
    Q_INVOKABLE bool setOverlayInputRegion(QWindow *window, int x, int y, int width, int height);
    Q_INVOKABLE bool setOverlayInputRegions(QWindow *window, const QVariantList &rectangles);
    Q_INVOKABLE bool hasX11Compositor(QWindow *window) const;
    Q_INVOKABLE bool setOverlayPaintRegion(QWindow *window, const QVariantList &rectangles);
    void togglePresentation();
    void quitPresentation();

signals:
    void changed();
    void bootstrapReady();
    void actionSucceeded();
    void workspaceFocused(int travel);
    void actionCommitted(const QString &kind, const QString &workspace, const QString &windowId);
    void dismissRequested();
    void launchToggleRequested();
    void launchPageRequested(const QString &page);

private:
    friend class LayoutController;
    struct Window {
        QString id, xid, title, app, workspace;
        QString appClass, appInstance, appId;
        QRect rect;
        bool focused = false;
    };
    struct Space {
        QString id, name, label, output;
        QRect rect;
        bool focused = false, urgent = false, visible = false;
        int number = -1;
    };
    struct Snapshot {
        QString rootId, activeWorkspace, focusedId;
        QVector<Space> workspaces;
        QVector<Window> windows;
    };
    struct Anchor {
        QString rootId, id, xid;
        bool valid() const { return !rootId.isEmpty() && !id.isEmpty() && !xid.isEmpty(); }
    };
    enum class Action { Workspace, WorkspaceNumber, Window, Return };
    using Reply = std::function<void(QJsonDocument)>;
    using SnapshotReply = std::function<void(bool, Snapshot)>;

    void run(const QString &type, const QString &payload, Reply callback);
    void snapshot(SnapshotReply ready);
    void discoverSocket(std::function<void()> ready);
    void applySnapshot(Snapshot s);
    void unavailable();
    void finishBootstrap();
    void watchEvents();
    void workspaceEvent(const QJsonObject &event);
    QString m_audibleWorkspace;
    void queueRefresh();
    void scheduleReconnect();
    void action(Action type, const QString &value = {});
    void endAction(const QString &feedback, std::optional<Action> success = std::nullopt);
    void advancePending();
    void restoreOverlayFocus();
    void saveTrail() const;
    Anchor loadTrail() const;
    QString trailPath() const;
    static const Window *byId(const Snapshot &s, const QString &id);
    static const Window *findAnchor(const Snapshot &s, const Anchor &anchor);
    static Anchor identify(const Snapshot &s, const Window *w);
    static bool validId(const QString &id);
    static bool safeWorkspace(const QString &name);

    Snapshot m_snapshot;
    Anchor m_anchor;
    QVariantList m_workspaceRows, m_windowRows;
    QString m_taskLabel = QStringLiteral("Нет активного окна");
    QString m_availability = QStringLiteral("Подключаемся к i3…");
    QString m_notification;
    QString m_program, m_socket;
    bool m_socketResolved = false;
    std::optional<std::pair<Action,QString>> m_pending;
    bool m_reduceMotion = false, m_available = false, m_hasTrail = false, m_trailUnavailable = false;
    bool m_refreshing = false, m_mutation = false, m_bootstrapped = false;
    bool m_dispatched = false, m_cancelCurrent = false, m_dismissed = false;
    const bool m_anchorMode;
    const bool m_barMode;
    const QStringList m_components;
    const bool m_persist;
    quint32 m_overlayFocusWindow = 0, m_previousInputWindow = 0;
    QString m_previousInputWorkspace;
    QLocalSocket m_events;
    QTimer m_eventRefresh, m_reconnect;
    bool m_dirty = false;
};
