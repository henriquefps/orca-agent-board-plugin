#include "engineprocess.h"

#include <QDebug>

EngineProcess::EngineProcess(const QString &program, const QStringList &args, QObject *parent)
    : QObject(parent)
    , m_program(program)
    , m_args(args)
{
    m_restart.setSingleShot(true);
    connect(&m_restart, &QTimer::timeout, this, &EngineProcess::launch);
}

EngineProcess::~EngineProcess()
{
    stop();
}

int EngineProcess::backoffMs(int attempt)
{
    int ms = 500;
    for (int i = 0; i < attempt && ms < 30000; ++i)
        ms *= 2;
    return qMin(ms, 30000);
}

void EngineProcess::start()
{
    m_stopping = false;
    launch();
}

void EngineProcess::launch()
{
    if (m_proc) {
        m_proc->disconnect(this);
        m_proc->deleteLater();
    }
    m_buffer.clear();
    m_proc = new QProcess(this);
    m_proc->setProcessChannelMode(QProcess::ForwardedErrorChannel);
    connect(m_proc, &QProcess::readyReadStandardOutput, this, &EngineProcess::readOut);
    connect(m_proc, &QProcess::finished, this, &EngineProcess::finished);
    connect(m_proc, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            finished(-1, QProcess::CrashExit);
    });
    m_uptime.start();
    m_proc->start(m_program, m_args);
    if (m_proc->waitForStarted(5000))
        Q_EMIT started();
}

void EngineProcess::stop()
{
    m_stopping = true;
    m_restart.stop();
    if (!m_proc || m_proc->state() == QProcess::NotRunning)
        return;
    m_proc->write("{\"type\":\"quit\"}\n");
    m_proc->closeWriteChannel();
    if (!m_proc->waitForFinished(1500)) {
        m_proc->terminate();
        if (!m_proc->waitForFinished(1000))
            m_proc->kill();
    }
}

void EngineProcess::write(const QByteArray &line)
{
    if (!running())
        return;
    m_proc->write(line);
    if (!line.endsWith('\n'))
        m_proc->write("\n");
}

void EngineProcess::readOut()
{
    m_buffer += m_proc->readAllStandardOutput();
    qsizetype nl;
    while ((nl = m_buffer.indexOf('\n')) >= 0) {
        const QByteArray l = m_buffer.left(nl);
        m_buffer.remove(0, nl + 1);
        if (!l.trimmed().isEmpty())
            Q_EMIT line(l);
    }
}

void EngineProcess::finished(int code, QProcess::ExitStatus)
{
    if (m_stopping)
        return;
    if (m_uptime.isValid() && m_uptime.elapsed() >= m_stableMs)
        m_attempt = 0;
    const int delay = int(backoffMs(m_attempt) * m_scale);
    ++m_attempt;
    qWarning().noquote() << "agent-board: the engine exited (" << code << "), restarting in" << delay << "ms";
    Q_EMIT crashed(code, delay);
    if (!m_restart.isActive())
        m_restart.start(delay);
}
