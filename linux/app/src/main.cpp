#include "bridge.h"
#include "desktop.h"
#include "engineprocess.h"
#include "boardstrings.h"

#include <KDBusService>

#include <QApplication>
#include <QCommandLineParser>
#include <QDir>
#include <QFileInfo>
#include <QFontDatabase>
#include <QIcon>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QPainter>
#include <QQuickImageProvider>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(AgentBoardPlugin)

// `image://dot/<rrggbb>`: a machine's health dot in the machines menu (menus draw their own icons).
class DotProvider : public QQuickImageProvider
{
public:
    DotProvider()
        : QQuickImageProvider(QQuickImageProvider::Pixmap)
    {
    }
    QPixmap requestPixmap(const QString &id, QSize *size, const QSize &requested) override
    {
        const int s = requested.isValid() ? qMax(requested.width(), 8) : 16;
        QPixmap pm(s, s);
        pm.fill(Qt::transparent);
        QPainter p(&pm);
        p.setRenderHint(QPainter::Antialiasing);
        p.setPen(Qt::NoPen);
        p.setBrush(QColor(QLatin1Char('#') + id.left(8)));
        const qreal d = s * 0.5;
        p.drawEllipse(QRectF((s - d) / 2, (s - d) / 2, d, d));
        if (size)
            *size = pm.size();
        return pm;
    }
};

// The engine: `AGENT_BOARD_ENGINE`, else `<prefix>/libexec/agent-board/agent-board-engine` next to this binary,
// else the source tree's debug build.
static QString enginePath()
{
    const QString env = qEnvironmentVariable("AGENT_BOARD_ENGINE");
    if (!env.isEmpty())
        return env;
    const QString installed = QDir::cleanPath(QCoreApplication::applicationDirPath() + QStringLiteral("/../libexec/agent-board/agent-board-engine"));
    if (QFileInfo::exists(installed))
        return installed;
#ifdef AGENT_BOARD_SOURCE_DIR
    for (const char *b : {"release", "debug"}) {
        const QString dev = QStringLiteral(AGENT_BOARD_SOURCE_DIR "/../engine/.build/%1/agent-board-engine").arg(QLatin1String(b));
        if (QFileInfo::exists(dev))
            return dev;
    }
#endif
    return QStringLiteral("agent-board-engine");
}

