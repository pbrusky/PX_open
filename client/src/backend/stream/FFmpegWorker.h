#pragma once

#include <QObject>
#include <QString>
#include <QImage>
#include <QVector>
#include <atomic>
#include <memory>

#include "FrameQueue.h"          // ← this brings in AVFramePtr / AVFrameDeleter

extern "C" {
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libswscale/swscale.h>
#include <libavutil/hwcontext.h>
#include <libavutil/pixfmt.h>
#include <libavutil/frame.h>
}

class FFmpegWorker : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString resolution READ resolution NOTIFY statsChanged)
    Q_PROPERTY(double fps READ fps NOTIFY statsChanged)
    Q_PROPERTY(int bitrateKbps READ bitrateKbps NOTIFY statsChanged)
    Q_PROPERTY(QString codec READ codec NOTIFY statsChanged)

public:
    explicit FFmpegWorker(QObject* parent = nullptr);
    ~FFmpegWorker() override;

    void setUrl(const QString& url);
    void setTestMode(bool enabled);
    void setFrameQueue(FrameQueue* queue);
    void setHighQuality(bool enabled);
    void setCameraName(const QString& name);
    void setSoftwareOnly(bool enabled) { m_softwareOnly = enabled; }
    void setPlaybackSpeed(double speed) { m_playbackSpeed.store(speed > 0 ? speed : 1.0); }
    void setPaused(bool paused) { m_paused.store(paused); }
    void setEmitRgb(bool enabled);
    void setStartOffsetSec(qint64 sec);

    QString resolution() const { return m_resolution; }
    double fps() const { return m_fps; }
    int bitrateKbps() const { return m_bitrateKbps; }
    QString codec() const { return m_codec; }
    QString hwDevice() const { return m_hwDeviceName; }
    bool usingHw() const { return m_usingHw; }

    bool isAbortRequested() const { return m_abort.load(); }

public slots:
    void startDecoding();
    void stopDecoding();

signals:
    void openInputOk();
    void openInputFailed(const QString& reason);
    void streamStarted();
    void streamStopped();
    void streamError(const QString& reason);
    // Current media time of decoded playback frames, in ms relative to clip.
    void playbackFramePts(qint64 ptsMs);
    void finished();
    void statsChanged();
    void statsUpdated(const QString& resolution, double fps,
                      int bitrateKbps, const QString& codec);
    void hwDeviceChanged(const QString& device);
    void usingHwChanged(bool usingHw);

private:
    struct HwCandidate {
        AVHWDeviceType type;
        AVPixelFormat pixFmt;
        const char* name;
    };

    void decodeLoop();
    void updateStats(AVFormatContext* fmtCtx,
                     AVCodecContext* codecCtx,
                     AVStream* videoStream);

    static QVector<HwCandidate> hwCandidates();
    static void configureCodecContext(AVCodecContext* ctx, bool highQuality);
    bool initHwDevice(AVCodecContext* ctx, const HwCandidate& candidate);
    bool openCodec(AVCodecContext** codecCtx,
                   const AVCodec* codec,
                   AVCodecParameters* params,
                   bool tryHw);
    void clearHw();
    void setUsingHw(bool value);

    void logDecode(const QString& message) const;
    void logStream(const QString& message) const;
    void logStats(const QString& message) const;

    static int decodeInterruptCb(void* opaque);
    static enum AVPixelFormat getHwFormat(AVCodecContext* ctx, const enum AVPixelFormat* pix_fmts);

    QString m_url;
    QString m_cameraName;
    std::atomic_bool m_abort{false};
    std::atomic_bool m_paused{false};
    std::atomic<double> m_playbackSpeed{1.0};
    bool m_testMode = false;
    bool m_highQuality = false;
    bool m_emitRgb = true;
    bool m_softwareOnly = false;
    bool m_usingHw = false;
    bool m_hwActiveLogged = false;
    qint64 m_startOffsetSec = 0;

    std::atomic<FrameQueue*> m_queue{nullptr};

    QString m_resolution;
    double m_fps = 0.0;
    int m_bitrateKbps = 0;
    QString m_codec;
    QString m_hwDeviceName;
    QString m_lastLoggedStats;

    AVBufferRef* m_hwDeviceCtx = nullptr;
    AVPixelFormat m_hwPixFmt = AV_PIX_FMT_NONE;
};