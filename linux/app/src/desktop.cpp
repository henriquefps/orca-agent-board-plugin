#include "desktop.h"
#include "bridge.h"
#include "boardstrings.h"

#include <KGlobalAccel>
#include <KGlobalShortcutInfo>

#include <algorithm>
#include <KNotification>
#include <KStatusNotifierItem>

#include <QApplication>
#include <QClipboard>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusMetaType>
#include <QDBusReply>
#include <QFileInfo>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QMenu>
#include <QPainter>
#include <QProcess>
#include <QSettings>
#include <QStandardPaths>
#include <QSvgRenderer>
#include <QTemporaryFile>
#include <QUrl>

// One shortcut for the GlobalShortcuts portal: `(sa{sv})`.
struct PortalShortcut {
    QString id;
    QVariantMap options;
};
Q_DECLARE_METATYPE(PortalShortcut)
QDBusArgument &operator<<(QDBusArgument &a, const PortalShortcut &s)
{
    a.beginStructure();
    a << s.id << s.options;
    a.endStructure();
    return a;
}
const QDBusArgument &operator>>(const QDBusArgument &a, PortalShortcut &s)
{
    a.beginStructure();
    a >> s.id >> s.options;
    a.endStructure();
    return a;
}

static bool sandboxed()
{
    return QFileInfo::exists(QStringLiteral("/.flatpak-info"));
}

// One portal request: `Response(u, a{sv})` on its request object runs `done` once.
class PortalRequest : public QObject
{
    Q_OBJECT
public:
    using Done = std::function<void(uint, const QVariantMap &)>;
    // Calls `method` with a fresh handle_token in its last (options) argument.
    static void call(QObject *ctx, const QString &interface, const QString &method, QVariantList args, Done done)
    {
        QDBusConnection bus = QDBusConnection::sessionBus();
        const QString token = QStringLiteral("agentboard%1").arg(QRandomGenerator::global()->generate());
        QString sender = bus.baseService().mid(1);
        sender.replace(QLatin1Char('.'), QLatin1Char('_'));
        const QString path = QStringLiteral("/org/freedesktop/portal/desktop/request/%1/%2").arg(sender, token);
        QVariantMap opts = args.takeLast().toMap();
        opts.insert(QStringLiteral("handle_token"), token);
        args << opts;
        auto *r = new PortalRequest(ctx);
        r->m_done = std::move(done);
        bus.connect(QStringLiteral("org.freedesktop.portal.Desktop"), path, QStringLiteral("org.freedesktop.portal.Request"),
                    QStringLiteral("Response"), r, SLOT(response(uint, QVariantMap)));
        QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.portal.Desktop"),
                                                        QStringLiteral("/org/freedesktop/portal/desktop"), interface, method);
        m.setArguments(args);
        bus.callWithCallback(m, nullptr, nullptr);
    }

private Q_SLOTS:
    void response(uint code, const QVariantMap &results)
    {
        if (m_done)
            m_done(code, results);
        deleteLater();
    }

private:
    using QObject::QObject;
    Done m_done;
};

