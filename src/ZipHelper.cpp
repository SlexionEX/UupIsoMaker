#include "ZipHelper.h"

#include <QProcess>
#include <QDir>
#include <QFileInfo>

bool ZipHelper::extract(const QString &zipPath, const QString &destDir, QString *error)
{
    if (!QFileInfo::exists(zipPath)) {
        if (error) *error = QStringLiteral("脚本包不存在：%1").arg(zipPath);
        return false;
    }

    QDir().mkpath(destDir);

    // Single quotes are escaped for PowerShell; rejection is simpler and
    // safer because our own generated paths never contain them anyway.
    if (zipPath.contains(QLatin1Char('\'')) || destDir.contains(QLatin1Char('\''))) {
        if (error) *error = QStringLiteral("路径不能包含单引号");
        return false;
    }

    const QString script = QStringLiteral(
        "$ErrorActionPreference='Stop'; "
        "Expand-Archive -LiteralPath '%1' -DestinationPath '%2' -Force")
        .arg(zipPath, destDir);

    QProcess p;
    p.start(QStringLiteral("powershell.exe"),
            QStringList() << QStringLiteral("-NoProfile")
                          << QStringLiteral("-ExecutionPolicy") << QStringLiteral("Bypass")
                          << QStringLiteral("-Command") << script);
    if (!p.waitForStarted(10000)) {
        if (error) *error = QStringLiteral("无法启动 PowerShell：%1").arg(p.errorString());
        return false;
    }
    if (!p.waitForFinished(120000)) {
        p.kill();
        p.waitForFinished();
        if (error) *error = QStringLiteral("解压超时");
        return false;
    }

    if (p.exitCode() != 0) {
        const QString err = QString::fromLocal8Bit(p.readAllStandardError()).trimmed();
        if (error) *error = QStringLiteral("解压失败：%1").arg(err.isEmpty()
                                  ? QStringLiteral("PowerShell 返回 %1").arg(p.exitCode()) : err);
        return false;
    }
    return true;
}
