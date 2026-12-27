#include "FrameQueue.h"

#include <QDateTime>

FrameQueue::FrameQueue(QObject* parent)
    : QObject(parent)
{
}

void FrameQueue::pushFrame(AVFramePtr frame)
{
    if (!frame)
        return;

    {
        QMutexLocker locker(&m_mutex);
        const int maxSize = m_maxSize > 0 ? m_maxSize : 1;
        while (!m_frameQueue.isEmpty() && m_frameQueue.size() >= maxSize)
            m_frameQueue.dequeue();

        m_frameQueue.enqueue(std::move(frame));
        m_receivedAny = true;
        m_lastFrameAtMs = QDateTime::currentMSecsSinceEpoch();
    }
    emit frameReady();
}

AVFramePtr FrameQueue::popFrame()
{
    QMutexLocker locker(&m_mutex);
    if (m_frameQueue.isEmpty())
        return nullptr;
    return m_frameQueue.dequeue();
}

AVFramePtr FrameQueue::peekFrame() const
{
    QMutexLocker locker(&m_mutex);
    if (m_frameQueue.isEmpty())
        return nullptr;
    return m_frameQueue.last();
}

QImage FrameQueue::popImage()
{
    QMutexLocker locker(&m_mutex);
    if (m_imageQueue.isEmpty())
        return QImage();
    return m_imageQueue.dequeue();
}

void FrameQueue::pushImage(const QImage& img)
{
    if (img.isNull())
        return;

    {
        QMutexLocker locker(&m_mutex);
        const int maxSize = m_maxSize > 0 ? m_maxSize : 1;
        while (!m_imageQueue.isEmpty() && m_imageQueue.size() >= maxSize)
            m_imageQueue.dequeue();

        m_lastImage = img.copy();
        m_imageQueue.enqueue(m_lastImage);
        m_receivedAny = true;
    }
    emit frameReady();
}

bool FrameQueue::hasFrames() const
{
    QMutexLocker locker(&m_mutex);
    return !m_imageQueue.isEmpty()
        || !m_lastImage.isNull()
        || !m_frameQueue.isEmpty();
}

bool FrameQueue::hasReceivedFrames() const
{
    QMutexLocker locker(&m_mutex);
    return m_receivedAny;
}

void FrameQueue::resetReceived()
{
    QMutexLocker locker(&m_mutex);
    m_receivedAny = false;
}

void FrameQueue::clear()
{
    QMutexLocker locker(&m_mutex);
    m_imageQueue.clear();
    m_lastImage = QImage();
    m_frameQueue.clear();
    m_receivedAny = false;
}

int FrameQueue::frameCount() const
{
    QMutexLocker locker(&m_mutex);
    return m_imageQueue.size() + m_frameQueue.size();
}