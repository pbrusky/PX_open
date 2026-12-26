#ifndef FRIGATEAPI_H
#define FRIGATEAPI_H

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>

class FrigateCameraManager;
class FrigateStreamManager;
class FrigateTimeline;
class FrigatePlayback;
class FrigateOnvif;
class QNetworkAccessManager;
class QNetworkReply;
class QFile;

class FrigateAPI : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString server READ server WRITE setServer NOTIFY serverChanged)
    Q_PROPERTY(QString moduleServer READ moduleServer WRITE setModuleServer NOTIFY moduleServerChanged)
    Q_PROPERTY(QString serverIp READ serverIp WRITE setServerIp NOTIFY serverIpChanged)

public:
    explicit FrigateAPI(QObject* parent = nullptr);
    ~FrigateAPI() override;

    QString server() const { return m_server; }
    QString moduleServer() const { return m_moduleServer; }
    QString serverIp() const { return m_serverIp; }

    Q_INVOKABLE void setServer(const QString& server);
    Q_INVOKABLE void setModuleServer(const QString& server);
    Q_INVOKABLE void setServerIp(const QString& ip);
    Q_INVOKABLE void setHttpCredentials(const QString& username, const QString& password);

    Q_INVOKABLE void loadCameras();
    Q_INVOKABLE void addCamera(const QString& id, const QString& mainUrl, const QString& subUrl, bool record);
    Q_INVOKABLE void editCamera(const QString& id,
                                const QString& url,
                                const QString& subUrl = QString());
    Q_INVOKABLE void removeCamera(const QString& id);
    Q_INVOKABLE bool isCameraOnline(const QString& id) const;
    Q_INVOKABLE QVariantList getCameraList() const;

    Q_INVOKABLE void discoverOnvif(const QString& username, const QString& password);
    Q_INVOKABLE QVariantList getOnvifProgress();
    Q_INVOKABLE void getRtsp(const QString& ip, const QString& username, const QString& password);

    Q_INVOKABLE QObject* getQueue(const QString& cameraName);
    Q_INVOKABLE QObject* getFullscreenQueue(const QString& cameraName);
    Q_INVOKABLE QObject* getPlaybackQueue(const QString& cameraName);
    Q_INVOKABLE void stopStream(const QString& cameraName);
    Q_INVOKABLE void stopFullscreenStream(const QString& cameraName);
    Q_INVOKABLE void stopAllFullscreenStreams();
    Q_INVOKABLE void stopAllStreams();
    Q_INVOKABLE void stopAllStreamsAndWait(int timeoutMs = 3000);
    Q_INVOKABLE QObject* getWorker(const QString& cameraName);

    Q_INVOKABLE QString cameraResolution(const QString& cameraName, bool fullscreen = false) const;
    Q_INVOKABLE double cameraFps(const QString& cameraName, bool fullscreen = false) const;
    Q_INVOKABLE int cameraBitrateKbps(const QString& cameraName, bool fullscreen = false) const;
    Q_INVOKABLE qint64 cameraLastFrameAgeMs(const QString& cameraName, bool fullscreen = false) const;
    Q_INVOKABLE QString cameraCodec(const QString& cameraName, bool fullscreen = false) const;
    Q_INVOKABLE QString cameraHwDevice(const QString& cameraName, bool fullscreen = false) const;
    Q_INVOKABLE bool cameraUsingHw(const QString& cameraName, bool fullscreen = false) const;
    Q_INVOKABLE void disableHardwareForCamera(const QString& cameraName);

    Q_INVOKABLE bool isFullscreenTrueMain(const QString& cameraName) const;

    Q_INVOKABLE void loadRecordings(const QString& cameraId);
    Q_INVOKABLE void loadEvents(const QString& cameraId);
    Q_INVOKABLE void loadMotionActivity(const QString& cameraId);

    Q_INVOKABLE void loadRecordingsRange(const QString& cameraId, qint64 afterSec, qint64 beforeSec,
                                         bool dayRange = false);
    Q_INVOKABLE void loadRecordingsForDay(const QString& cameraId, qint64 afterSec, qint64 beforeSec);
    Q_INVOKABLE void loadEventsRange(const QString& cameraId, qint64 afterSec, qint64 beforeSec);
    Q_INVOKABLE void pollRecentEvents(qint64 afterSec, qint64 beforeSec);
    Q_INVOKABLE void loadMotionActivityRange(const QString& cameraId, qint64 afterSec, qint64 beforeSec);

    Q_INVOKABLE void loadRecordingDays(const QString& cameraId);
    Q_INVOKABLE QStringList getRecordingDaysForCamera(const QString& cameraId);

    Q_INVOKABLE QVariantList getRecordingsForCamera(const QString& cameraId);
    Q_INVOKABLE QVariantList getEventsForCamera(const QString& cameraId);
    Q_INVOKABLE QVariantList getMotionActivityForCamera(const QString& cameraId);

    Q_INVOKABLE void seek(const QString& cameraId, qint64 timestampMs);
    Q_INVOKABLE void startPlayback(const QString& cameraId, qint64 timestampMs);
    Q_INVOKABLE void warmRecordings(const QString& cameraId, qint64 timestampMs);
    Q_INVOKABLE qint64 currentPosition(const QString& cameraId);
    Q_INVOKABLE void setPlaybackPaused(const QString& cameraId, bool paused);
    Q_INVOKABLE void setPlaybackSpeed(const QString& cameraId, double speed);
    Q_INVOKABLE void switchToLive(const QString& cameraId);
    Q_INVOKABLE void stopPlayback(const QString& cameraId);

    Q_INVOKABLE void loadModuleInformation();
    Q_INVOKABLE void checkRestartStatus();
    Q_INVOKABLE void testRtsp(const QString& url);

    Q_INVOKABLE void loadFrigateConfig();
    Q_INVOKABLE void saveFrigateConfig(const QString& content, bool restart = true);
    Q_INVOKABLE void loadGo2rtcConfig();
    Q_INVOKABLE void saveGo2rtcConfig(const QString& content, bool restart = true);

    // Frigate user management (unauthenticated/internal port 5000 has admin role).
    Q_INVOKABLE void loadUsers();
    Q_INVOKABLE void addUser(const QString& username, const QString& password,
                             const QString& role);
    Q_INVOKABLE void deleteUser(const QString& username);

    // Object classes reported by Frigate, used for event/notification filters.
    Q_INVOKABLE void loadLabels(bool force = false);
    Q_INVOKABLE QStringList getLabels() const;

    /** Download Frigate clip.mp4 for [startSec, endSec] to savePath on disk. */
    Q_INVOKABLE void exportClip(const QString& cameraId, qint64 startSec, qint64 endSec,
                                const QString& savePath, qint64 estimatedBytes = -1);
    Q_INVOKABLE void cancelExport();

