#include "FFmpegWorker.h"
#include "FrameQueue.h"
#include "LogService.h"

#include <QDateTime>
#include <QFileInfo>
#include <QThread>
#include <QUrl>

extern "C" {
#include <libavutil/error.h>
#include <libavutil/mathematics.h>
#include <libavutil/pixfmt.h>
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libswscale/swscale.h>
#include <libavutil/hwcontext.h>
}

void FFmpegWorker::logDecode(const QString& message) const
{
    LogService::instance()->write(
        QStringLiteral("DECODE"),
        m_cameraName.isEmpty() ? message : QStringLiteral("[%1] %2").arg(m_cameraName, message));
}

void FFmpegWorker::logStream(const QString& message) const
{
    LogService::instance()->write(
        QStringLiteral("STREAM"),
        m_cameraName.isEmpty() ? message : QStringLiteral("[%1] %2").arg(m_cameraName, message));
}

void FFmpegWorker::logStats(const QString& message) const
{
    LogService::instance()->write(
        QStringLiteral("STATS"),
        m_cameraName.isEmpty() ? message : QStringLiteral("[%1] %2").arg(m_cameraName, message));
}

FFmpegWorker::FFmpegWorker(QObject* parent)
    : QObject(parent)
{
    static bool ffmpegInit = false;
    if (!ffmpegInit) {
        avformat_network_init();
        ffmpegInit = true;
    }

    const auto safeUrl = [this]() {
        return QUrl(m_url).toString(QUrl::RemoveUserInfo | QUrl::RemoveQuery);
    };

    connect(this, &FFmpegWorker::openInputOk, this,
            [this, safeUrl]() { logStream(QStringLiteral("Input opened: ") + safeUrl()); });
    connect(this, &FFmpegWorker::openInputFailed, this,
            [this, safeUrl](const QString& reason) {
        logStream(QStringLiteral("Open failed (%1): %2").arg(reason, safeUrl()));
    });
    connect(this, &FFmpegWorker::streamStarted, this,
            [this, safeUrl]() { logStream(QStringLiteral("Stream started: ") + safeUrl()); });
    connect(this, &FFmpegWorker::streamStopped, this,
            [this, safeUrl]() { logStream(QStringLiteral("Stream stopped: ") + safeUrl()); });
}

FFmpegWorker::~FFmpegWorker()
{
    m_abort.store(true);
    clearHw();
}

void FFmpegWorker::setUrl(const QString& url)
{
    m_url = url;
}

void FFmpegWorker::setTestMode(bool enabled)
{
    m_testMode = enabled;
}

void FFmpegWorker::setFrameQueue(FrameQueue* queue)
{
    m_queue.store(queue);
}

void FFmpegWorker::setHighQuality(bool enabled)
{
    m_highQuality = enabled;
}

void FFmpegWorker::setCameraName(const QString& name)
{
    m_cameraName = name;
}

void FFmpegWorker::setEmitRgb(bool enabled)
{
    m_emitRgb = enabled;
}

void FFmpegWorker::setStartOffsetSec(qint64 sec)
{
    m_startOffsetSec = sec > 0 ? sec : 0;
}

void FFmpegWorker::clearHw()
{
    if (m_hwDeviceCtx) {
        av_buffer_unref(&m_hwDeviceCtx);
        m_hwDeviceCtx = nullptr;
    }
    m_hwPixFmt = AV_PIX_FMT_NONE;
    setUsingHw(false);
    if (!m_hwDeviceName.isEmpty()) {
        m_hwDeviceName.clear();
        emit hwDeviceChanged(QString());
    }
}

