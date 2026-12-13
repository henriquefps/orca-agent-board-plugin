#pragma once

#include <QHash>
#include <QObject>
#include <QVariantList>

// The interface's own words, from the same Localizable.strings files the engine and the Mac app use (keys are the
// English texts). pt-BR when LC_ALL / LC_MESSAGES / LANG starts with "pt", English otherwise.
class Strings : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString language READ language CONSTANT)

public:
    explicit Strings(QObject *parent = nullptr);

    /// `AGENT_BOARD_STRINGS`, else `<prefix>/share/agent-board/strings`, else the source tree's `mac/resources`.
    static QString directory();
    /// The folder of the running binary, through symlinks (an AppImage's AppRun starts it through one).
    static QString binDir();
    static QString languageFromEnvironment();
    void load(const QString &dir, const QString &language);
    static QHash<QString, QString> parse(const QString &text);

    QString language() const { return m_language; }
    /// The text for `key` with `%@` / `%d` filled from `args` in order.
    Q_INVOKABLE QString t(const QString &key, const QVariantList &args = {}) const;
    static QString format(const QString &pattern, const QVariantList &args);

private:
    QHash<QString, QString> m_table;
    QString m_language = QStringLiteral("en");
};