Desktop::Desktop(Bridge *bridge, Strings *strings, QObject *parent)
    : QObject(parent)
    , m_bridge(bridge)
    , m_s(strings)
{
    // The global shortcut. On Plasma, KGlobalAccel lists it under the app (System Settings › Shortcuts › Orca Agents),
    // where the person can change it. Other desktops get it from the GlobalShortcuts portal when they have one.
    m_switcher = new QAction(m_s->t(QStringLiteral("Quick switcher")), this);
    m_switcher->setObjectName(QStringLiteral("quick-switcher"));
    m_switcher->setProperty("componentDisplayName", QStringLiteral("Orca Agents"));
    connect(m_switcher, &QAction::triggered, this, [this] {
        if (m_switcherOn)
            Q_EMIT switcherRequested(QString());
    });
    const QDBusConnectionInterface *bus = QDBusConnection::sessionBus().interface();
    m_kglobalaccel = qEnvironmentVariable("XDG_CURRENT_DESKTOP").contains(QLatin1String("KDE"), Qt::CaseInsensitive)
        || (bus && bus->isServiceRegistered(QStringLiteral("org.kde.kglobalaccel")));
    if (m_kglobalaccel) {
        const QKeySequence def = defaultSwitcherKeys();
        KGlobalAccel::self()->setDefaultShortcut(m_switcher, {def});
        KGlobalAccel::self()->setShortcut(m_switcher, {def}, KGlobalAccel::Autoloading);
        connect(KGlobalAccel::self(), &KGlobalAccel::globalShortcutChanged, this, [this](QAction *a, const QKeySequence &) {
            if (a == m_switcher) {
                m_switcherMenu->setText(m_s->t(QStringLiteral("Quick switcher")) + QLatin1Char('\t') + switcherShortcut());
                Q_EMIT switcherShortcutChanged();
            }
        });
    } else {
        bindPortalShortcut();
    }

    // The tray item: the needs-you count; a left click opens the switcher on the first agent that needs you.
    m_tray = new KStatusNotifierItem(QStringLiteral("agent-board"), this);
    m_tray->setCategory(KStatusNotifierItem::ApplicationStatus);
    m_tray->setStatus(KStatusNotifierItem::Active);
    m_tray->setTitle(QStringLiteral("Orca Agents"));
    m_tray->setStandardActionsEnabled(false);
    m_menu = new QMenu();
    m_header = m_menu->addAction(QString());
    m_header->setEnabled(false);
    m_menu->addSeparator();
    m_menu->addAction(QIcon::fromTheme(QStringLiteral("window")), m_s->t(QStringLiteral("Show Orca Agents")), this, &Desktop::showBoardRequested);
    m_switcherMenu = m_menu->addAction(QIcon::fromTheme(QStringLiteral("search")), m_s->t(QStringLiteral("Quick switcher")) + QLatin1Char('\t') + switcherShortcut(),
                                       this, [this] { Q_EMIT switcherRequested(QString()); });
    m_menu->addAction(QIcon::fromTheme(QStringLiteral("configure")), m_s->t(QStringLiteral("Settings…")), this, &Desktop::settingsRequested);
    m_menu->addSeparator();
    m_menu->addAction(QIcon::fromTheme(QStringLiteral("application-exit")), m_s->t(QStringLiteral("Quit Orca Agents")), this, &Desktop::quit);
    m_tray->setContextMenu(m_menu);
    connect(m_tray, &KStatusNotifierItem::activateRequested, this, [this](bool, const QPoint &) {
        const QVariantMap first = m_bridge->tray().value(QStringLiteral("first")).toMap();
        if (first.isEmpty())
            Q_EMIT showBoardRequested();
        else
            Q_EMIT switcherRequested(first.value(QStringLiteral("key")).toString());
    });
    connect(m_tray, &KStatusNotifierItem::secondaryActivateRequested, this, &Desktop::showBoardRequested);
    connect(m_bridge, &Bridge::trayChanged, this, &Desktop::updateTray);
    qApp->installEventFilter(this);
    connect(m_bridge, &Bridge::settingsChanged, this, &Desktop::applySwitcherEnabled);
    updateTray();

    // Needs-you notifications (the engine sends them only when Settings › Notify is on).
    connect(m_bridge, &Bridge::notify, this, [this](const QVariantMap &n) {
        auto *note = new KNotification(QStringLiteral("needsYou"));
        note->setTitle(n.value(QStringLiteral("title")).toString());
        QString text = n.value(QStringLiteral("subtitle")).toString();
        const QString body = n.value(QStringLiteral("body")).toString();
        if (!body.isEmpty())
            text = text.isEmpty() ? body : text + QStringLiteral(" · ") + body;
        note->setText(text);
        note->setIconName(QStringLiteral("dev.hfps.agent-board"));
        const QString key = n.value(QStringLiteral("key")).toString();
        KNotificationAction *open = note->addDefaultAction(m_s->t(QStringLiteral("Show in the switcher")));
        connect(open, &KNotificationAction::activated, this, [this, key] { Q_EMIT switcherRequested(key); });
        note->sendEvent();
    });

    ensureAutostart();
}

