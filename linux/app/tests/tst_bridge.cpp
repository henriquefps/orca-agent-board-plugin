// The bridge between the engine and QML: keyed models updated in place, intents encoded as the engine reads them,
// the engine restarted with backoff, and the strings.
#include "bridge.h"
#include "engineprocess.h"
#include "keyedmodel.h"
#include "boardstrings.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QTest>

static QJsonArray cards(const QList<QPair<QString, QString> > &list);

class TestBridge : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void modelInsertsThenUpdatesInPlace()
    {
        KeyedListModel m;
        QSignalSpy reset(&m, &QAbstractItemModel::modelReset);
        QSignalSpy inserted(&m, &QAbstractItemModel::rowsInserted);
        QSignalSpy changed(&m, &QAbstractItemModel::dataChanged);
        m.update(cards({{"a", "A"}, {"b", "B"}, {"c", "C"}}));
        QCOMPARE(m.count(), 3);
        QCOMPARE(inserted.count(), 3);

        inserted.clear();
        m.update(cards({{"a", "A"}, {"b", "B2"}, {"c", "C"}}));
        QCOMPARE(reset.count(), 0);
        QCOMPARE(inserted.count(), 0);
        QCOMPARE(changed.count(), 1);
        QCOMPARE(changed.first().at(0).toModelIndex().row(), 1);
        QCOMPARE(m.get(1).value(QStringLiteral("title")).toString(), QStringLiteral("B2"));

        changed.clear();
        m.update(cards({{"a", "A"}, {"b", "B2"}, {"c", "C"}}));
        QCOMPARE(changed.count(), 0); // nothing changed, nothing emitted
    }

    void modelMovesAndRemovesByKey()
    {
        KeyedListModel m;
        m.update(cards({{"a", "A"}, {"b", "B"}, {"c", "C"}}));
        QSignalSpy reset(&m, &QAbstractItemModel::modelReset);
        QSignalSpy moved(&m, &QAbstractItemModel::rowsMoved);
        QSignalSpy removed(&m, &QAbstractItemModel::rowsRemoved);
        QSignalSpy inserted(&m, &QAbstractItemModel::rowsInserted);
        m.update(cards({{"c", "C"}, {"a", "A"}, {"d", "D"}}));
        QCOMPARE(reset.count(), 0);
        QCOMPARE(removed.count(), 1); // b
        QCOMPARE(moved.count(), 1);   // c to the top
        QCOMPARE(inserted.count(), 1); // d
        QCOMPARE(m.keyAt(0), QStringLiteral("c"));
        QCOMPARE(m.keyAt(1), QStringLiteral("a"));
        QCOMPARE(m.keyAt(2), QStringLiteral("d"));
        QCOMPARE(m.indexOf(QStringLiteral("b")), -1);
    }

    void modelKeepsNestedModels()
    {
        // A Projects group: its workspaces are a nested model that survives the group's updates.
        auto group = [](const char *title) {
            QJsonObject ws{{QStringLiteral("kind"), QStringLiteral("workspace")}, {QStringLiteral("id"), QStringLiteral("ws1")},
                           {QStringLiteral("cards"), cards({{"c1", title}})}};
            return QJsonArray{QJsonObject{{QStringLiteral("kind"), QStringLiteral("group")}, {QStringLiteral("key"), QStringLiteral("g1")},
                                          {QStringLiteral("name"), QStringLiteral("shop")}, {QStringLiteral("children"), QJsonArray{ws}}}};
        };
        KeyedListModel m;
        m.update(group("Old"));
        KeyedListModel *kids = m.nested(0, QStringLiteral("children"));
        QVERIFY(kids);
        KeyedListModel *cardsModel = kids->nested(0, QStringLiteral("cards"));
        QVERIFY(cardsModel);
        QVERIFY(!m.get(0).contains(QStringLiteral("children"))); // nested lists live in their models, not the item
        QSignalSpy outer(&m, &QAbstractItemModel::dataChanged);
        QSignalSpy inner(cardsModel, &QAbstractItemModel::dataChanged);
        m.update(group("New"));
        QCOMPARE(m.nested(0, QStringLiteral("children")), kids);
        QCOMPARE(kids->nested(0, QStringLiteral("cards")), cardsModel);
        QCOMPARE(outer.count(), 0); // the group itself did not change
        QCOMPARE(inner.count(), 1);
        QCOMPARE(cardsModel->get(0).value(QStringLiteral("title")).toString(), QStringLiteral("New"));
        QCOMPARE(m.data(m.index(0), KeyedListModel::KidsRole).value<QObject *>(), kids);
    }

    void modelKeysByIdThenKeyAndDeduplicates()
    {
        QCOMPARE(KeyedListModel::keyOf(QJsonObject{{QStringLiteral("key"), QStringLiteral("run:1")}}), QStringLiteral("run:1"));
        QCOMPARE(KeyedListModel::keyOf(QJsonObject{{QStringLiteral("id"), QStringLiteral("x")}, {QStringLiteral("key"), QStringLiteral("y")}}),
                 QStringLiteral("x"));
        KeyedListModel m;
        m.update(cards({{"a", "1"}, {"a", "2"}}));
        QCOMPARE(m.count(), 2);
        QCOMPARE(m.keyAt(1), QStringLiteral("a#1"));
    }

    void intentEncoding()
    {
        const QByteArray line = Bridge::encodeIntent(QStringLiteral("7"), QStringLiteral("agent.open"),
                                                     {{QStringLiteral("workspaceId"), QStringLiteral("Local|w")}, {QStringLiteral("bringToFront"), true}});
        QVERIFY(!line.contains('\n'));
        const QJsonObject o = QJsonDocument::fromJson(line).object();
        QCOMPARE(o.value(QStringLiteral("type")).toString(), QStringLiteral("agent.open"));
        QCOMPARE(o.value(QStringLiteral("id")).toString(), QStringLiteral("7"));
        QCOMPARE(o.value(QStringLiteral("workspaceId")).toString(), QStringLiteral("Local|w"));
        QVERIFY(o.value(QStringLiteral("bringToFront")).isBool()); // a true stays a JSON true, never 1

        // Lists and numbers keep their JSON types (settings.set hidden, board.setRecentDays).
        const QJsonObject h = QJsonDocument::fromJson(Bridge::encodeIntent(QString(), QStringLiteral("settings.set"),
            {{QStringLiteral("key"), QStringLiteral("hidden")}, {QStringLiteral("value"), QStringList{QStringLiteral("agent")}}})).object();
        QVERIFY(!h.contains(QStringLiteral("id")));
        QCOMPARE(h.value(QStringLiteral("value")).toArray().first().toString(), QStringLiteral("agent"));
        const QJsonObject d = QJsonDocument::fromJson(Bridge::encodeIntent(QStringLiteral("1"), QStringLiteral("board.setRecentDays"),
                                                                          {{QStringLiteral("days"), 7}})).object();
        QVERIFY(d.value(QStringLiteral("days")).isDouble());
        QCOMPARE(d.value(QStringLiteral("days")).toInt(), 7);
    }

    void sendGivesIdsAndRepliesComeBack()
    {
        Bridge b;
        const QString a = b.send(QStringLiteral("board.refresh"));
        const QString c = b.send(QStringLiteral("board.refresh"));
        QVERIFY(a != c);
        QCOMPARE(b.sent.size(), 2);
        QSignalSpy replied(&b, &Bridge::replied);
        const QJsonObject reply{{QStringLiteral("type"), QStringLiteral("reply")}, {QStringLiteral("id"), c}, {QStringLiteral("ok"), false},
                                {QStringLiteral("error"), QJsonObject{{QStringLiteral("code"), QStringLiteral("not_found")}, {QStringLiteral("message"), QStringLiteral("No agent")}}}};
        b.handleLine(QJsonDocument(reply).toJson(QJsonDocument::Compact));
        QCOMPARE(replied.count(), 1);
        QCOMPARE(replied.first().at(0).toString(), c);
        QCOMPARE(replied.first().at(1).toBool(), false);
        QCOMPARE(replied.first().at(3).toMap().value(QStringLiteral("code")).toString(), QStringLiteral("not_found"));
    }

    void partialStatesReplaceOnlyTheirSections()
    {
        Bridge b;
        QSignalSpy header(&b, &Bridge::headerChanged);
        QSignalSpy tray(&b, &Bridge::trayChanged);
        QSignalSpy toast(&b, &Bridge::toast);
        b.handleLine(R"({"type":"hello","protocol":1,"engine":"0.1.0"})");
        QVERIFY(b.connected());
        b.handleLine(R"({"type":"state","full":true,"seq":1,"header":{"view":"list","zoom":100},"tray":{"count":2},)"
                     R"("board":{"view":"list","count":"2 agents","items":[{"kind":"card","id":"a","title":"A"}]}})");
        QCOMPARE(header.count(), 1);
        QCOMPARE(b.items()->count(), 1);
        QVERIFY(!b.board().contains(QStringLiteral("items")));
        b.handleLine(R"({"type":"state","full":false,"seq":2,"tray":{"count":3}})");
        QCOMPARE(header.count(), 1); // untouched
        QCOMPARE(b.header().value(QStringLiteral("view")).toString(), QStringLiteral("list"));
        QCOMPARE(b.tray().value(QStringLiteral("count")).toInt(), 3);
        QCOMPARE(tray.count(), 2);
        QCOMPARE(b.items()->count(), 1); // the board section was not sent: its items stay
        b.handleLine(R"({"type":"toast","text":"Opened in Orca: shop/main","tone":"success","seconds":3})");
        QCOMPARE(toast.count(), 1);
        QCOMPARE(toast.first().at(1).toString(), QStringLiteral("success"));
        b.handleLine("not json"); // ignored
        b.handleLine(R"({"type":"state","full":false,"seq":3,"board":{"items":[],"pinned":{"kind":"group","key":"orca:bots","children":[]}}})");
        QCOMPARE(b.items()->count(), 0);
        QCOMPARE(b.pinned()->count(), 1);
    }

    void closeSectionOpensAndCloses()
    {
        Bridge b;
        QSignalSpy close(&b, &Bridge::closeChanged);
        b.handleLine(R"({"type":"state","full":true,"seq":1,"close":{"open":false}})");
        QCOMPARE(close.count(), 1);
        QVERIFY(!b.close().value(QStringLiteral("open")).toBool());
        b.handleLine(R"({"type":"state","full":false,"seq":2,"close":{"open":true,"ready":[{"id":"w1","eligible":true}]}})");
        QCOMPARE(close.count(), 2);
        QCOMPARE(b.close().value(QStringLiteral("ready")).toList().size(), 1);
        b.handleLine(R"({"type":"state","full":false,"seq":3,"tray":{"count":1}})");
        QCOMPARE(close.count(), 2); // not sent: unchanged
    }

    void backoffDoublesUpToThirtySeconds()
    {
        QCOMPARE(EngineProcess::backoffMs(0), 500);
        QCOMPARE(EngineProcess::backoffMs(1), 1000);
        QCOMPARE(EngineProcess::backoffMs(2), 2000);
        QCOMPARE(EngineProcess::backoffMs(5), 16000);
        QCOMPARE(EngineProcess::backoffMs(6), 30000);
        QCOMPARE(EngineProcess::backoffMs(40), 30000);
    }

    void engineIsRestartedAfterItDies()
    {
        EngineProcess e(QStringLiteral(TEST_DIR "/fake-engine.sh"), {});
        e.setBackoffScale(0.1); // 50 ms, 100 ms, …
        Bridge b;
        b.attach(&e);
        QSignalSpy started(&e, &EngineProcess::started);
        QSignalSpy crashed(&e, &EngineProcess::crashed);
        QSignalSpy conn(&b, &Bridge::connectedChanged);
        e.start();
        QTRY_VERIFY_WITH_TIMEOUT(b.connected(), 3000);
        QCOMPARE(b.tray().value(QStringLiteral("count")).toInt(), 1);
        QTRY_VERIFY_WITH_TIMEOUT(crashed.count() >= 1, 3000);
        QCOMPARE(crashed.first().at(0).toInt(), 3);
        QCOMPARE(crashed.first().at(1).toInt(), 50);
        QVERIFY(!b.connected());
        QVERIFY(b.reconnecting());
        QTRY_VERIFY_WITH_TIMEOUT(started.count() >= 2, 3000); // restarted
        QTRY_VERIFY_WITH_TIMEOUT(b.connected(), 3000);        // and the new hello reconnects
        QVERIFY(!b.reconnecting());
        QTRY_VERIFY_WITH_TIMEOUT(crashed.count() >= 2, 3000);
        QCOMPARE(crashed.at(1).at(1).toInt(), 100); // the backoff grew
        e.stop();
        const int n = started.count();
        QTest::qWait(300);
        QCOMPARE(started.count(), n); // stopped: no restart
    }

    void intentsReachTheEngine()
    {
        // `cat` as the engine: what the bridge writes comes back as a line, so the encoding is what goes on stdin.
        EngineProcess e(QStringLiteral("/bin/cat"), {});
        Bridge b;
        b.attach(&e);
        QSignalSpy line(&e, &EngineProcess::line);
        e.start();
        QTRY_VERIFY(e.running());
        b.send(QStringLiteral("board.togglePill"), {{QStringLiteral("key"), QStringLiteral("needsMe")}});
        QTRY_COMPARE(line.count(), 1);
        const QJsonObject o = QJsonDocument::fromJson(line.first().at(0).toByteArray()).object();
        QCOMPARE(o.value(QStringLiteral("type")).toString(), QStringLiteral("board.togglePill"));
        QCOMPARE(o.value(QStringLiteral("key")).toString(), QStringLiteral("needsMe"));
        e.stop();
    }

    void stringsParseAndFormat()
    {
        const auto t = Strings::parse(QStringLiteral("/* c */\n\"Copied %@\" = \"Copiado: %@\";\n// x\n\"a \\\"b\\\"\" = \"c\\nd\";\n"));
        QCOMPARE(t.value(QStringLiteral("Copied %@")), QStringLiteral("Copiado: %@"));
        QCOMPARE(t.value(QStringLiteral("a \"b\"")), QStringLiteral("c\nd"));
        QCOMPARE(Strings::format(QStringLiteral("%d of %d · %@ 100%%"), {2, 3, QStringLiteral("x")}), QStringLiteral("2 of 3 · x 100%"));
        Strings s;
        s.load(QStringLiteral(AGENT_BOARD_SOURCE_DIR "/../../mac/resources"), QStringLiteral("pt-BR"));
        QCOMPARE(s.t(QStringLiteral("Copied %@"), {QStringLiteral("x")}), QStringLiteral("Copiado: x"));
        QCOMPARE(s.t(QStringLiteral("not a key")), QStringLiteral("not a key"));
    }
};

static QJsonArray cards(const QList<QPair<QString, QString> > &list)
{
    QJsonArray a;
    for (const auto &p : list)
        a.append(QJsonObject{{QStringLiteral("kind"), QStringLiteral("card")}, {QStringLiteral("id"), p.first},
                             {QStringLiteral("title"), p.second}});
    return a;
}

QTEST_GUILESS_MAIN(TestBridge)
#include "tst_bridge.moc"
