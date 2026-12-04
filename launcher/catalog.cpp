#include "catalog.h"

#include <QCollator>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QLocale>
#include <QMetaObject>
#include <QRegularExpression>
#include <QStringDecoder>
#include <QThread>
#include <QVariantMap>
#include <algorithm>
#include <array>
#include <utility>

namespace {

constexpr qsizetype maxFileBytes = 64 * 1024;
constexpr qsizetype maxEntries = 256;
constexpr qsizetype maxQueryChars = 256;

QString folded(QString s) {
    return s.normalized(QString::NormalizationForm_KC).toCaseFolded()
        .replace(QChar(0x0451), QChar(0x0435)).simplified(); // ё, е
}

QString unescape(QStringView s) {
    QString text;
    text.reserve(s.length());
    for (qsizetype i = 0; i < s.length(); ++i) {
        const auto c = s[i];
        if (c == u'\\' && i + 1 < s.length()) {
            switch (s[i + 1].unicode()) {
            case 's': text += u' '; ++i; continue;
            case 'n': text += u'\n'; ++i; continue;
            case 't': text += u'\t'; ++i; continue;
            case 'r': text += u'\r'; ++i; continue;
            case '\\': text += u'\\'; ++i; continue;
            default: break;
            }
        }
        text += c;
    }
    return text;
}

QStringList localeCandidates() {
    QStringList out;
    for (QString tag : QLocale().uiLanguages()) {
        tag.replace(u'-', u'_');
        const auto separator = tag.indexOf(u'_');
        if (separator > 0) {
            out.push_back(tag);
            const auto last = tag.lastIndexOf(u'_');
            if (last > separator)
                out.push_back(tag.left(separator) + tag.sliced(last));
            out.push_back(tag.left(separator));
        } else {
            out.push_back(tag);
        }
    }
    out.removeDuplicates();
    return out;
}

QString localized(const QHash<QString, QString> &fields, const QString &key, const QStringList &locales) {
    for (const auto &locale : locales) {
        const auto it = fields.constFind(key + u'[' + locale + u']');
        if (it != fields.cend() && !it.value().isEmpty())
            return it.value();
    }
    return fields.value(key);
}

bool enabled(const QString &value) {
    return QString::compare(value, QStringLiteral("true"), Qt::CaseInsensitive) == 0;
}

} // namespace

Catalog::Catalog(QString fixtureDir, QObject *parent) : QObject(parent) {
    m_pool.setMaxThreadCount(1);
    const auto locales = localeCandidates();
    const int fixtureDelay = qBound(0, qEnvironmentVariableIntValue("FORMA_LAUNCHER_FIXTURE_DELAY_MS"), 1500);
    m_pool.start([this, dir = std::move(fixtureDir), locales, fixtureDelay] {
        // Test hook for a visible skeleton and input arriving before indexing.
        // Clamped, opt-in and on the worker, never on the GUI thread.
        if (fixtureDelay > 0)
            QThread::msleep(static_cast<unsigned long>(fixtureDelay));
        auto entries = scan(dir, locales);
        QMetaObject::invokeMethod(this, [this, entries = std::move(entries)] {
            m_entries = entries;
            queueSearch();
        }, Qt::QueuedConnection);
    });
}

Catalog::~Catalog() {
    // All workers enqueue replies before QObject can disappear. Queued replies
    // target this QObject and Qt removes them on destruction.
    m_pool.waitForDone();
}

void Catalog::search(QString query) {
    query = folded(query.left(maxQueryChars));
    if (m_query == query)
        return;
    m_query = std::move(query);
    ++m_revision;
    if (!m_pending) {
        m_pending = true;
        emit pendingChanged();
    }
    queueSearch();
}

void Catalog::queueSearch() {
    if (!m_entries || m_searchRunning)
        return;
    m_searchRunning = true;
    const int queryDelay = qBound(0, qEnvironmentVariableIntValue("FORMA_LAUNCHER_QUERY_DELAY_MS"), 350);
    m_pool.start([this, entries = m_entries, query = m_query, revision = m_revision, queryDelay] {
        // Opt-in deterministic QA of the pending activation gate.
        if (queryDelay > 0)
            QThread::msleep(static_cast<unsigned long>(queryDelay));
        auto response = match(*entries, query);
        QMetaObject::invokeMethod(this, [this, response = std::move(response), revision]() mutable {
            m_searchRunning = false;
            if (revision != m_revision) {
                queueSearch();
                return;
            }
            if (m_results != response) {
                m_results = std::move(response);
                emit resultsChanged();
            }
            // resultsChanged observers may synchronously enter a new query.
            // Their pending state belongs to that newer query, not this reply.
            if (revision == m_revision) {
                m_pending = false;
                emit pendingChanged();
            }
            if (!m_ready && !m_pending) {
                m_ready = true;
                emit readyChanged();
            }
        }, Qt::QueuedConnection);
    });
}

