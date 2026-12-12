#include "UupApi.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonValue>
#include <QNetworkRequest>
#include <QFile>
#include <QFileInfo>
#include <QDir>
#include <QUrlQuery>
#include <algorithm>

namespace {
const char *kSearchEndpoint = "https://api.uupdump.net/listid.php";
const char *kPackageEndpoint = "https://uupdump.net/get.php";
}

UupApi::UupApi(QObject *parent)
    : QObject(parent)
{
    m_manager = new QNetworkAccessManager(this);
}

void UupApi::cancel()
{
    if (m_activeReply) {
        m_activeReply->abort();
        m_activeReply->deleteLater();
        m_activeReply = nullptr;
    }
}

QString UupApi::friendlyError(QNetworkReply *reply, const QByteArray &body) const
{
    // UUP dump answers with a JSON envelope even for business errors.
    QJsonParseError pe;
    QJsonDocument doc = QJsonDocument::fromJson(body, &pe);
    if (pe.error == QJsonParseError::NoError && doc.isObject()) {
        QJsonObject response = doc.object().value(QStringLiteral("response")).toObject();
        const QString code = response.value(QStringLiteral("error")).toString();
        if (code == QStringLiteral("USER_RATE_LIMITED"))
            return QStringLiteral("UUP dump 接口限流了，请等 30 秒再试（不要连续搜索）。");
        if (code == QStringLiteral("UNSUPPORTED_COMBINATION"))
            return QStringLiteral("这个版本 + 语言 +  editions 组合不可用，换一个试试。");
        if (!code.isEmpty())
            return QStringLiteral("UUP dump 返回错误：%1").arg(code);
    }

    const QString raw = QString::fromUtf8(body.left(300));
    if (reply && reply->error() != QNetworkReply::NoError)
        return QStringLiteral("网络错误：%1").arg(reply->errorString());
    if (!raw.isEmpty())
        return QStringLiteral("无法解析响应：%1").arg(raw);
    return QStringLiteral("未知错误");
}

void UupApi::search(const QString &keyword, bool amd64Only)
{
    cancel();

    QUrl url(QString::fromLatin1(kSearchEndpoint));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("search"), keyword.trimmed().isEmpty()
                       ? QStringLiteral("Windows 11")
                       : keyword.trimmed());
    url.setQuery(q);

    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader,
                      QStringLiteral("Mozilla/5.0 SlexionUUPBuilder/1.0"));
    request.setRawHeader("Accept", "application/json");

    m_isPackage = false;
    m_amd64Only = amd64Only;
    m_activeReply = m_manager->get(request);
    connect(m_activeReply, &QNetworkReply::finished, this, &UupApi::onSearchReply);
    emit progress(QStringLiteral("正在搜索 UUP dump …"));
}

void UupApi::onSearchReply()
{
    QNetworkReply *reply = qobject_cast<QNetworkReply *>(sender());
    if (!reply) return;

    const QByteArray body = reply->readAll();
    if (m_activeReply == reply) m_activeReply = nullptr;

    if (reply->error() != QNetworkReply::NoError) {
        const QString msg = friendlyError(reply, body);
        reply->deleteLater();
        emit searchFinished(false, msg, {});
        return;
    }

    QJsonParseError pe;
    QJsonDocument doc = QJsonDocument::fromJson(body, &pe);
    reply->deleteLater();

    if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
        emit searchFinished(false, QStringLiteral("搜索结果不是合法 JSON"), {});
        return;
    }

    QJsonObject builds = doc.object()
                             .value(QStringLiteral("response")).toObject()
                             .value(QStringLiteral("builds")).toObject();

    QVector<BuildEntry> result;
    for (auto it = builds.constBegin(); it != builds.constEnd(); ++it) {
        QJsonObject o = it.value().toObject();
        BuildEntry e;
        e.uuid    = o.value(QStringLiteral("uuid")).toString();
        e.title   = o.value(QStringLiteral("title")).toString();
        e.build   = o.value(QStringLiteral("build")).toString();
        e.arch    = o.value(QStringLiteral("arch")).toString();
        e.created = static_cast<qint64>(o.value(QStringLiteral("created")).toDouble());
        if (e.uuid.isEmpty()) continue;
        if (m_amd64Only && e.arch != QStringLiteral("amd64")) continue;
        result.push_back(e);
    }

    std::sort(result.begin(), result.end(), [](const BuildEntry &a, const BuildEntry &b) {
        return a.created > b.created;
    });

    if (result.isEmpty())
        emit searchFinished(false, QStringLiteral("没有找到匹配的镜像版本"), {});
    else
        emit searchFinished(true, QStringLiteral("找到 %1 个版本").arg(result.size()), result);
}

void UupApi::fetchPackage(const BuildEntry &entry,
                          const QString &language,
                          const QString &edition,
                          const PackageOptions &options,
                          const QString &zipPath)
{
    cancel();

    QUrl url(QString::fromLatin1(kPackageEndpoint));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("id"), entry.uuid);
    q.addQueryItem(QStringLiteral("pack"), language);
    q.addQueryItem(QStringLiteral("edition"), edition);
    url.setQuery(q);

    QStringList fields;
    // autodl=2 is the official "Download and convert to ISO" mode.
    fields << QStringLiteral("autodl=2");
    if (options.includeUpdates) fields << QStringLiteral("updates=1");
    if (options.cleanup)        fields << QStringLiteral("cleanup=1");
    if (options.netfx)          fields << QStringLiteral("netfx=1");
    if (options.esd)            fields << QStringLiteral("esd=1");

    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader,
                      QStringLiteral("Mozilla/5.0 SlexionUUPBuilder/1.0"));
    request.setHeader(QNetworkRequest::ContentTypeHeader,
                      QStringLiteral("application/x-www-form-urlencoded"));

    m_isPackage = true;
    m_zipPath = zipPath;
    m_activeReply = m_manager->post(request, fields.join(QLatin1Char('&')).toUtf8());
    connect(m_activeReply, &QNetworkReply::finished, this, &UupApi::onPackageReply);
    emit progress(QStringLiteral("正在生成官方转换脚本包 …"));
}

void UupApi::onPackageReply()
{
    QNetworkReply *reply = qobject_cast<QNetworkReply *>(sender());
    if (!reply) return;

    const QByteArray body = reply->readAll();
    if (m_activeReply == reply) m_activeReply = nullptr;
    const QString zipPath = m_zipPath;

    if (reply->error() != QNetworkReply::NoError) {
        const QString msg = friendlyError(reply, body);
        reply->deleteLater();
        emit packageFinished(false, msg, QString());
        return;
    }

    // A business error comes back as JSON/HTML instead of a ZIP. Never write
    // that to disk as if it were the package.
    if (!body.startsWith("PK\x03\x04")) {
        reply->deleteLater();
        emit packageFinished(false, friendlyError(reply, body), QString());
        return;
    }
    reply->deleteLater();

    QFileInfo fi(zipPath);
    QDir().mkpath(fi.absolutePath());
    QFile file(zipPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        emit packageFinished(false, QStringLiteral("无法写入脚本包：%1").arg(file.errorString()), QString());
        return;
    }
    if (file.write(body) != body.size()) {
        file.close();
        emit packageFinished(false, QStringLiteral("脚本包写入不完整"), QString());
        return;
    }
    file.close();

    emit packageFinished(true, QStringLiteral("脚本包已生成"), zipPath);
}
