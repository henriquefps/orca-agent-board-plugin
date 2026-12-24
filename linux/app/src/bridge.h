#pragma once

#include "keyedmodel.h"

#include <QJsonObject>
#include <QObject>
#include <QVariantMap>

class EngineProcess;

// The engine's state as QML sees it (engine/docs/engine-protocol.md): the small sections as maps, the board's items
// as keyed models updated in place, and the intents going back as JSON lines. No board rules live here.
class Bridge : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap header READ header NOTIFY headerChanged)
    Q_PROPERTY(QVariantMap board READ board NOTIFY boardChanged)
    Q_PROPERTY(QVariantMap machines READ machines NOTIFY machinesChanged)
    Q_PROPERTY(QVariantMap profiles READ profiles NOTIFY profilesChanged)
    Q_PROPERTY(QVariantMap settings READ settings NOTIFY settingsChanged)
    Q_PROPERTY(QVariantMap tray READ tray NOTIFY trayChanged)
    Q_PROPERTY(QVariantMap close READ close NOTIFY closeChanged)
    Q_PROPERTY(KeyedListModel *items READ items CONSTANT)
    Q_PROPERTY(KeyedListModel *pinned READ pinned CONSTANT)
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
    Q_PROPERTY(bool reconnecting READ reconnecting NOTIFY connectedChanged)
    Q_PROPERTY(bool hasState READ hasState NOTIFY connectedChanged)
    Q_PROPERTY(QVariantMap hello READ hello NOTIFY connectedChanged)

public:
    explicit Bridge(QObject *parent = nullptr);

    void attach(EngineProcess *engine);

    QVariantMap header() const { return m_header; }
    QVariantMap board() const { return m_board; }
    QVariantMap machines() const { return m_machines; }
    QVariantMap profiles() const { return m_profiles; }
    QVariantMap settings() const { return m_settings; }
    QVariantMap tray() const { return m_tray; }
    QVariantMap close() const { return m_close; }
    QVariantMap hello() const { return m_hello; }
    KeyedListModel *items() const { return m_items; }
    KeyedListModel *pinned() const { return m_pinned; }
    bool connected() const { return m_connected; }
    bool reconnecting() const { return m_reconnecting; }
    bool hasState() const { return m_hasState; }

    /// Sends an intent; returns its id (the `reply` carries it).
    Q_INVOKABLE QString send(const QString &type, const QVariantMap &params = {});

    /// The last line written (tests).
    Q_INVOKABLE QString lastSent() const { return sent.isEmpty() ? QString() : QString::fromUtf8(sent.last()); }

    /// One intent as the line the engine reads.
    static QByteArray encodeIntent(const QString &id, const QString &type, const QVariantMap &params);

    /// One line from the engine.
    void handleLine(const QByteArray &line);

    /// Lines written (tests read them instead of an engine).
    QList<QByteArray> sent;

Q_SIGNALS:
    void headerChanged();
    void boardChanged();
    void machinesChanged();
    void profilesChanged();
    void settingsChanged();
    void trayChanged();
    void closeChanged();
    void connectedChanged();
    void replied(const QString &id, bool ok, const QVariantMap &result, const QVariantMap &error);
    void toast(const QString &text, const QString &tone, int seconds);
    void notify(const QVariantMap &note);

private:
    void applyState(const QJsonObject &s);
    void setConnected(bool c, bool reconnecting);

    EngineProcess *m_engine = nullptr;
    QVariantMap m_header, m_board, m_machines, m_profiles, m_settings, m_tray, m_close, m_hello;
    KeyedListModel *m_items;
    KeyedListModel *m_pinned;
    bool m_connected = false;
    bool m_reconnecting = false;
    bool m_hasState = false;
    quint64 m_nextId = 1;
};
