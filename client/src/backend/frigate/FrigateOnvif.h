#ifndef FRIGATEONVIF_H
#define FRIGATEONVIF_H

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QNetworkAccessManager>
#include <QTimer>

class FrigateOnvif : public QObject
{
    Q_OBJECT

public:
    explicit FrigateOnvif(QObject* parent = nullptr);

    void setModuleServer(const QString& server);

    void discoverOnvif(const QString& username, const QString& password);
    QVariantList getOnvifProgress() const;

    void getRtsp(const QString& ip, const QString& username, const QString& password);

signals:
    void onvifDevicesDiscovered(QVariantList devices);
    void onvifProgress(QVariantList devices);
    void rtspResolved(QString rtsp);

    // ⭐ REQUIRED BY FrigateAPI.cpp
    void onvifError(QString message);

private:
    void pollOnvifProgress();

    QString m_moduleServer;
    QNetworkAccessManager* m_net;
    QTimer* m_progressTimer = nullptr;
    QString m_onvifJobId;
    bool m_polling = false;

    QVariantList m_onvifProgress;
};

#endif
