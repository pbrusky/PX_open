#pragma once

#include "FrameQueue.h"

#include <QQuickItem>
#include <QImage>
#include <QPointer>
#include <QString>

#include <atomic>

extern "C" {
#include <libavutil/frame.h>
}

struct SwsContext;

class CameraVideoItem : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(QObject* queue READ queue WRITE setQueue NOTIFY queueChanged)
    Q_PROPERTY(bool hasFrame READ hasFrame NOTIFY hasFrameChanged)

public:
    explicit CameraVideoItem(QQuickItem* parent = nullptr);
    ~CameraVideoItem() override;

    QObject* queue() const { return m_queue.data(); }
    void setQueue(QObject* q);

    bool hasFrame() const { return m_hasFrame; }

    // Save the newest frame from the current queue (PNG/JPG by extension).
    Q_INVOKABLE bool saveSnapshot(const QString& filePath);

signals:
    void queueChanged();
    void hasFrameChanged();
    void framePresented();
    void hardwareFrameTransferFailed();

protected:
    QSGNode* updatePaintNode(QSGNode* oldNode, UpdatePaintNodeData*) override;

private:
    QImage convertFrame(const AVFrame* frame);

    QPointer<FrameQueue> m_queue;
    QImage m_lastImage;
    qint64 m_lastPaintMs = 0;
    bool m_hasFrame = false;
    bool m_hwTransferFailedLogged = false;
    std::atomic<quint64> m_queueGeneration{0};

    // Reused conversion context
    SwsContext* m_swsContext = nullptr;
    int m_lastSwsWidth = 0;
    int m_lastSwsHeight = 0;
    int m_lastSwsFormat = -1;
};