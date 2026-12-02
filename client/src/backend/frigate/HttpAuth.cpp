#include "HttpAuth.h"

#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QAuthenticator>
#include <QSslError>

QString HttpAuth::s_user;
QString HttpAuth::s_password;

AuthNetworkAccessManager::AuthNetworkAccessManager(QObject* parent)
    : QNetworkAccessManager(parent)
{
    HttpAuth::install(this, this);
}

QNetworkReply* AuthNetworkAccessManager::createRequest(
    Operation op, const QNetworkRequest& req, QIODevice* outgoingData)
{
    QNetworkReply* reply = QNetworkAccessManager::createRequest(op, req, outgoingData);
    if (reply) {
        QObject::connect(reply, &QNetworkReply::sslErrors, reply,
                         [](const QList<QSslError>&) {});
    }
    return reply;
}

void HttpAuth::setCredentials(const QString& user, const QString& password)
{
    s_user = user;
    s_password = password;
}

void HttpAuth::install(QNetworkAccessManager* net, QObject* context)
{
    if (!net || !context)
        return;

    QObject::connect(net, &QNetworkAccessManager::authenticationRequired, context,
                     [](QNetworkReply*, QAuthenticator* auth) {
        if (!auth)
            return;
        if (!s_user.isEmpty())
            auth->setUser(s_user);
        if (!s_password.isEmpty())
            auth->setPassword(s_password);
    });
}