std::shared_ptr<const Catalog::Entries> Catalog::scan(const QString &fixtureDir, const QStringList &locales) {
    auto entries = std::make_shared<Entries>();
    // Resource inputs are read-only and use Qt's resource engine. A filesystem
    // path is never authoritative, even if a future caller passes an XDG path.
    static const QRegularExpression resourceRoot(QStringLiteral(R"(^:/[A-Za-z0-9_-]+(?:/[A-Za-z0-9_-]+)*$)"));
    if (!resourceRoot.match(fixtureDir).hasMatch())
        return entries;
    const QDir dir(fixtureDir);
    const auto files = dir.entryInfoList({QStringLiteral("*.desktop")}, QDir::Files | QDir::NoSymLinks, QDir::Name);
    static const QRegularExpression idPattern(QStringLiteral(R"(^[A-Za-z0-9_.-]+\.desktop$)"));
    static const QRegularExpression themeIcon(QStringLiteral(R"(^[A-Za-z0-9_.-]+$)"));
    static const QRegularExpression locField(QStringLiteral(R"(^(?:Name|Comment)\[[A-Za-z0-9_@.-]+\]$)"));
    for (const auto &file : files) {
        if (entries->size() >= maxEntries)
            break;
        if (file.isSymLink() || !file.isFile() || !idPattern.match(file.fileName()).hasMatch())
            continue;
        QFile input(file.absoluteFilePath());
        if (!input.open(QIODevice::ReadOnly))
            continue;
        const QByteArray bytes = input.read(maxFileBytes + 1);
        if (bytes.size() > maxFileBytes)
            continue;
        QStringDecoder decoder(QStringDecoder::Utf8);
        const QString content = decoder(bytes);
        if (decoder.hasError())
            continue;
        QHash<QString, QString> fields;
        bool group = false;
        for (auto line : QStringView(content).split(u'\n')) {
            line = line.trimmed();
            if (line.isEmpty() || line.startsWith(u'#'))
                continue;
            if (line.startsWith(u'[')) {
                if (group)
                    break;
                group = line == u"[Desktop Entry]";
                continue;
            }
            if (!group)
                continue;
            const auto sep = line.indexOf(u'=');
            if (sep <= 0)
                continue;
            const auto key = line.left(sep).trimmed().toString();
            if (key == u"Type" || key == u"Hidden" || key == u"NoDisplay" || key == u"Name"
                || key == u"Comment" || key == u"Icon" || key == u"Categories" || locField.match(key).hasMatch()) {
                // In particular, do not store, parse or expose Exec, URL or actions.
                if (!fields.contains(key))
                    fields.insert(key, unescape(line.sliced(sep + 1)));
            }
        }
        if (fields.value(QStringLiteral("Type")).trimmed() != u"Application"
            || enabled(fields.value(QStringLiteral("Hidden")).trimmed())
            || enabled(fields.value(QStringLiteral("NoDisplay")).trimmed()))
            continue;
        Entry e;
        e.id = file.completeBaseName();
        e.name = localized(fields, QStringLiteral("Name"), locales).simplified();
        if (e.name.isEmpty())
            continue;
        e.comment = localized(fields, QStringLiteral("Comment"), locales).simplified();
        const auto icon = fields.value(QStringLiteral("Icon")).trimmed();
        if (themeIcon.match(icon).hasMatch() && icon != u"." && icon != u"..")
            e.icon = icon;
        for (const auto &item : fields.value(QStringLiteral("Categories")).split(u';', Qt::SkipEmptyParts)) {
            const auto category = item.trimmed();
            if (!category.isEmpty() && !e.categories.contains(category))
                e.categories.push_back(category);
        }
        e.foldedName = folded(e.name);
        e.foldedText = folded(e.name + u' ' + e.comment + u' ' + e.categories.join(u' ') + u' ' + e.id);
        entries->push_back(std::move(e));
    }
    QCollator collator{QLocale()};
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    collator.setNumericMode(true);
    std::sort(entries->begin(), entries->end(), [&collator](const Entry &a, const Entry &b) {
        const auto order = collator.compare(a.name, b.name);
        return order == 0 ? a.id < b.id : order < 0;
    });
    return entries;
}

QVariantList Catalog::match(const Entries &entries, const QString &query) {
    const auto tokens = query.split(u' ', Qt::SkipEmptyParts);
    std::array<QVariantList, 3> tiers;
    for (const auto &e : entries) {
        if (!std::all_of(tokens.cbegin(), tokens.cend(), [&e](const QString &word) {
                return e.foldedText.contains(word);
            }))
            continue;
        const auto rank = query.isEmpty() || e.foldedName.startsWith(query) ? 0
            : e.foldedName.contains(query) ? 1 : 2;
        tiers[rank].push_back(QVariantMap{
            {QStringLiteral("id"), e.id}, {QStringLiteral("name"), e.name},
            {QStringLiteral("comment"), e.comment}, {QStringLiteral("icon"), e.icon},
            {QStringLiteral("categories"), e.categories},
        });
    }
    auto &results = tiers[0];
    results += tiers[1];
    results += tiers[2];
    return std::move(results);
}
