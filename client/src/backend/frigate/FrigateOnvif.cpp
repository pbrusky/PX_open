#include "FrigateOnvif.h"
#include "HttpAuth.h"

#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QNetworkRequest>
#include <QUrlQuery>
#include <QNetworkReply>
#include <QSslConfiguration>
#include <QSslSocket>

FrigateOnvif::FrigateOnvif(QObject* parent)
    : QObject(parent),
      m_net(new QNetworkAccessManager(this)),
      m_progressTimer(new QTimer(this))
{
    HttpAuth::install(m_net, this);
    m_progressTimer->setInterval(750);
    connect(m_progressTimer, &QTimer::timeout, this, &FrigateOnvif::pollOnvifProgress);
}

void FrigateOnvif::setModuleServer(const QString& server)
{
    m_moduleServer = server;
}

QVariantList FrigateOnvif::getOnvifProgress() const
{
    return m_onvifProgress;
}

static QVariantList onvifDevicesFromJson(const QJsonObject& doc)
{
    QVariantList finalList;
    const QJsonArray arr = doc.value("devices").toArray();
    for (const QJsonValue& v : arr) {
        QJsonObject o = v.toObject();
        QVariantMap dev;
        dev["address"]      = o.value("address").toString();
        dev["manufacturer"] = o.value("manufacturer").toString();
        dev["model"]        = o.value("model").toString();
        dev["username"]     = o.value("username").toString();
        dev["password"]     = o.value("password").toString();
        dev["rtsp"]         = o.value("rtsp").toString();
        finalList.append(dev);
    }
    return finalList;
}

//
// ⭐ ONVIF DISCOVERY (silent, job based)
//
void FrigateOnvif::discoverOnvif(const QString& username, const QString& password)
{
    if (m_moduleServer.isEmpty()) {
        emit onvifDevicesDiscovered(QVariantList());
        return;
    }

    m_progressTimer->stop();
    m_onvifJobId.clear();
    m_onvifProgress.clear();

    const QUrl url(m_moduleServer + "/api/onvifDiscover");

    QNetworkRequest req(url);
    req.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");

    QSslConfiguration ssl = QSslConfiguration::defaultConfiguration();
    ssl.setPeerVerifyMode(QSslSocket::VerifyNone);
    ssl.setProtocol(QSsl::TlsV1_2OrLater);
    req.setSslConfiguration(ssl);

    QJsonObject obj;
    obj["username"] = username;
    obj["password"] = password;

    QNetworkReply* reply = m_net->post(req, QJsonDocument(obj).toJson());

    connect(reply, &QNetworkReply::sslErrors, reply,
            [reply](const QList<QSslError>&) {
        reply->ignoreSslErrors();
    });

    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        if (reply->error() != QNetworkReply::NoError) {
            reply->deleteLater();
            emit onvifDevicesDiscovered(QVariantList());
            return;
        }

        const QByteArray data = reply->readAll();
        reply->deleteLater();

        const QJsonDocument doc = QJsonDocument::fromJson(data);
        if (!doc.isObject()) {
            emit onvifDevicesDiscovered(QVariantList());
            return;
        }

        const QJsonObject obj = doc.object();
        const QString jobId = obj.value("jobId").toString();
        if (!jobId.isEmpty()) {
            m_onvifJobId = jobId;
            m_polling = false;
            m_progressTimer->start();
            pollOnvifProgress();
            return;
        }

        // Older servers return devices directly.
        emit onvifDevicesDiscovered(onvifDevicesFromJson(obj));
    });
}

void FrigateOnvif::pollOnvifProgress()
{
    if (m_moduleServer.isEmpty() || m_onvifJobId.isEmpty() || m_polling)
        return;

    QUrl url(m_moduleServer + "/api/onvifProgress");
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("jobId"), m_onvifJobId);
    url.setQuery(query);

    QNetworkRequest req(url);
    QSslConfiguration ssl = QSslConfiguration::defaultConfiguration();
    ssl.setPeerVerifyMode(QSslSocket::VerifyNone);
    ssl.setProtocol(QSsl::TlsV1_2OrLater);
    req.setSslConfiguration(ssl);

    m_polling = true;
    QNetworkReply* reply = m_net->get(req);
    const QString jobId = m_onvifJobId;

    connect(reply, &QNetworkReply::sslErrors, reply,
            [reply](const QList<QSslError>&) { reply->ignoreSslErrors(); });

    connect(reply, &QNetworkReply::finished, this, [this, reply, jobId]() {
        m_polling = false;
        if (jobId != m_onvifJobId) {
            reply->deleteLater();
            return;
        }

        if (reply->error() != QNetworkReply::NoError) {
            reply->deleteLater();
            m_progressTimer->stop();
            m_onvifJobId.clear();
            emit onvifError(reply->errorString());
            return;
        }

        const QByteArray data = reply->readAll();
        reply->deleteLater();

        const QJsonDocument doc = QJsonDocument::fromJson(data);
        if (!doc.isObject()) {
            m_progressTimer->stop();
            m_onvifJobId.clear();
            emit onvifDevicesDiscovered(QVariantList());
            return;
        }

        const QJsonObject obj = doc.object();
        QVariantList progress;
        const QJsonArray lines = obj.value("progress").toArray();
        for (const QJsonValue& line : lines)
            progress.append(line.toString());
        m_onvifProgress = progress;
        emit onvifProgress(progress);

        if (obj.value("status").toString() != QStringLiteral("running")) {
            m_progressTimer->stop();
            m_onvifJobId.clear();
            const QString error = obj.value("error").toString();
            if (!error.isEmpty())
                emit onvifError(error);
            else
                emit onvifDevicesDiscovered(onvifDevicesFromJson(obj));
        }
    });
}

//
// ⭐ GET RTSP FROM ONVIF (silent)
//
void FrigateOnvif::getRtsp(const QString& ip, const QString& username, const QString& password)
{
    if (m_moduleServer.isEmpty()) {
        emit rtspResolved("");
        return;
    }

    const QUrl url(m_moduleServer + "/api/getRtsp");

    QNetworkRequest req(url);
    req.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");

    QSslConfiguration ssl = QSslConfiguration::defaultConfiguration();
    ssl.setPeerVerifyMode(QSslSocket::VerifyNone);
    ssl.setProtocol(QSsl::TlsV1_2OrLater);
    req.setSslConfiguration(ssl);

    QJsonObject obj;
    obj["ip"] = ip;
    obj["username"] = username;
    obj["password"] = password;

    QNetworkReply* reply = m_net->post(req, QJsonDocument(obj).toJson());

    connect(reply, &QNetworkReply::sslErrors, reply,
            [reply](const QList<QSslError>&) {
        reply->ignoreSslErrors();
    });

    connect(reply, &QNetworkReply::finished, this, [this, reply]() {

        QByteArray data = reply->readAll();
        reply->deleteLater();

        QJsonDocument doc = QJsonDocument::fromJson(data);
        if (!doc.isObject()) {
            emit rtspResolved("");
            return;
        }

        QString rtsp = doc.object().value("rtsp").toString();
        emit rtspResolved(rtsp);
    });
}
