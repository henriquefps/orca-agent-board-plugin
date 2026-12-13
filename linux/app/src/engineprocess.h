#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QProcess>
#include <QTimer>

// The engine as a child process: JSON lines on its stdin and stdout, stderr passed through to ours. When it exits
// without being asked to, it is started again after a backoff (0.5 s, doubling, at most 30 s; back to 0.5 s once a run
// lasted a minute).
class EngineProcess : public QObject
{
    Q_OBJECT

public:
    EngineProcess(const QString &program, const QStringList &args, QObject *parent = nullptr);
    ~EngineProcess() override;

    void start();
    /// Sends `quit`, waits a moment, then kills. No restart after this.
    void stop();
    void write(const QByteArray &line);
    bool running() const { return m_proc && m_proc->state() == QProcess::Running; }

    /// The wait before restart number `attempt` (0-based).
    static int backoffMs(int attempt);
    int attempt() const { return m_attempt; }
    /// For tests: shorter runs count as stable.
    void setStableMs(int ms) { m_stableMs = ms; }
    void setBackoffScale(double s) { m_scale = s; }

Q_SIGNALS:
    void started();
    void line(const QByteArray &line);
    /// It exited on its own; a restart comes in `delayMs`.
    void crashed(int exitCode, int delayMs);

private:
    void launch();
    void readOut();
    void finished(int code, QProcess::ExitStatus status);

    QString m_program;
    QStringList m_args;
    QProcess *m_proc = nullptr;
    QByteArray m_buffer;
    QTimer m_restart;
    QElapsedTimer m_uptime;
    int m_attempt = 0;
    int m_stableMs = 60000;
    double m_scale = 1;
    bool m_stopping = false;
};