QVector<FFmpegWorker::HwCandidate> FFmpegWorker::hwCandidates()
{
#ifdef Q_OS_WIN
    // Microsoft APIs first: they are implemented by Intel, AMD and NVIDIA
    // drivers alike. Vendor-specific paths follow, then Vulkan as a last HW
    // resort. Every candidate that fails is skipped; software is last overall.
    return {
        { AV_HWDEVICE_TYPE_D3D12VA, AV_PIX_FMT_D3D12,     "D3D12VA" },
        { AV_HWDEVICE_TYPE_D3D11VA, AV_PIX_FMT_D3D11,     "D3D11VA" },
        { AV_HWDEVICE_TYPE_DXVA2,   AV_PIX_FMT_DXVA2_VLD, "DXVA2" },
        { AV_HWDEVICE_TYPE_CUDA,    AV_PIX_FMT_CUDA,      "CUDA/NVDEC" },
        { AV_HWDEVICE_TYPE_QSV,     AV_PIX_FMT_QSV,       "QSV" },
        { AV_HWDEVICE_TYPE_VULKAN,  AV_PIX_FMT_VULKAN,    "Vulkan" },
    };
#else
    return {
        { AV_HWDEVICE_TYPE_VAAPI,  AV_PIX_FMT_VAAPI,  "VAAPI" },
        { AV_HWDEVICE_TYPE_CUDA,   AV_PIX_FMT_CUDA,   "CUDA/NVDEC" },
        { AV_HWDEVICE_TYPE_VULKAN, AV_PIX_FMT_VULKAN, "Vulkan" },
    };
#endif
}

void FFmpegWorker::configureCodecContext(AVCodecContext* ctx, bool highQuality)
{
    if (highQuality) {
        ctx->thread_count = 4;
        ctx->flags |= AV_CODEC_FLAG_LOW_DELAY;
    } else {
        ctx->flags |= AV_CODEC_FLAG_LOW_DELAY;
        ctx->flags2 |= AV_CODEC_FLAG2_FAST;
        ctx->thread_count = 2;
    }
}

enum AVPixelFormat FFmpegWorker::getHwFormat(AVCodecContext* ctx, const enum AVPixelFormat* pix_fmts)
{
    FFmpegWorker* self = static_cast<FFmpegWorker*>(ctx->opaque);
    if (!self)
        return avcodec_default_get_format(ctx, pix_fmts);

    // Prefer the device selected in openCodec().
    for (const enum AVPixelFormat* p = pix_fmts; *p != AV_PIX_FMT_NONE; ++p) {
        if (*p == self->m_hwPixFmt) {
            self->setUsingHw(true);
            return *p;
        }
    }

    // Otherwise accept any other hardware format this decoder offers and
    // switch the context to the matching device.
    for (const HwCandidate& candidate : hwCandidates()) {
        if (candidate.pixFmt == self->m_hwPixFmt)
            continue;
        for (const enum AVPixelFormat* p = pix_fmts; *p != AV_PIX_FMT_NONE; ++p) {
            if (*p == candidate.pixFmt && self->initHwDevice(ctx, candidate)) {
                self->setUsingHw(true);
                return *p;
            }
        }
    }

    // No usable hardware output format for this camera/codec/profile.
    self->logDecode(QStringLiteral("No HW pixel format offered by decoder; using software"));
    if (ctx->hw_device_ctx)
        av_buffer_unref(&ctx->hw_device_ctx);
    self->clearHw();
    self->setUsingHw(false);
    return avcodec_default_get_format(ctx, pix_fmts);
}

void FFmpegWorker::setUsingHw(bool value)
{
    if (m_usingHw == value)
        return;
    m_usingHw = value;
    emit usingHwChanged(value);
}

bool FFmpegWorker::initHwDevice(AVCodecContext* ctx, const HwCandidate& candidate)
{
    clearHw();

    if (candidate.type == AV_HWDEVICE_TYPE_NONE)
        return false;

    if (av_hwdevice_ctx_create(&m_hwDeviceCtx, candidate.type, nullptr, nullptr, 0) < 0) {
        clearHw();
        return false;
    }

    if (ctx->hw_device_ctx)
        av_buffer_unref(&ctx->hw_device_ctx);
    ctx->hw_device_ctx = av_buffer_ref(m_hwDeviceCtx);
    ctx->opaque = this;
    ctx->get_format = getHwFormat;

    m_hwPixFmt = candidate.pixFmt;
    setUsingHw(true);
    m_hwDeviceName = QString::fromUtf8(candidate.name);
    emit hwDeviceChanged(m_hwDeviceName);
    return true;
}

