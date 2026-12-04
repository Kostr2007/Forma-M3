#include <QCommandLineParser>
#include <QGuiApplication>
#include <QImage>
#include <QQmlApplicationEngine>
#include <QQuickWindow>
#include <QQuickStyle>
#include <QTimer>
#include <cstdlib>

int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    app.setApplicationName("FormaPowerPreview");
    app.setDesktopFileName("forma-power-preview");
    QCommandLineParser cli;
    cli.setApplicationDescription("No-op Forma M3 native power preview; never runs a system action.");
    cli.addHelpOption();
    cli.addOption({"preview", "Preview-only mode (also the default)."});
    cli.addOption({"reduced", "Disable spatial animation."});
    cli.addOption({"frame", "Hold and describe a QA frame (0…250 ms).", "ms"});
    cli.addOption({"action", "Tile for QA sampling.", "action", "power"});
    cli.addOption({"backward", "Sample confirmation to grid instead."});
    cli.addOption({"output", "Write PNG of a sampled frame.", "file"});
    cli.process(app);
    if (!cli.positionalArguments().isEmpty() ||
        (!cli.isSet("frame") && (cli.isSet("backward") || cli.isSet("output") || cli.isSet("action"))))
        cli.showHelp(EXIT_FAILURE);
    bool ok = false;
    const auto t = cli.value("frame").toInt(&ok);
    if (cli.isSet("frame") && (!ok || t < 0 || t > 250)) cli.showHelp(EXIT_FAILURE);

    const QStringList actions {"power", "restart", "sleep", "lock"};
    const auto index = actions.indexOf(cli.value("action"));
    if (index < 0) cli.showHelp(EXIT_FAILURE);
    QQuickStyle::setStyle("Basic");
    QQmlApplicationEngine engine;
    engine.setInitialProperties({{"reduced", cli.isSet("reduced")}});
    engine.load(QUrl("qrc:/Power.qml"));
    if (engine.rootObjects().isEmpty()) return EXIT_FAILURE;
    auto *win = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    if (!win) return EXIT_FAILURE;
    if (cli.isSet("frame")) {
        QTimer::singleShot(0, win, [win, t, index, &cli] {
            auto reverse = cli.isSet("backward");
            if (!QMetaObject::invokeMethod(win, "sample", Q_ARG(QVariant, t), Q_ARG(QVariant, reverse),
                                           Q_ARG(QVariant, int(index))))
                QCoreApplication::exit(EXIT_FAILURE);
        });
        QTimer::singleShot(160, win, [win, &cli] {
            QVariant state;
            QMetaObject::invokeMethod(win, "report", Q_RETURN_ARG(QVariant, state));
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
    }
    return app.exec();
}
