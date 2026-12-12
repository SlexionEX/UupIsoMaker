#pragma once

#include <QObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QString>
#include <QVector>

struct BuildEntry
{
    QString uuid;
    QString title;
    QString build;
    QString arch;
    qint64  created = 0;
};

struct PackageOptions
{
    bool includeUpdates = true;
    bool cleanup        = true;
    bool netfx          = false;
    bool esd            = false;
};

class UupApi : public QObject
{
    Q_OBJECT

public:
    explicit UupApi(QObject *parent = nullptr);

    void search(const QString &keyword, bool amd64Only);
    void fetchPackage(const BuildEntry &entry,
                      const QString &language,
                      const QString &edition,
                      const PackageOptions &options,
                      const QString &zipPath);
    void cancel();

signals:
    void searchFinished(bool ok, const QString &message, const QVector<BuildEntry> &entries);
    void packageFinished(bool ok, const QString &message, const QString &zipPath);
    void progress(const QString &message);

private slots:
    void onSearchReply();
    void onPackageReply();

private:
    QString friendlyError(QNetworkReply *reply, const QByteArray &body) const;

    QNetworkAccessManager *m_manager = nullptr;
    QNetworkReply *m_activeReply = nullptr;
    bool m_isPackage = false;
    bool m_amd64Only = true;
    QString m_zipPath;
};
