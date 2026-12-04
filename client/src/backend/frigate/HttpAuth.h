#pragma once

#include <QObject>
#include <QString>

class QNetworkAccessManager;
class QNetworkReply;
class QAuthenticator;

#include <QNetworkAccessManager>

// QNetworkAccessManager that accepts self-signed certificates (common with
// Frigate's built-in HTTPS) and applies the shared credentials on challenge.
class AuthNetworkAccessManager : public QNetworkAccessManager
{
public:
    explicit AuthNetworkAccessManager(QObject* parent = nullptr);

protected:
    QNetworkReply* createRequest(Operation op, const QNetworkRequest& req,
                                 QIODevice* outgoingData = nullptr) override;
};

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
