#include "catalog.h"
#include <QCommandLineParser>
#include <QGuiApplication>
#include <QImage>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <cstdlib>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    app.setApplicationName("FormaLauncherPreview");
    app.setDesktopFileName("forma-launcher-preview");
    QCommandLineParser cli;
    cli.setApplicationDescription("No-op Forma M3 launcher, uses bundled synthetic applications by default.");
    cli.addHelpOption();
    cli.addOption({"preview", "No-op mode (also the default)."});
    cli.addOption({"query", "Populate the search field for QA.", "text"});
    cli.addOption({"reduced", "Disable live spatial motion and fades."});
    cli.addOption({"frame", "Hold and describe a QA frame (0…220 ms).", "ms"});
    cli.addOption({"direction", "Direction for frame QA.", "direction", "right"});
    cli.addOption({"output", "Write PNG of a sampled frame.", "file"});
    cli.addOption({"width", "Override preview window width (390…1000 px).", "px", "670"});
    cli.process(app);
    if (!cli.positionalArguments().isEmpty() ||
        (!cli.isSet("frame") && (cli.isSet("direction") || cli.isSet("output"))))
        cli.showHelp(EXIT_FAILURE);
    bool ok = false;
    const auto t = cli.value("frame").toInt(&ok);
    if (cli.isSet("frame") && (!ok || t < 0 || t > 220)) cli.showHelp(EXIT_FAILURE);
    const auto width = cli.value("width").toInt(&ok);
    if (!ok || width < 390 || width > 1000) cli.showHelp(EXIT_FAILURE);
    const QStringList directions {"left","right","up","down","up-left","up-right","down-left","down-right"};
    if (!directions.contains(cli.value("direction"))) cli.showHelp(EXIT_FAILURE);

    QQuickStyle::setStyle("Basic");
    Catalog catalog(":/catalog-fixture");
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("catalog", &catalog);
    engine.setInitialProperties({{"reduced", cli.isSet("reduced")}, {"initialQuery", cli.value("query")},
                                 {"width", width}, {"lab", cli.isSet("frame")}});
    engine.load(QUrl("qrc:/Launcher.qml"));
    if (engine.rootObjects().isEmpty()) return EXIT_FAILURE;
    auto *win = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    if (!win) return EXIT_FAILURE;
    if (cli.isSet("frame")) {
        bool captured = false;
        const auto attempt = [&] {
            if (captured || !catalog.property("ready").toBool() || catalog.property("pending").toBool()) return;
            captured = true;
            QTimer::singleShot(40, win, [&] {
                if (!QMetaObject::invokeMethod(win, "sample", Q_ARG(QVariant, t),
                                               Q_ARG(QVariant, cli.value("direction")))) {
                    qCritical("Unable to sample Forma Launcher");
                    QCoreApplication::exit(EXIT_FAILURE);
                }
            });
            QTimer::singleShot(190, win, [&] {
                QVariant state;
                if (!QMetaObject::invokeMethod(win, "report", Q_RETURN_ARG(QVariant, state))) {
                    QCoreApplication::exit(EXIT_FAILURE);
                    return;
                }
                qInfo().noquote() << state.toString();
                if (cli.isSet("output")) {
                    const auto img = win->grabWindow();
                    if (img.isNull() || !img.save(cli.value("output"), "PNG")) {
                        qCritical("Unable to capture sampled window");
                        QCoreApplication::exit(EXIT_FAILURE);
                        return;
                    }
                }
                QCoreApplication::quit();
            });
        };
        QObject::connect(&catalog, &Catalog::readyChanged, win, attempt);
        QObject::connect(&catalog, &Catalog::pendingChanged, win, attempt);
        QTimer::singleShot(0, win, attempt);
        QTimer::singleShot(5000, win, [&] {
            if (!captured) {
                qCritical("Timed out waiting for fixture catalog");
                QCoreApplication::exit(EXIT_FAILURE);
            }
        });
        return app.exec();
    }
    return app.exec();
}