// The GlobalShortcuts portal: a session with the switcher's shortcut; the desktop asks the person for the keys.
void Desktop::bindPortalShortcut()
{
    qDBusRegisterMetaType<PortalShortcut>();
    qDBusRegisterMetaType<QList<PortalShortcut>>();
    // Outside a sandbox the portal knows the app only once it is registered (before any other portal call).
    if (!sandboxed()) {
        QDBusMessage reg = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.portal.Desktop"), QStringLiteral("/org/freedesktop/portal/desktop"),
                                                          QStringLiteral("org.freedesktop.host.portal.Registry"), QStringLiteral("Register"));
        reg.setArguments({QStringLiteral("dev.hfps.agent-board"), QVariantMap()});
        QDBusConnection::sessionBus().call(reg);
    }
    static const QString iface = QStringLiteral("org.freedesktop.portal.GlobalShortcuts");
    const QVariantMap session{{QStringLiteral("session_handle_token"), QStringLiteral("agentboard")}};
    PortalRequest::call(this, iface, QStringLiteral("CreateSession"), {session}, [this](uint code, const QVariantMap &r) {
        if (code != 0)
            return;
        m_portalSession = r.value(QStringLiteral("session_handle")).toString();
        QDBusConnection::sessionBus().connect(QStringLiteral("org.freedesktop.portal.Desktop"), QStringLiteral("/org/freedesktop/portal/desktop"), iface,
                                              QStringLiteral("Activated"), this, SLOT(portalActivated(QDBusObjectPath, QString, qulonglong, QVariantMap)));
        const QList<PortalShortcut> shortcuts{{m_switcher->objectName(),
                                               {{QStringLiteral("description"), m_s->t(QStringLiteral("Quick switcher"))},
                                                {QStringLiteral("preferred_trigger"), QStringLiteral("LOGO+space")}}}};
        const QVariantList args{QVariant::fromValue(QDBusObjectPath(m_portalSession)), QVariant::fromValue(shortcuts), QString(), QVariantMap()};
        PortalRequest::call(this, iface, QStringLiteral("BindShortcuts"), args, [this](uint code, const QVariantMap &r) {
            if (code != 0)
                return;
            const auto bound = qdbus_cast<QList<PortalShortcut>>(r.value(QStringLiteral("shortcuts")));
            for (const PortalShortcut &s : bound)
                if (s.id == m_switcher->objectName())
                    m_portalKeys = s.options.value(QStringLiteral("trigger_description")).toString();
            m_switcherMenu->setText(m_s->t(QStringLiteral("Quick switcher")) + QLatin1Char('\t') + switcherShortcut());
            Q_EMIT switcherShortcutChanged();
        });
    });
}

void Desktop::portalActivated(const QDBusObjectPath &session, const QString &id, qulonglong, const QVariantMap &)
{
    if (session.path() == m_portalSession && id == m_switcher->objectName())
        m_switcher->trigger();
}

// Autostart for the Flatpak (the Background portal writes the entry) and the AppImage (an entry that runs $APPIMAGE),
// set up once, on the first start. install.sh and the system package set up their own. An entry that is already
// there (another install's) stays; one the person removed stays removed.
void Desktop::ensureAutostart()
{
    const QString appimage = qEnvironmentVariable("APPIMAGE");
    if (appimage.isEmpty() && !sandboxed())
        return;
    QSettings st; // ~/.config/agent-board/agent-board.conf (the Flatpak's own config folder in the sandbox)
    const QString key = QStringLiteral("autostartSet");
    if (sandboxed()) {
        if (st.value(key).toBool())
            return;
        st.setValue(key, true);
        const QString host = qEnvironmentVariable("HOST_XDG_CONFIG_HOME", QDir::homePath() + QStringLiteral("/.config"));
        if (QProcess::execute(QStringLiteral("flatpak-spawn"), {QStringLiteral("--host"), QStringLiteral("test"), QStringLiteral("-e"),
                                                                host + QStringLiteral("/autostart/dev.hfps.agent-board.desktop")}) == 0)
            return;
        const QVariantMap opts{{QStringLiteral("reason"), m_s->t(QStringLiteral("Orca Agents"))},
                               {QStringLiteral("autostart"), true},
                               {QStringLiteral("commandline"), QStringList{QStringLiteral("agent-board"), QStringLiteral("--hidden")}}};
        PortalRequest::call(this, QStringLiteral("org.freedesktop.portal.Background"), QStringLiteral("RequestBackground"), {QString(), opts}, nullptr);
        return;
    }
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/autostart");
    QFile f(dir + QStringLiteral("/dev.hfps.agent-board.desktop"));
    const QString exec = QStringLiteral("Exec=\"%1\" --hidden").arg(appimage);
    QString text;
    if (f.exists()) {
        // Ours from an earlier start: follow the AppImage when it moved or a new version replaced it.
        if (!f.open(QIODevice::ReadOnly))
            return;
        text = QString::fromUtf8(f.readAll());
        f.close();
        if (!text.contains(QLatin1String("X-AgentBoard-AppImage=true")) || text.contains(exec + QLatin1Char('\n')))
            return;
        text.replace(QRegularExpression(QStringLiteral("^Exec=.*$"), QRegularExpression::MultilineOption), exec);
    } else {
        if (st.value(key).toBool())
            return;
        text = QStringLiteral("[Desktop Entry]\nType=Application\nName=Orca Agents\n") + exec
            + QStringLiteral("\nIcon=dev.hfps.agent-board\nX-KDE-autostart-phase=2\nX-AgentBoard-AppImage=true\n");
    }
    st.setValue(key, true);
    QDir().mkpath(dir);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        f.write(text.toUtf8());
}

