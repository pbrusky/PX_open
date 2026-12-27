#pragma once

#include <QObject>
#include <QImage>
#include <QMutex>
#include <QQueue>
#include <memory>

extern "C" {
#include <libavutil/frame.h>
}

// Shared definition - only here
struct AVFrameDeleter {
    void operator()(AVFrame* f) const {
        if (f) {
            av_frame_free(&f);
        }
    }
};

using AVFramePtr = std::shared_ptr<AVFrame>;

class FrameQueue : public QObject
{
    Q_OBJECT

public:
    explicit FrameQueue(QObject* parent = nullptr);

    // Preferred path
    void pushFrame(AVFramePtr frame);
    AVFramePtr popFrame();
    // Newest frame without removing it (used for snapshots).
    AVFramePtr peekFrame() const;

    // Legacy QImage path
    Q_INVOKABLE QImage popImage();
    void pushImage(const QImage& img);

    void setMaxSize(int size) { m_maxSize = size; }

    Q_INVOKABLE bool hasFrames() const;
    Q_INVOKABLE qint64 lastFrameAtMs() const { return m_lastFrameAtMs; }
    Q_INVOKABLE int frameCount() const;
    Q_INVOKABLE bool hasReceivedFrames() const;
    Q_INVOKABLE void resetReceived();
    Q_INVOKABLE void clear();

signals:
    void frameReady();

private:
    mutable QMutex m_mutex;
    int m_maxSize = 2;
    bool m_receivedAny = false;
    qint64 m_lastFrameAtMs = 0;

    QImage m_lastImage;
    QQueue<QImage> m_imageQueue;
    QQueue<AVFramePtr> m_frameQueue;
};