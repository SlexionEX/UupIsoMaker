#include "BuildWorker.h"

#include "ZipHelper.h"

#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>

BuildWorker::BuildWorker(QObject *parent)
    : QObject(parent)
{
    m_process = new QProcess(this);
    m_process->setProcessChannelMode(QProcess::MergedChannels);
    // The official cmd脚本 contains `pause` on error paths. Feeding it a null
    // stdin makes those pauses return immediately instead of hanging forever.
    m_process->setStandardInputFile(QProcess::nullDevice());

    connect(m_process, &QProcess::readyReadStandardOutput, this, &BuildWorker::onReadyStdout);
    connect(m_process, &QProcess::readyReadStandardError, this, &BuildWorker::onReadyStderr);
    connect(m_process, &QProcess::finished, this, &BuildWorker::onProcessFinished);
}

BuildWorker::~BuildWorker()
{
    if (m_process && m_process->state() != QProcess::NotRunning)
        cancel();
}

bool BuildWorker::isRunning() const
{
    return m_process && m_process->state() != QProcess::NotRunning;
}

void BuildWorker::start(const QString &zipPath, const QString &workDir)
{
    m_cancelled = false;
    m_converting = false;
    m_workDir = workDir;

    if (workDir.contains(QLatin1Char(' '))) {
        emit finished(false, QStringLiteral("工作目录不能包含空格（官方转换脚本的硬限制）：%1").arg(workDir), QString());
        return;
    }

    emit stageChanged(QStringLiteral("解压脚本包"));
    emit logLine(QStringLiteral("工作目录：%1").arg(workDir));

    QString err;
    if (!ZipHelper::extract(zipPath, workDir, &err)) {
        emit finished(false, err, QString());
        return;
    }

    // The official UUP dump package ships a Windows .cmd and a Linux .sh;
    // pick whichever this platform can actually run.
#ifdef Q_OS_WIN
    const QString cmd = QDir(workDir).filePath(QStringLiteral("uup_download_windows.cmd"));
    if (!QFileInfo::exists(cmd)) {
        emit finished(false, QStringLiteral("脚本包缺少 uup_download_windows.cmd"), QString());
        return;
    }
    emit stageChanged(QStringLiteral("拉取 UUP 文件"));
    emit logLine(QStringLiteral("启动官方脚本（管理员权限已由程序清单继承）…"));
    m_process->setWorkingDirectory(workDir);
    m_process->start(QStringLiteral("cmd.exe"),
                     QStringList() << QStringLiteral("/c") << QStringLiteral("uup_download_windows.cmd"));
#else
    const QString linuxScript = QDir(workDir).filePath(QStringLiteral("uup_download_linux.sh"));
    if (!QFileInfo::exists(linuxScript)) {
        emit finished(false, QStringLiteral("脚本包缺少 uup_download_linux.sh"), QString());
        return;
    }
    emit stageChanged(QStringLiteral("拉取 UUP 文件"));
    emit logLine(QStringLiteral("启动官方 Linux 脚本（需要 root 权限转换镜像）…"));
    m_process->setWorkingDirectory(workDir);
    m_process->start(QStringLiteral("bash"),
                     QStringList() << QStringLiteral("./uup_download_linux.sh"));
#endif

    if (!m_process->waitForStarted(15000)) {
        emit finished(false, QStringLiteral("无法启动转换脚本：%1").arg(m_process->errorString()), QString());
    }
}

void BuildWorker::cancel()
{
    if (!m_process || m_process->state() == QProcess::NotRunning) return;
    m_cancelled = true;
    emit logLine(QStringLiteral("正在终止转换进程 …"));
    // Kill the whole process tree: the script spawns aria2c / powershell.
    QProcess killer;
#ifdef Q_OS_WIN
    killer.start(QStringLiteral("taskkill.exe"),
                 QStringList() << QStringLiteral("/F") << QStringLiteral("/T")
                               << QStringLiteral("/PID") << QString::number(m_process->processId()));
#else
    // No taskkill on Linux. pkill -P takes out the direct children (aria2c is
    // started in the foreground by the shell script), then the shell itself is
    // killed below. If pkill is missing the kill() still stops the shell.
    killer.start(QStringLiteral("pkill"),
                 QStringList() << QStringLiteral("-TERM") << QStringLiteral("-P")
                               << QString::number(m_process->processId()));
#endif
    killer.waitForFinished(5000);
    m_process->kill();
    m_process->waitForFinished(5000);
}

