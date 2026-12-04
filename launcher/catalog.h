#pragma once

#include <QObject>
#include <QStringList>
#include <QThreadPool>
#include <QVariantList>
#include <memory>

class Catalog final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList results READ results NOTIFY resultsChanged FINAL)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged FINAL)
    Q_PROPERTY(bool pending READ pending NOTIFY pendingChanged FINAL)

public:
    explicit Catalog(QString fixtureDir, QObject *parent = nullptr);
    ~Catalog() override;
    QVariantList results() const { return m_results; }
    bool ready() const { return m_ready; }
    bool pending() const { return m_pending; }

    Q_INVOKABLE void search(QString query);

signals:
    void resultsChanged();
    void readyChanged();
    void pendingChanged();

private:
    struct Entry {
        QString id, name, comment, icon;
        QStringList categories;
        QString foldedName, foldedText;
    };
    using Entries = QList<Entry>;

    static std::shared_ptr<const Entries> scan(const QString &fixtureDir, const QStringList &locales);
    static QVariantList match(const Entries &entries, const QString &query);
    void queueSearch();

    QThreadPool m_pool;
    std::shared_ptr<const Entries> m_entries;
    QVariantList m_results;
    QString m_query;
    quint64 m_revision = 0;
    bool m_searchRunning = false;
    bool m_ready = false;
    bool m_pending = true;
};
