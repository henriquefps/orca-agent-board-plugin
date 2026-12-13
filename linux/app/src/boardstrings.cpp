#include "boardstrings.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>

Strings::Strings(QObject *parent)
    : QObject(parent)
{
}

QString Strings::languageFromEnvironment()
{
    for (const char *k : {"LC_ALL", "LC_MESSAGES", "LANG"}) {
        const QString v = qEnvironmentVariable(k);
        if (!v.isEmpty())
            return v.startsWith(QLatin1String("pt")) ? QStringLiteral("pt-BR") : QStringLiteral("en");
    }
    return QStringLiteral("en");
}

QString Strings::binDir()
{
    const QString real = QFileInfo(QStringLiteral("/proc/self/exe")).canonicalPath();
    return real.isEmpty() ? QCoreApplication::applicationDirPath() : real;
}

QString Strings::directory()
{
    const QString env = qEnvironmentVariable("AGENT_BOARD_STRINGS");
    if (!env.isEmpty())
        return env;
    const QString app = binDir();
    const QString installed = QDir::cleanPath(app + QStringLiteral("/../share/agent-board/strings"));
    if (QFileInfo::exists(installed))
        return installed;
#ifdef AGENT_BOARD_SOURCE_DIR
    return QStringLiteral(AGENT_BOARD_SOURCE_DIR "/../../mac/resources");
#else
    return {};
#endif
}

QHash<QString, QString> Strings::parse(const QString &text)
{
    QHash<QString, QString> out;
    // "key" = "value"; with \" \\ \n escapes; /* */ and // comments are skipped.
    auto readQuoted = [&text](qsizetype &i) -> QString {
        QString s;
        ++i;
        while (i < text.size() && text.at(i) != QLatin1Char('"')) {
            QChar c = text.at(i);
            if (c == QLatin1Char('\\') && i + 1 < text.size()) {
                const QChar n = text.at(++i);
                c = n == QLatin1Char('n') ? QLatin1Char('\n') : n == QLatin1Char('t') ? QLatin1Char('\t') : n;
            }
            s.append(c);
            ++i;
        }
        ++i;
        return s;
    };
    qsizetype i = 0;
    while (i < text.size()) {
        const QChar c = text.at(i);
        if (c == QLatin1Char('/') && i + 1 < text.size() && text.at(i + 1) == QLatin1Char('*')) {
            const qsizetype end = text.indexOf(QLatin1String("*/"), i + 2);
            i = end < 0 ? text.size() : end + 2;
        } else if (c == QLatin1Char('/') && i + 1 < text.size() && text.at(i + 1) == QLatin1Char('/')) {
            const qsizetype end = text.indexOf(QLatin1Char('\n'), i);
            i = end < 0 ? text.size() : end + 1;
        } else if (c == QLatin1Char('"')) {
            const QString key = readQuoted(i);
            while (i < text.size() && text.at(i) != QLatin1Char('"'))
                ++i;
            if (i >= text.size())
                break;
            out.insert(key, readQuoted(i));
        } else {
            ++i;
        }
    }
    return out;
}

void Strings::load(const QString &dir, const QString &language)
{
    m_language = language;
    m_table.clear();
    if (language == QLatin1String("en") || dir.isEmpty())
        return;
    QFile f(dir + QLatin1Char('/') + language + QStringLiteral(".lproj/Localizable.strings"));
    if (f.open(QIODevice::ReadOnly))
        m_table = parse(QString::fromUtf8(f.readAll()));
}

QString Strings::format(const QString &pattern, const QVariantList &args)
{
    QString out;
    int next = 0;
    for (qsizetype i = 0; i < pattern.size(); ++i) {
        const QChar c = pattern.at(i);
        if (c == QLatin1Char('%') && i + 1 < pattern.size()) {
            const QChar n = pattern.at(i + 1);
            if (n == QLatin1Char('%')) {
                out.append(QLatin1Char('%'));
                ++i;
                continue;
            }
            if (n == QLatin1Char('@') || n == QLatin1Char('d')) {
                out.append(next < args.size() ? args.at(next).toString() : QString());
                ++next;
                ++i;
                continue;
            }
        }
        out.append(c);
    }
    return out;
}

QString Strings::t(const QString &key, const QVariantList &args) const
{
    return format(m_table.value(key, key), args);
}
