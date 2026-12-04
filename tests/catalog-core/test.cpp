#include "catalog.h"
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFile>
#include <QTemporaryDir>
#include <QThread>
#include <QTimer>
#include <cstdlib>
#include <functional>
#include <iostream>

static void check(bool result, const char *what) {
    if (!result) { std::cerr << "FAIL: " << what << '\n'; std::exit(1); }
}
static void waitUntil(const std::function<bool()> &predicate) {
    QElapsedTimer clock;
    clock.start();
    while (!predicate() && clock.elapsed() < 4000) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 5);
        QThread::msleep(1);
    }
    check(predicate(), "asynchronous update timed out");
}
static QString soleId(const Catalog &c) {
    const auto list = c.results();
    check(list.size() == 1, "expected one result");
    const auto row = list[0].toMap();
    check(row.size() == 5 && !row.contains("Exec") && !row.contains("exec"), "output contract/data leak");
    return row.value("id").toString();
}
int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    qputenv("FORMA_LAUNCHER_FIXTURE_DELAY_MS", "500");
    QElapsedTimer start;
    start.start();
    Catalog c(":/catalog-fixture");
    check(start.elapsed() < 250 && !c.ready() && c.pending(), "constructor blocked or flags invalid");
    bool heartbeat = false;
    QTimer::singleShot(0, [&] { heartbeat = true; });
    c.search("ГАЛЕРЕЯ");
    c.search("ТЕРМИНАЛ");
    waitUntil([&] { return heartbeat; });
    check(!c.ready() && c.pending(), "event loop not responsive during scan");
    waitUntil([&] { return c.ready() && !c.pending(); });
    check(soleId(c) == "terminal", "latest loaded Cyrillic query");
    int changed = 0;
    QObject::connect(&c, &Catalog::resultsChanged, [&] { ++changed; });
    qputenv("FORMA_LAUNCHER_QUERY_DELAY_MS", "100");
    c.search("zzzz");
    check(c.pending() && c.ready() && soleId(c) == "terminal", "pending must be synchronous and keep previous paint");
    c.search("Калькулятор");
    c.search(" БРАУЗЕР ");
    waitUntil([&] { return !c.pending(); });
    check(changed == 1 && soleId(c) == "browser", "final query wins without stale intermediate delivery");
    c.search("съемка");
    waitUntil([&] { return !c.pending(); });
    check(soleId(c) == "images", "ё folding");
    c.search("office встречи");
    waitUntil([&] { return !c.pending(); });
    check(soleId(c) == "calendar", "cross-field token matching");
    c.search("");
    waitUntil([&] { return !c.pending(); });
    check(c.results().size() == 10, "three exclusions / count");
    for (const auto &row : c.results()) {
        const auto id = row.toMap().value("id").toString();
        check(id != "hidden" && id != "no-display" && id != "non-application", "excluded entry present");
    }
    qunsetenv("FORMA_LAUNCHER_FIXTURE_DELAY_MS");
    QTemporaryDir dir;
    QFile file(dir.filePath("local.desktop"));
    check(file.open(QIODevice::WriteOnly), "fixture setup");
    file.write("[Desktop Entry]\nType=Application\nName=Should not read\n"); file.close();
    Catalog blocked(dir.path());
    waitUntil([&] { return blocked.ready(); });
    check(blocked.results().empty() && !blocked.pending(), "filesystem paths must be rejected");
    Catalog traversing(":/catalog-fixture/../catalog-fixture");
    waitUntil([&] { return traversing.ready(); });
    check(traversing.results().empty(), "resource traversal must be rejected");
    std::cout << "PASS: worker non-blocking, initial latest, stale gate/coalescing, Cyrillic/media, exclusions, no filesystem/traversal\n";
}