bool FFmpegWorker::openCodec(AVCodecContext** codecCtx,
                             const AVCodec* codec,
                             AVCodecParameters* params,
                             bool tryHw)
{
    const QByteArray hwOverride = qgetenv("PX_HWDEC").toLower();
    if (!hwOverride.isEmpty() &&
        (hwOverride == "sw" || hwOverride == "software" ||
         hwOverride == "off" || hwOverride == "none" || hwOverride == "0")) {
        tryHw = false;
        logDecode(QStringLiteral("Hardware decode disabled by PX_HWDEC"));
    }

    if (tryHw) {
        const QString streamInfo = QStringLiteral("%1 %2x%3")
                                       .arg(QString::fromUtf8(codec->name ? codec->name : "?"),
                                            QString::number(params->width),
                                            QString::number(params->height));

        // Try every hardware path before falling back to software decoding.
        for (const HwCandidate& candidate : hwCandidates()) {
            AVCodecContext* ctx = avcodec_alloc_context3(codec);
            if (!ctx)
                continue;

            if (avcodec_parameters_to_context(ctx, params) < 0) {
                avcodec_free_context(&ctx);
                continue;
            }
            configureCodecContext(ctx, m_highQuality);

            if (!initHwDevice(ctx, candidate)) {
                logDecode(QStringLiteral("HW device %1 failed for %2")
                              .arg(QString::fromUtf8(candidate.name), streamInfo));
                avcodec_free_context(&ctx);
                clearHw();
                continue;
            }

            if (avcodec_open2(ctx, codec, nullptr) < 0) {
                logDecode(QStringLiteral("HW codec open failed on %1 for %2")
                              .arg(QString::fromUtf8(candidate.name), streamInfo));
                avcodec_free_context(&ctx);
                clearHw();
                continue;
            }

            logDecode(QStringLiteral("Codec opened with %1 for %2")
                          .arg(QString::fromUtf8(candidate.name), streamInfo));
            *codecCtx = ctx;
            return true;
        }

        logDecode(QStringLiteral("No HW path succeeded for %1; using software").arg(streamInfo));
        clearHw();
    }

    *codecCtx = avcodec_alloc_context3(codec);
    if (!*codecCtx)
        return false;

    if (avcodec_parameters_to_context(*codecCtx, params) < 0) {
        avcodec_free_context(codecCtx);
        return false;
    }
    configureCodecContext(*codecCtx, m_highQuality);

    if (avcodec_open2(*codecCtx, codec, nullptr) < 0) {
        avcodec_free_context(codecCtx);
        return false;
    }

    return true;
}

void FFmpegWorker::updateStats(AVFormatContext* fmtCtx,
                               AVCodecContext* codecCtx,
                               AVStream* videoStream)
{
    if (!codecCtx)
        return;

    m_resolution = QString::number(codecCtx->width) + QLatin1Char('x')
                 + QString::number(codecCtx->height);

    if (videoStream &&
        videoStream->avg_frame_rate.num > 0 &&
        videoStream->avg_frame_rate.den > 0) {
        m_fps = double(videoStream->avg_frame_rate.num)
              / double(videoStream->avg_frame_rate.den);
    } else {
        m_fps = 0.0;
    }

    int64_t br = codecCtx->bit_rate;
    if (br <= 0 && fmtCtx && fmtCtx->bit_rate > 0)
        br = fmtCtx->bit_rate;

    m_bitrateKbps = br > 0 ? int(br / 1000) : 0;

    if (codecCtx->codec && codecCtx->codec->name)
        m_codec = QString::fromUtf8(codecCtx->codec->name) + (m_usingHw ? " (HW)" : " (SW)");
    else
        m_codec.clear();

    const QString statsLine = QStringLiteral("Stats %1: %2, %3 fps, %4 kbps, %5")
                                  .arg(QUrl(m_url).toString(QUrl::RemoveUserInfo | QUrl::RemoveQuery),
                                       m_resolution, QString::number(m_fps),
                                       QString::number(m_bitrateKbps), m_codec);
    if (statsLine != m_lastLoggedStats) {
        m_lastLoggedStats = statsLine;
        logStats(statsLine);
    }

    emit statsChanged();
    emit statsUpdated(m_resolution, m_fps, m_bitrateKbps, m_codec);
}

void FFmpegWorker::startDecoding()
{
    m_abort.store(false);
    decodeLoop();
}

void FFmpegWorker::stopDecoding()
{
    m_abort.store(true);
    m_queue.store(nullptr);
}

