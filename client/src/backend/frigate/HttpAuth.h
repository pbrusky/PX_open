#pragma once

#include <QObject>
#include <QString>

class QNetworkAccessManager;
class QNetworkReply;
class QAuthenticator;

// Single-server HTTP Basic credentials shared by all Frigate network clients.
class HttpAuth
{
public:
    static void setCredentials(const QString& user, const QString& password);
    static void install(QNetworkAccessManager* net, QObject* context);

private:
    static QString s_user;
    static QString s_password;
};