signals:
    void serverChanged();
    void moduleServerChanged();
    void serverIpChanged();

    void camerasLoaded(QVariantList cameras);

    void cameraAddResult(bool ok, QString message);
    void cameraEditResult(bool ok, QString message);
    void cameraRemoveResult(bool ok, QString message);
    void restartStatusResult(bool running);

    void cameraOnline(QString id);
    void cameraOffline(QString id);

    void cameraStatsChanged(QString cameraName, QString resolution,
                            double fps, int bitrateKbps, QString codec);
    void cameraHwDeviceChanged(QString cameraName, QString device);
    void cameraUsingHwChanged(QString cameraName, bool usingHw);

    void fullscreenFrameReady(QString cameraName);
    void fullscreenUsingSub(QString cameraName);
    void fullscreenMainStatus(QString cameraName, bool isTrueMain);

    void onvifDevicesDiscovered(QVariantList devices);
    void onvifProgress(QVariantList devices);
    void rtspResolved(QString rtsp);
    void onvifError(QString message);

    void recordingsLoaded(const QString& cameraId, const QVariantList& segments);
    void recordingsRefreshFinished(const QString& cameraId);
    void eventsLoaded(const QString& cameraId, const QVariantList& events);
    void recentEventsLoaded(const QVariantList& events);
    void motionActivityLoaded(const QString& cameraId, const QVariantList& points);
    void recordingDaysLoaded(const QString& cameraId, const QStringList& days);

    void playbackPositionChanged(const QString& cameraId, qint64 positionMs);
    void playbackFramePts(const QString& cameraId, qint64 ptsMs);
    void playbackStarted(const QString& cameraId);
    void playbackStopped(const QString& cameraId);
    void playbackError(const QString& cameraId, const QString& message);

    void moduleInformationReceived(QString name,
                                   QString version,
                                   QString status,
                                   QString systemId,
                                   QString moduleId);

    void rtspTestResult(bool ok, QString message);

    void frigateConfigLoaded(bool ok, QString content, QString path, QString message);
    void frigateConfigSaved(bool ok, QString message);
    void go2rtcConfigLoaded(bool ok, QString content, QString path, QString message);
    void go2rtcConfigSaved(bool ok, QString message);

    void usersLoaded(const QVariantList& users);
    void userOperationResult(bool ok, QString message);
    void labelsLoaded(const QStringList& labels);

    void exportProgress(qint64 received, qint64 total, qint64 estimated);
    void exportFinished(bool ok, QString message, QString path);

private:
    void finishExport(bool ok, const QString& message, const QString& path, int gen);

    QString m_server;
    QString m_moduleServer;
    QString m_serverIp;

    FrigateCameraManager* m_cameraManager = nullptr;
    FrigateStreamManager* m_streamManager = nullptr;
    FrigateTimeline* m_timeline = nullptr;
    FrigatePlayback* m_playback = nullptr;
    FrigateOnvif* m_onvif = nullptr;

    QNetworkAccessManager* m_exportNet = nullptr;
    QNetworkAccessManager* m_usersNet = nullptr;
    QStringList m_labels;
    QNetworkReply* m_exportReply = nullptr;
    QFile* m_exportFile = nullptr;
    QString m_exportPath;
    qint64 m_exportBytes = 0;
    qint64 m_exportTotalBytes = -1;
    int m_exportGen = 0;
    bool m_exportActive = false;
};

#endif // FRIGATEAPI_H