void BuildWorker::onReadyStdout()
{
    const QByteArray data = m_process->readAllStandardOutput();
    // The official scripts are OEM/GBK-flavoured on Chinese Windows, but plain
    // UTF-8 on Linux.
#ifdef Q_OS_WIN
    const QString text = QString::fromLocal8Bit(data);
#else
    const QString text = QString::fromUtf8(data);
#endif
    for (const QString &line : text.split(QLatin1Char('\n'), Qt::SkipEmptyParts))
        handleLine(line.trimmed());
}

void BuildWorker::onReadyStderr()
{
    const QByteArray data = m_process->readAllStandardError();
#ifdef Q_OS_WIN
    const QString text = QString::fromLocal8Bit(data);
#else
    const QString text = QString::fromUtf8(data);
#endif
    for (const QString &line : text.split(QLatin1Char('\n'), Qt::SkipEmptyParts))
        handleLine(line.trimmed());
}

void BuildWorker::handleLine(const QString &line)
{
    if (line.isEmpty()) return;
    emit logLine(line);

    const QString lower = line.toLower();

    if (!m_converting && (lower.contains(QStringLiteral("convert-uup.cmd")) ||
                          lower.contains(QStringLiteral("convert-uup.sh")) ||
                          lower.contains(QStringLiteral("applying image")) ||
                          lower.contains(QStringLiteral("installing ")))) {
        m_converting = true;
        emit stageChanged(QStringLiteral("转换为 ISO"));
        return;
    }
    if (lower.contains(QStringLiteral("extracting uup converter"))) {
        emit stageChanged(QStringLiteral("准备转换工具"));
    } else if (lower.contains(QStringLiteral("downloading the uup set")) ||
               lower.contains(QStringLiteral("downloading microsoft store apps"))) {
        emit stageChanged(QStringLiteral("拉取 UUP 文件（可能数 GB）"));
    } else if (lower.contains(QStringLiteral("image successfully created")) ||
               lower.contains(QStringLiteral("iso created"))) {
        emit stageChanged(QStringLiteral("生成 ISO"));
    }
}

QString BuildWorker::findIso() const
{
    if (m_workDir.isEmpty()) return QString();

    QString newest;
    qint64 newestTime = 0;
    QDirIterator it(m_workDir, QStringList() << QStringLiteral("*.iso"),
                    QDir::Files, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QString path = it.next();
        const qint64 t = QFileInfo(path).lastModified().toMSecsSinceEpoch();
        if (t >= newestTime) {
            newestTime = t;
            newest = path;
        }
    }
    return newest;
}

void BuildWorker::onProcessFinished(int exitCode, QProcess::ExitStatus status)
{
    if (m_cancelled) {
        emit stageChanged(QStringLiteral("已取消"));
        emit finished(false, QStringLiteral("已取消"), QString());
        return;
    }

    const QString iso = findIso();
    if (!iso.isEmpty()) {
        emit stageChanged(QStringLiteral("完成"));
        emit finished(true, QStringLiteral("ISO 已生成：%1").arg(iso), iso);
        return;
    }

    const QString hint = (status != QProcess::NormalExit)
        ? QStringLiteral("转换进程异常退出")
        : QStringLiteral("转换脚本退出码 %1（未找到 ISO）").arg(exitCode);
    emit stageChanged(QStringLiteral("失败"));
    emit finished(false, hint + QStringLiteral("。请查看日志末尾；常见原因是网络中断、磁盘空间不足或 UUP 文件已被微软下架。"), QString());
}
