#ifndef FRIGATETIMELINE_H
#define FRIGATETIMELINE_H

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QHash>
#include <QNetworkAccessManager>
#include <functional>

class FrigateTimeline : public QObject
{
    Q_OBJECT

public:
    explicit FrigateTimeline(QObject* parent = nullptr);

    void setServer(const QString& server);
    void setModuleServer(const QString& server);

    void loadRecordings(const QString& cameraId);
    void loadEvents(const QString& cameraId);
    void loadMotionActivity(const QString& cameraId);

    void loadRecordingsRange(const QString& cameraId, qint64 afterSec, qint64 beforeSec,
                             bool dayRange = false);
    void loadEventsRange(const QString& cameraId, qint64 afterSec, qint64 beforeSec);
    void pollRecentEvents(qint64 afterSec, qint64 beforeSec);
    void loadMotionActivityRange(const QString& cameraId, qint64 afterSec, qint64 beforeSec);

    void loadRecordingDays(const QString& cameraId);

    void loadPlaybackWindow(const QString& cameraId, qint64 timestampMs);

    QVariantList getRecordings(const QString& cameraId) const;
    QVariantList getEvents(const QString& cameraId) const;
    QVariantList getMotionActivity(const QString& cameraId) const;
    QStringList getRecordingDays(const QString& cameraId) const;

    void clearCamera(const QString& cameraId);

signals:
    void recordingsLoaded(const QString& cameraId, const QVariantList& segments);
    void recordingsRefreshFinished(const QString& cameraId);
    void eventsLoaded(const QString& cameraId, const QVariantList& events);
    void recentEventsLoaded(const QVariantList& events);
    void motionActivityLoaded(const QString& cameraId, const QVariantList& points);
    void recordingDaysLoaded(const QString& cameraId, const QStringList& days);

private:
    void fetchEventsPage(const QString& cameraId, qint64 afterSec, double beforeSec,
                         QVariantList accumulated, int pageCount,
                         const std::function<void(const QVariantList&)>& done);

    QString m_server;
    QString m_moduleServer;
    QNetworkAccessManager* m_net;

    QHash<QString, QVariantList> m_recordingsByCamera;
    QHash<QString, quint64> m_recordingsRequestSerial;
    QHash<QString, bool> m_recordingsRequestActive;
    QHash<QString, QVariantList> m_eventsByCamera;
    QHash<QString, QVariantList> m_eventWindowCache;
    QHash<QString, QVariantList> m_motionByCamera;
    QHash<QString, QStringList>  m_recordingDaysByCamera;
};

#endif