QKeySequence Desktop::defaultSwitcherKeys()
{
    // Meta+Space when nobody else holds it (our own earlier registration does not count).
    const QKeySequence meta(Qt::META | Qt::Key_Space);
    const QList<KGlobalShortcutInfo> holders = KGlobalAccel::globalShortcutsByKey(meta);
    const bool free = std::all_of(holders.begin(), holders.end(), [](const KGlobalShortcutInfo &i) {
        return i.componentUniqueName() == QLatin1String("agent-board");
    });
    if (free)
        return meta;
    return QKeySequence(Qt::ALT | Qt::Key_Space);
}

QString Desktop::switcherShortcut() const
{
    if (!m_kglobalaccel)
        return m_portalKeys.isEmpty() ? m_s->t(QStringLiteral("none")) : m_portalKeys;
    const QList<QKeySequence> keys = KGlobalAccel::self()->shortcut(m_switcher);
    return keys.isEmpty() ? m_s->t(QStringLiteral("none")) : keys.first().toString(QKeySequence::NativeText);
}

// Settings › Global shortcut off frees the keys (kept in our own settings to put them back when it is on again).
void Desktop::applySwitcherEnabled()
{
    const bool on = m_bridge->settings().value(QStringLiteral("values")).toMap().value(QStringLiteral("switcherEnabled"), true).toBool();
    if (on == m_switcherOn)
        return;
    m_switcherOn = on;
    if (!m_kglobalaccel)
        return; // the portal's shortcut stays bound; it does nothing while off
    QSettings st; // ~/.config/agent-board/agent-board.conf
    if (!on) {
        const QList<QKeySequence> keys = KGlobalAccel::self()->shortcut(m_switcher);
        if (!keys.isEmpty())
            st.setValue(QStringLiteral("switcherKeys"), keys.first().toString(QKeySequence::PortableText));
        KGlobalAccel::self()->setShortcut(m_switcher, {}, KGlobalAccel::NoAutoloading);
    } else {
        const QString saved = st.value(QStringLiteral("switcherKeys")).toString();
        const QKeySequence keys = saved.isEmpty() ? defaultSwitcherKeys() : QKeySequence::fromString(saved, QKeySequence::PortableText);
        KGlobalAccel::self()->setShortcut(m_switcher, {keys}, KGlobalAccel::NoAutoloading);
    }
    m_switcherMenu->setText(m_s->t(QStringLiteral("Quick switcher")) + QLatin1Char('\t') + switcherShortcut());
    Q_EMIT switcherShortcutChanged();
}

