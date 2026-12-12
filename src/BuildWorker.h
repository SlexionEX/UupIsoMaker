#pragma once

#include <QObject>
#include <QProcess>
#include <QString>

class BuildWorker : public QObject
{
    Q_OBJECT

public:
    explicit BuildWorker(QObject *parent = nullptr);
    ~BuildWorker() override;

    void start(const QString &zipPath, const QString &workDir);
    void cancel();
    bool isRunning() const;

signals:
    void logLine(const QString &line);
    void stageChanged(const QString &stage);
    void finished(bool ok, const QString &message, const QString &isoPath);

private slots:
    void onReadyStdout();
    void onReadyStderr();
    void onProcessFinished(int exitCode, QProcess::ExitStatus status);

private:
    void handleLine(const QString &line);
    QString findIso() const;

    QProcess *m_process = nullptr;
    QString m_workDir;
    bool m_cancelled = false;
    bool m_converting = false;
};
