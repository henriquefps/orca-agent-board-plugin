#pragma once

#include <QAction>
#include <QKeySequence>
#include <QObject>
#include <QPointer>
#include <QVariantMap>

class Bridge;
class Strings;
class KStatusNotifierItem;
class QMenu;

// The Plasma side of the board: the tray item (KStatusNotifierItem), the global quick switcher shortcut
// (KGlobalAccel), needs-you notifications (KNotification), the clipboard, and raising Orca's window.
class Desktop : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString switcherShortcut READ switcherShortcut NOTIFY switcherShortcutChanged)

public:
    Desktop(Bridge *bridge, Strings *strings, QObject *parent = nullptr);

    QString switcherShortcut() const;

    Q_INVOKABLE void copy(const QString &text);
    Q_INVOKABLE void openUrl(const QString &url);
    /// System Settings › Shortcuts, where the switcher's keys are changed.
    Q_INVOKABLE void openShortcutSettings();
    /// Brings Orca's window to the front (KWin scripting: Wayland lets no client raise another one).
    Q_INVOKABLE void raiseOrca();
    Q_INVOKABLE void quit();

    /// The first free of Meta+Space and Alt+Space (the default the shortcut is registered with).
    static QKeySequence defaultSwitcherKeys();

Q_SIGNALS:
    void showBoardRequested();
    /// Open the quick switcher, with the row `selectKey` selected when it is not empty.
    void switcherRequested(const QString &selectKey);
    void settingsRequested();
    void switcherShortcutChanged();

protected:
    bool eventFilter(QObject *o, QEvent *e) override;

private:
    void updateTray();
    void applySwitcherEnabled();
    QIcon trayIcon(int count) const;

    Bridge *m_bridge;
    Strings *m_s;
    KStatusNotifierItem *m_tray;
    QMenu *m_menu;
    QAction *m_header;
    QAction *m_switcherMenu;
    QAction *m_switcher;
    int m_count = -1;
    bool m_switcherOn = true;
};