// The app's glyph with the count in a badge (Plasma's tray draws icons only, no text).
QIcon Desktop::trayIcon(int count) const
{
    QIcon icon;
    // The Mac menu bar's glyph, in the text colour of Plasma's colour scheme (the panel follows it).
    QFile svg(QStringLiteral(":/icons/glyph.svg"));
    if (!svg.open(QIODevice::ReadOnly))
        return {};
    QByteArray data = svg.readAll();
    data.replace("currentColor", QApplication::palette().color(QPalette::WindowText).name().toLatin1());
    QSvgRenderer glyph(data);
    glyph.setViewBox(QRectF(22, 22, 84, 84)); // the glyph's ink (0.6 of its 128 box), filling the tray icon like the Mac menu bar's
    for (int size : {16, 22, 24, 32, 48, 64}) {
        QPixmap pm(size, size);
        pm.fill(Qt::transparent);
        QPainter p(&pm);
        p.setRenderHint(QPainter::Antialiasing);
        glyph.render(&p, QRectF(0, 0, size, size));
        if (count > 0) {
            const QString text = count > 99 ? QStringLiteral("99") : QString::number(count);
            const qreal h = size * 0.58;
            const qreal w = qMax(h, h * 0.62 * text.size() + h * 0.4);
            const QRectF badge(size - w, size - h, w, h);
            p.setPen(Qt::NoPen);
            p.setBrush(QColor(0xf9, 0x73, 0x16));
            p.drawRoundedRect(badge, h / 2, h / 2);
            QFont f = p.font();
            f.setBold(true);
            f.setPixelSize(int(h * 0.78));
            p.setFont(f);
            p.setPen(Qt::white);
            p.drawText(badge, Qt::AlignCenter, text);
        }
        p.end();
        icon.addPixmap(pm);
    }
    return icon;
}

void Desktop::updateTray()
{
    const QVariantMap t = m_bridge->tray();
    const int count = t.value(QStringLiteral("count")).toInt();
    if (count != m_count) {
        m_count = count;
        m_tray->setIconByPixmap(trayIcon(count));
    }
    const QString tip = t.value(QStringLiteral("tooltip"), QStringLiteral("Orca Agents")).toString();
    m_tray->setToolTip(QStringLiteral("dev.hfps.agent-board"), QStringLiteral("Orca Agents"), tip);
    const QString header = t.value(QStringLiteral("header")).toString();
    m_header->setText(header.isEmpty() ? QStringLiteral("Orca Agents") : header);
}

bool Desktop::eventFilter(QObject *o, QEvent *e)
{
    if (o == qApp && e->type() == QEvent::ApplicationPaletteChange) {
        m_count = -1;
        updateTray();
    }
    return false;
}

void Desktop::copy(const QString &text)
{
    QApplication::clipboard()->setText(text);
}

void Desktop::openUrl(const QString &url)
{
    QDesktopServices::openUrl(QUrl(url));
}

void Desktop::openShortcutSettings()
{
    if (sandboxed()) {
        QProcess::startDetached(QStringLiteral("flatpak-spawn"), {QStringLiteral("--host"), QStringLiteral("systemsettings"), QStringLiteral("kcm_keys")});
        return;
    }
    if (!QProcess::startDetached(QStringLiteral("systemsettings"), {QStringLiteral("kcm_keys")}))
        QProcess::startDetached(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_keys")});
}

void Desktop::raiseOrca()
{
    // A one-shot KWin script: activate Orca's window (resource class `orca-ide`, or a desktop file named orca*).
    static const QByteArray script = R"(
var ws = workspace.windowList();
for (var i = 0; i < ws.length; i++) {
    var w = ws[i];
    var cls = String(w.resourceClass || "");
    var desk = String(w.desktopFileName || "");
    if (cls === "orca-ide" || cls === "orca" || desk.indexOf("orca") === 0) {
        if (w.minimized) w.minimized = false;
        workspace.activeWindow = w;
        break;
    }
}
)";
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    const QString path = dir + QStringLiteral("/agent-board-raise-orca.js");
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return;
    f.write(script);
    f.close();
    QDBusInterface kwin(QStringLiteral("org.kde.KWin"), QStringLiteral("/Scripting"), QStringLiteral("org.kde.kwin.Scripting"));
    if (!kwin.isValid())
        return;
    const QString name = QStringLiteral("agent-board-raise-orca");
    kwin.call(QStringLiteral("unloadScript"), name);
    QDBusReply<int> id = kwin.call(QStringLiteral("loadScript"), path, name);
    if (!id.isValid() || id.value() < 0)
        return;
    QDBusInterface s(QStringLiteral("org.kde.KWin"), QStringLiteral("/Scripting/Script%1").arg(id.value()), QStringLiteral("org.kde.kwin.Script"));
    s.call(QStringLiteral("run"));
    kwin.call(QStringLiteral("unloadScript"), name);
}

void Desktop::quit()
{
    QApplication::quit();
}

#include "desktop.moc"