// Inter (the Mac app's bundled files): `<prefix>/share/agent-board/fonts`, else the source tree.
static void loadFonts()
{
    QStringList dirs{QDir::cleanPath(QCoreApplication::applicationDirPath() + QStringLiteral("/../share/agent-board/fonts"))};
#ifdef AGENT_BOARD_SOURCE_DIR
    dirs << QStringLiteral(AGENT_BOARD_SOURCE_DIR "/../../mac/resources/Fonts");
#endif
    for (const QString &d : dirs) {
        const QStringList files = QDir(d).entryList({QStringLiteral("Inter-*.ttf")});
        if (files.isEmpty())
            continue;
        for (const QString &f : files)
            QFontDatabase::addApplicationFont(d + QLatin1Char('/') + f);
        return;
    }
    qWarning("agent-board: Inter not found; the board uses the system font");
}

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("agent-board"));
    app.setOrganizationName(QStringLiteral("agent-board"));
    app.setOrganizationDomain(QStringLiteral("hfps.dev"));
    app.setApplicationDisplayName(QStringLiteral("Agent Board"));
    app.setApplicationVersion(QStringLiteral(AGENT_BOARD_VERSION));
    app.setDesktopFileName(QStringLiteral("dev.hfps.agent-board"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("dev.hfps.agent-board"), QIcon(QStringLiteral(":/icons/icon.svg"))));
    app.setQuitOnLastWindowClosed(false);
    if (qEnvironmentVariableIsEmpty("QT_QUICK_CONTROLS_STYLE"))
        QQuickStyle::setStyle(QStringLiteral("org.kde.desktop"));

    QCommandLineParser cli;
    cli.setApplicationDescription(QStringLiteral("The Agent Board for Plasma"));
    cli.addHelpOption();
    cli.addVersionOption();
    QCommandLineOption hidden(QStringLiteral("hidden"), QStringLiteral("Start in the tray, without the window (autostart)."));
    QCommandLineOption switcher(QStringLiteral("switcher"), QStringLiteral("Open the quick switcher (also in a running board)."));
    QCommandLineOption settings(QStringLiteral("settings"), QStringLiteral("Open Settings (also in a running board)."));
    QCommandLineOption screen(QStringLiteral("screen"), QStringLiteral("With --settings: the screen (appearance, board, profiles, switcher, connection, window, orca)."), QStringLiteral("id"));
    QCommandLineOption intent(QStringLiteral("intent"), QStringLiteral("Send one engine intent (JSON) to the running board: scripting and checks."), QStringLiteral("json"));
    QCommandLineOption choose(QStringLiteral("choose"), QStringLiteral("Jump to a switcher row by its key (agent:…, ws:…, project:…), as Enter in the switcher does."), QStringLiteral("key"));
    QCommandLineOption demo(QStringLiteral("demo"), QStringLiteral("Invented data (screenshots, checks): nothing real is read or changed."));
    cli.addOptions({hidden, switcher, settings, screen, demo, intent, choose});
    cli.process(app);

    // One board per session: a second start shows the running one (or its switcher / settings) and exits.
    KDBusService service(KDBusService::Unique);

    loadFonts();
    Strings strings;
    strings.load(Strings::directory(), Strings::languageFromEnvironment());

    Bridge bridge;
    QStringList engineArgs;
    if (cli.isSet(demo))
        engineArgs << QStringLiteral("--demo");
    EngineProcess engine(enginePath(), engineArgs);
    bridge.attach(&engine);
    Desktop desktop(&bridge, &strings);

    QQmlApplicationEngine qml;
    qml.addImageProvider(QStringLiteral("dot"), new DotProvider);
    qmlRegisterSingletonInstance("AgentBoard.Native", 1, 0, "Board", &bridge);
    qmlRegisterSingletonInstance("AgentBoard.Native", 1, 0, "Desktop", &desktop);
    qmlRegisterSingletonInstance("AgentBoard.Native", 1, 0, "S", &strings);
    qmlRegisterUncreatableType<KeyedListModel>("AgentBoard.Native", 1, 0, "KeyedListModel", QStringLiteral("from Board"));
    qml.rootContext()->setContextProperty(QStringLiteral("startHidden"), cli.isSet(hidden));
    qml.loadFromModule("AgentBoard", "Main");
    if (qml.rootObjects().isEmpty())
        return 1;
    QObject *root = qml.rootObjects().first();

    auto showBoard = [root] { QMetaObject::invokeMethod(root, "showBoard"); };
    auto openSwitcher = [root](const QString &key) { QMetaObject::invokeMethod(root, "openSwitcher", Q_ARG(QVariant, key)); };
    auto openSettingsAt = [root](const QString &id) { QMetaObject::invokeMethod(root, "openSettings", Q_ARG(QVariant, id)); };
    auto openSettings = [=] { openSettingsAt(QString()); };
    QObject::connect(&desktop, &Desktop::showBoardRequested, root, showBoard);
    QObject::connect(&desktop, &Desktop::switcherRequested, root, openSwitcher);
    QObject::connect(&desktop, &Desktop::settingsRequested, root, openSettings);
    auto sendIntent = [&bridge](const QString &json) {
        const QVariantMap m = QJsonDocument::fromJson(json.toUtf8()).object().toVariantMap();
        if (m.contains(QStringLiteral("type")))
            bridge.send(m.value(QStringLiteral("type")).toString(), m);
    };
    QObject::connect(&service, &KDBusService::activateRequested, root, [=](const QStringList &args, const QString &) {
        const qsizetype i = args.indexOf(QStringLiteral("--intent"));
        const qsizetype c = args.indexOf(QStringLiteral("--choose"));
        if (i >= 0 && i + 1 < args.size())
            sendIntent(args.at(i + 1));
        else if (c >= 0 && c + 1 < args.size())
            QMetaObject::invokeMethod(root, "chooseInSwitcher", Q_ARG(QVariant, args.at(c + 1)));
        else if (args.contains(QStringLiteral("--switcher")))
            openSwitcher(QString());
        else if (args.contains(QStringLiteral("--settings"))) {
            const qsizetype j = args.indexOf(QStringLiteral("--screen"));
            openSettingsAt(j >= 0 && j + 1 < args.size() ? args.at(j + 1) : QString());
        }
        else if (!args.contains(QStringLiteral("--hidden")))
            showBoard();
    });
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &engine, &EngineProcess::stop);

    engine.start();
    if (cli.isSet(switcher))
        openSwitcher(QString());
    if (cli.isSet(settings))
        openSettingsAt(cli.value(screen));
    return app.exec();
}
