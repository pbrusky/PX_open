#include "HttpAuth.h"

#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QAuthenticator>

QString HttpAuth::s_user;
QString HttpAuth::s_password;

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
