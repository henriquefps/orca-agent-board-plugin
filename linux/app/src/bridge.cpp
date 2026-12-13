#include "bridge.h"
#include "engineprocess.h"

#include <QDebug>
#include <QJsonDocument>

Bridge::Bridge(QObject *parent)
    : QObject(parent)
    , m_items(new KeyedListModel(this))
    , m_pinned(new KeyedListModel(this))
{
}

void Bridge::attach(EngineProcess *engine)
{
    m_engine = engine;
    connect(engine, &EngineProcess::line, this, &Bridge::handleLine);
    connect(engine, &EngineProcess::crashed, this, [this] { setConnected(false, true); });
}

QByteArray Bridge::encodeIntent(const QString &id, const QString &type, const QVariantMap &params)
{
    QJsonObject o = QJsonObject::fromVariantMap(params);
    o.insert(QStringLiteral("type"), type);
    if (!id.isEmpty())
        o.insert(QStringLiteral("id"), id);
    return QJsonDocument(o).toJson(QJsonDocument::Compact);
}

QString Bridge::send(const QString &type, const QVariantMap &params)
{
    const QString id = QString::number(m_nextId++);
    const QByteArray line = encodeIntent(id, type, params);
    sent.append(line);
    if (sent.size() > 50)
        sent.removeFirst();
    if (m_engine)
        m_engine->write(line);
    return id;
}

void Bridge::setConnected(bool c, bool reconnecting)
{
    if (c == m_connected && reconnecting == m_reconnecting)
        return;
    m_connected = c;
    m_reconnecting = reconnecting;
    Q_EMIT connectedChanged();
}

void Bridge::handleLine(const QByteArray &line)
{
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(line, &err);
    if (!doc.isObject()) {
        qWarning().noquote() << "agent-board: not a JSON line from the engine:" << err.errorString();
        return;
    }
    const QJsonObject o = doc.object();
    const QString type = o.value(QStringLiteral("type")).toString();
    if (type == QLatin1String("hello")) {
        m_hello = o.toVariantMap();
        if (o.value(QStringLiteral("protocol")).toInt() != 1)
            qWarning() << "agent-board: engine protocol" << o.value(QStringLiteral("protocol")).toInt() << "(this app speaks 1)";
        setConnected(true, false);
        Q_EMIT connectedChanged();
    } else if (type == QLatin1String("state")) {
        applyState(o);
    } else if (type == QLatin1String("reply")) {
        Q_EMIT replied(o.value(QStringLiteral("id")).toString(), o.value(QStringLiteral("ok")).toBool(),
                       o.value(QStringLiteral("result")).toObject().toVariantMap(), o.value(QStringLiteral("error")).toObject().toVariantMap());
    } else if (type == QLatin1String("toast")) {
        Q_EMIT toast(o.value(QStringLiteral("text")).toString(), o.value(QStringLiteral("tone")).toString(),
                     o.value(QStringLiteral("seconds")).toInt(3));
    } else if (type == QLatin1String("notify")) {
        Q_EMIT notify(o.toVariantMap());
    }
}

void Bridge::applyState(const QJsonObject &s)
{
    auto section = [&s](const char *name, QVariantMap &into) {
        const QString k = QString::fromLatin1(name);
        if (!s.contains(k))
            return false;
        const QVariantMap v = s.value(k).toObject().toVariantMap();
        if (v == into)
            return false;
        into = v;
        return true;
    };
    if (section("header", m_header))
        Q_EMIT headerChanged();
    if (s.contains(QStringLiteral("board"))) {
        QJsonObject b = s.value(QStringLiteral("board")).toObject();
        m_items->update(b.take(QStringLiteral("items")).toArray());
        const QJsonValue pin = b.take(QStringLiteral("pinned"));
        m_pinned->update(pin.isObject() ? QJsonArray{pin} : QJsonArray{});
        const QVariantMap meta = b.toVariantMap();
        if (meta != m_board) {
            m_board = meta;
            Q_EMIT boardChanged();
        }
    }
    if (section("machines", m_machines))
        Q_EMIT machinesChanged();
    if (section("profiles", m_profiles))
        Q_EMIT profilesChanged();
    if (section("settings", m_settings))
        Q_EMIT settingsChanged();
    if (section("tray", m_tray))
        Q_EMIT trayChanged();
    if (section("close", m_close))
        Q_EMIT closeChanged();
    if (!m_hasState) {
        m_hasState = true;
        Q_EMIT connectedChanged();
    }
}
