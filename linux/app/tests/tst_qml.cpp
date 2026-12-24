// QML tests (tests/tst_*.qml) against the real QML module, with the bridge fed from the engine's golden view models.
#include "bridge.h"
#include "boardstrings.h"

#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlContext>
#include <QQmlEngine>
#include <QtQml/qqmlextensionplugin.h>
#include <QtQuickTest>

Q_IMPORT_QML_PLUGIN(AgentBoardPlugin)

// What QML calls on the desktop side, recorded instead of done.
class StubDesktop : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString switcherShortcut READ switcherShortcut CONSTANT)
public:
    QString switcherShortcut() const { return QStringLiteral("Meta+Space"); }
    Q_INVOKABLE void copy(const QString &t) { copied = t; }
    Q_INVOKABLE void openUrl(const QString &) {}
    Q_INVOKABLE void openShortcutSettings() {}
    Q_INVOKABLE void raiseOrca() { ++raised; }
    Q_INVOKABLE void quit() {}
    Q_INVOKABLE QString lastCopied() const { return copied; }
    QString copied;
    int raised = 0;
Q_SIGNALS:
    void switcherRequested(const QString &key);
};

class Setup : public QObject
{
    Q_OBJECT
public:
    Bridge bridge;
    Strings strings;
    StubDesktop desktop;

public Q_SLOTS:
    void qmlEngineAvailable(QQmlEngine *engine)
    {
        // The engine's golden List view (demo data) as one full state.
        QFile f(QStringLiteral(QUICK_TEST_SOURCE_DIR "/../../../engine/Tests/EngineKitTests/Golden/board-list.json"));
        if (!f.open(QIODevice::ReadOnly))
            qFatal("no golden board");
        QJsonObject state{{QStringLiteral("type"), QStringLiteral("state")}, {QStringLiteral("full"), true}, {QStringLiteral("seq"), 1},
                          {QStringLiteral("board"), QJsonDocument::fromJson(f.readAll()).object()},
                          {QStringLiteral("header"), QJsonObject{{QStringLiteral("zoom"), 100}, {QStringLiteral("view"), QStringLiteral("list")}}}};
        bridge.handleLine(QJsonDocument(state).toJson(QJsonDocument::Compact));
        qmlRegisterSingletonInstance("AgentBoard.Native", 1, 0, "Board", &bridge);
        qmlRegisterSingletonInstance("AgentBoard.Native", 1, 0, "S", &strings);
        qmlRegisterSingletonInstance("AgentBoard.Native", 1, 0, "Desktop", &desktop);
        qmlRegisterUncreatableType<KeyedListModel>("AgentBoard.Native", 1, 0, "KeyedListModel", QStringLiteral("from Board"));
        engine->rootContext()->setContextProperty(QStringLiteral("testBridge"), &bridge);
    }
};

QUICK_TEST_MAIN_WITH_SETUP(agentboard_qml, Setup)
#include "tst_qml.moc"