int FFmpegWorker::decodeInterruptCb(void* opaque)
{
    FFmpegWorker* self = static_cast<FFmpegWorker*>(opaque);
    if (!self)
        return 0;
    return self->m_abort.load() ? 1 : 0;
}

void FFmpegWorker::decodeLoop()
{
    m_hwActiveLogged = false;
    m_lastLoggedStats.clear();

    if (m_url.isEmpty()) {
        emit openInputFailed(QStringLiteral("Empty URL"));
        emit finished();
        return;
    }

    const bool isHttp = m_url.startsWith(QStringLiteral("http://"), Qt::CaseInsensitive)
                     || m_url.startsWith(QStringLiteral("https://"), Qt::CaseInsensitive);
    const bool isRtsp = m_url.startsWith(QStringLiteral("rtsp://"), Qt::CaseInsensitive);
    const bool isLocalFile = !isHttp && !isRtsp;

    AVFormatContext* fmtCtx = avformat_alloc_context();
    if (!fmtCtx) {
        emit openInputFailed(QStringLiteral("alloc context failed"));
        emit finished();
        return;
    }

    fmtCtx->interrupt_callback.callback = &FFmpegWorker::decodeInterruptCb;
    fmtCtx->interrupt_callback.opaque = this;

    AVDictionary* opts = nullptr;
    if (isHttp) {
        av_dict_set(&opts, "rw_timeout", "60000000", 0);
        av_dict_set(&opts, "timeout", "60000000", 0);
        av_dict_set(&opts, "reconnect", "1", 0);
        av_dict_set(&opts, "reconnect_streamed", "1", 0);
        av_dict_set(&opts, "reconnect_delay_max", "5", 0);
        av_dict_set(&opts, "probesize", "5000000", 0);
        av_dict_set(&opts, "analyzeduration", "5000000", 0);
        av_dict_set(&opts, "fflags", "+genpts", 0);
        av_dict_set(&opts, "user_agent", "PX_Open/1.0", 0);
    } else if (isRtsp) {
        av_dict_set(&opts, "rtsp_transport", "tcp", 0);
        av_dict_set(&opts, "stimeout", "5000000", 0);
        av_dict_set(&opts, "rw_timeout", "5000000", 0);
        av_dict_set(&opts, "probesize", "100000", 0);
        av_dict_set(&opts, "analyzeduration", "300000", 0);
        av_dict_set(&opts, "fflags", "nobuffer", 0);
        av_dict_set(&opts, "flags", "low_delay", 0);
        av_dict_set(&opts, "max_delay", "0", 0);
    } else {
        av_dict_set(&opts, "probesize", "5000000", 0);
        av_dict_set(&opts, "analyzeduration", "5000000", 0);
        av_dict_set(&opts, "fflags", "+genpts", 0);
    }

    if (isLocalFile && m_startOffsetSec > 0)
        av_dict_set(&opts, "ss", QByteArray::number(m_startOffsetSec).constData(), 0);

    const QByteArray urlBytes = m_url.toUtf8();
    int ret = avformat_open_input(&fmtCtx, urlBytes.constData(), nullptr, &opts);
    av_dict_free(&opts);

    if (ret < 0 || m_abort.load()) {
        if (fmtCtx)
            avformat_close_input(&fmtCtx);
        if (!m_abort.load()) {
            char errbuf[256];
            av_strerror(ret, errbuf, sizeof(errbuf));
            emit openInputFailed(QString::fromUtf8(errbuf));
        }
        emit finished();
        return;
    }

    if (avformat_find_stream_info(fmtCtx, nullptr) < 0 || m_abort.load()) {
        avformat_close_input(&fmtCtx);
        if (!m_abort.load())
            emit openInputFailed(QStringLiteral("find_stream_info failed"));
        emit finished();
        return;
    }

    int videoIndex = -1;
    for (unsigned i = 0; i < fmtCtx->nb_streams; ++i) {
        if (fmtCtx->streams[i]->codecpar->codec_type == AVMEDIA_TYPE_VIDEO) {
            videoIndex = int(i);
            break;
        }
    }

    if (videoIndex < 0) {
        avformat_close_input(&fmtCtx);
        emit openInputFailed(QStringLiteral("No video stream"));
        emit finished();
        return;
    }

    AVStream* videoStream = fmtCtx->streams[videoIndex];
    AVCodecParameters* params = videoStream->codecpar;
    const AVCodec* codec = avcodec_find_decoder(params->codec_id);
    if (!codec) {
        avformat_close_input(&fmtCtx);
        emit openInputFailed(QStringLiteral("Decoder not found"));
        emit finished();
        return;
    }

    AVCodecContext* codecCtx = nullptr;
    if (!openCodec(&codecCtx, codec, params, !m_softwareOnly) || !codecCtx) {
        avformat_close_input(&fmtCtx);
        emit openInputFailed(QStringLiteral("Failed to open codec"));
        emit finished();
        return;
    }

    emit openInputOk();
    emit streamStarted();

    AVFrame* frame = av_frame_alloc();
    AVPacket* packet = av_packet_alloc();
    SwsContext* rgbSws = nullptr;

    int lastSrcW = 0, lastSrcH = 0, lastDstW = 0, lastDstH = 0;
    qint64 lastStatsMs = 0;
    bool statsSent = false;

    qint64 playStartPtsMs = -1;
    qint64 playStartWallMs = 0;
    double lastPlaybackSpeed = 1.0;
    bool wasPaused = false;
    qint64 lastPositionEmitMs = 0;

    const int kMaxOutW = m_highQuality ? 3840 : 1280;
    const int kMaxOutH = m_highQuality ? 2160 : 720;
    const int swsFlags = m_highQuality ? SWS_BILINEAR : SWS_FAST_BILINEAR;

    qint64 lastDataMs = QDateTime::currentMSecsSinceEpoch();
    qint64 lastFileSize = isLocalFile ? QFileInfo(m_url).size() : 0;

    while (!m_abort.load()) {
        ret = av_read_frame(fmtCtx, packet);
        if (ret < 0) {
            if (ret == AVERROR(EAGAIN)) {
                QThread::msleep(5);
                continue;
            }

            if (isLocalFile && (ret == AVERROR_EOF || ret == AVERROR(EIO))) {
                const qint64 now = QDateTime::currentMSecsSinceEpoch();
                const qint64 sizeNow = QFileInfo(m_url).size();
                if (sizeNow > lastFileSize) {
                    lastFileSize = sizeNow;
                    lastDataMs = now;
                    QThread::msleep(50);
                    continue;
                }
                if (now - lastDataMs < 5000) {
                    QThread::msleep(200);
                    continue;
                }
            }
            break;
        }

        lastDataMs = QDateTime::currentMSecsSinceEpoch();
        if (isLocalFile)
            lastFileSize = QFileInfo(m_url).size();

        if (packet->stream_index != videoIndex) {
            av_packet_unref(packet);
            continue;
        }

        ret = avcodec_send_packet(codecCtx, packet);
        av_packet_unref(packet);
        if (ret < 0)
            continue;

        while (ret >= 0 && !m_abort.load()) {
            ret = avcodec_receive_frame(codecCtx, frame);
            if (ret == AVERROR(EAGAIN) || ret == AVERROR_EOF)
                break;
            if (ret < 0)
                break;

            // A decoder can silently fall back to software when hwaccel setup
            // fails; report the format actually produced, not the requested one.
            if (m_usingHw && frame->format != m_hwPixFmt) {
                logDecode(QStringLiteral("Decoder produced a software frame (format %1); "
                                         "reporting software decoding")
                              .arg(QString::number(frame->format)));
                setUsingHw(false);
            } else if (m_usingHw && !m_hwActiveLogged) {
                m_hwActiveLogged = true;
                logDecode(QStringLiteral("Hardware decode active: %1")
                              .arg(m_hwDeviceName));
            }

            // Always push AVFrame (preferred path), unless playback is paused.
            if (!m_paused.load()) {
                FrameQueue* outputQueue = m_queue.load();
                if (outputQueue) {
                    AVFrame* clone = av_frame_clone(frame);
                    if (clone) {
                        AVFramePtr ptr(clone, AVFrameDeleter());
                        outputQueue->pushFrame(std::move(ptr));
                    }
                }
            }

            // Only do expensive RGB conversion for non-live streams when
            // the consumer needs QImage output in addition to AVFrame.
            const bool needRgb = !isRtsp && m_emitRgb;

            FrameQueue* rgbQueue = m_queue.load();
            if (needRgb && rgbQueue) {
                int dstW = frame->width;
                int dstH = frame->height;

                if (dstW > kMaxOutW || dstH > kMaxOutH) {
                    const float scale = qMin(float(kMaxOutW) / float(dstW),
                                             float(kMaxOutH) / float(dstH));
                    dstW = int(dstW * scale) & ~1;
                    dstH = int(dstH * scale) & ~1;
                }

                if (dstW >= 2 && dstH >= 2) {
                    if (!rgbSws ||
                        lastSrcW != frame->width || lastSrcH != frame->height ||
                        lastDstW != dstW || lastDstH != dstH) {

                        if (rgbSws)
                            sws_freeContext(rgbSws);

                        rgbSws = sws_getContext(
                            frame->width, frame->height,
                            static_cast<AVPixelFormat>(frame->format),
                            dstW, dstH,
                            AV_PIX_FMT_BGRA,
                            swsFlags, nullptr, nullptr, nullptr);

                        lastSrcW = frame->width;
                        lastSrcH = frame->height;
                        lastDstW = dstW;
                        lastDstH = dstH;
                    }

                    if (rgbSws) {
                        QImage img(dstW, dstH, QImage::Format_RGB32);
                        if (!img.isNull()) {
                            uint8_t* dest[4] = { img.bits(), nullptr, nullptr, nullptr };
                            int destStride[4] = { int(img.bytesPerLine()), 0, 0, 0 };

                            sws_scale(rgbSws,
                                      frame->data,
                                      frame->linesize,
                                      0,
                                      frame->height,
                                      dest,
                                      destStride);

                            rgbQueue->pushImage(img);
                        }
                    }
                }
            }

            // Stats
            if (!statsSent) {
                statsSent = true;
                updateStats(fmtCtx, codecCtx, videoStream);
                lastStatsMs = QDateTime::currentMSecsSinceEpoch();
            } else {
                const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
                if (nowMs - lastStatsMs > 1000) {
                    lastStatsMs = nowMs;
                    updateStats(fmtCtx, codecCtx, videoStream);
                }
            }

            // Pace non-live playback, honouring pause and speed changes.
            if (!isRtsp && !m_abort.load()) {
                const bool paused = m_paused.load();
                const double speed = m_playbackSpeed.load();
                int64_t pts = frame->best_effort_timestamp;
                if (pts == AV_NOPTS_VALUE)
                    pts = frame->pts;

                if (paused) {
                    wasPaused = true;
                    QThread::msleep(20);
                } else if (pts != AV_NOPTS_VALUE) {
                    const qint64 ptsMs = av_rescale_q(pts, videoStream->time_base, {1, 1000});
                    const qint64 nowWall = QDateTime::currentMSecsSinceEpoch();
                    if (nowWall - lastPositionEmitMs >= 100) {
                        lastPositionEmitMs = nowWall;
                        emit playbackFramePts(ptsMs);
                    }
                    if (playStartPtsMs < 0 || wasPaused || speed != lastPlaybackSpeed) {
                        // Re-anchor when starting, resuming, or changing speed.
                        playStartPtsMs = ptsMs;
                        playStartWallMs = nowWall;
                        lastPlaybackSpeed = speed;
                        wasPaused = false;
                    } else {
                        const double scaledDelta = double(ptsMs - playStartPtsMs) / speed;
                        const qint64 targetWall = playStartWallMs + qint64(scaledDelta);
                        const qint64 delay = targetWall - nowWall;
                        if (delay > 2 && delay < 1500)
                            QThread::msleep(static_cast<unsigned long>(delay));
                    }
                } else {
                    QThread::msleep(33);
                }
            }

            av_frame_unref(frame);
        }
    }

    av_packet_free(&packet);
    if (rgbSws)
        sws_freeContext(rgbSws);
    if (frame)
        av_frame_free(&frame);
    if (codecCtx)
        avcodec_free_context(&codecCtx);
    if (fmtCtx)
        avformat_close_input(&fmtCtx);

    clearHw();

    emit streamStopped();
    emit finished();
}