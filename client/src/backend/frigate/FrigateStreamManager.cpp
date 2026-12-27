#include "FrigateStreamManager.h"
#include "FrameQueue.h"
#include "FFmpegWorker.h"

#include <QDebug>
#include <QPointer>
#include <QSettings>
#include <QVariant>
#include <QSet>
#include <QThread>
#include <QTimer>
#include <QDateTime>
#include <QUrl>

QString FrigateStreamManager::statsKey(const QString& cameraName, bool fullscreen)
{
    return cameraName + (fullscreen ? QStringLiteral("|fullscreen") : QStringLiteral("|grid"));
}

FrigateStreamManager::FrigateStreamManager(QObject* parent)
    : QObject(parent)
{
    QSettings settings(QSettings::NativeFormat, QSettings::UserScope,
                       QStringLiteral("PXOpen"), QStringLiteral("PX Open"));
    const QStringList saved = settings.value(
        QStringLiteral("stream/softwareDecodeCameras"), QStringList()).toStringList();
    m_softwareOnlyCameras = QSet<QString>(saved.begin(), saved.end());
}

FrigateStreamManager::~FrigateStreamManager()
{
    stopAllStreamsAndWait(2000);
}

void FrigateStreamManager::setServer(const QString& server)
{
    m_server = server;
}

void FrigateStreamManager::setServerIp(const QString& ip)
{
    if (m_serverIp == ip)
        return;
    m_serverIp = ip;
    m_mainMissing.clear();
    m_fullscreenIsTrueMain.clear();
}

QString FrigateStreamManager::injectRtspAuth(const QString& url,
                                            const QString& user,
                                            const QString& pass)
{
    if (url.isEmpty() || user.isEmpty())
        return url;
    if (!url.startsWith(QLatin1String("rtsp://"), Qt::CaseInsensitive))
        return url;

    QString rest = url.mid(7);
    if (rest.contains(QLatin1Char('@')))
        return url;

    const QString encUser = QString::fromUtf8(QUrl::toPercentEncoding(user));
    const QString encPass = QString::fromUtf8(QUrl::toPercentEncoding(pass));
    return QStringLiteral("rtsp://%1:%2@%3").arg(encUser, encPass, rest);
}

void FrigateStreamManager::setCameraDirectMainUrl(const QString& cameraName,
                                                  const QString& mainRtspUrl,
                                                  const QString& username,
                                                  const QString& password)
{
    if (cameraName.trimmed().isEmpty())
        return;

    if (mainRtspUrl.trimmed().isEmpty()) {
        m_directMainUrls.remove(cameraName);
        m_cameraUser.remove(cameraName);
        m_cameraPass.remove(cameraName);
        return;
    }

    m_directMainUrls.insert(cameraName, mainRtspUrl.trimmed());
    if (!username.isEmpty())
        m_cameraUser.insert(cameraName, username);
    else
        m_cameraUser.remove(cameraName);
    if (!password.isEmpty())
        m_cameraPass.insert(cameraName, password);
    else
        m_cameraPass.remove(cameraName);
}

void FrigateStreamManager::clearCameraDirectMainUrls()
{
    m_directMainUrls.clear();
    m_cameraUser.clear();
    m_cameraPass.clear();
}

static QString buildRtspUrl(const QString& serverIp, const QString& cameraName)
{
    return QStringLiteral("rtsp://%1:8554/%2").arg(serverIp, cameraName);
}

QString FrigateStreamManager::urlForFullscreenStage(const QString& cameraName, int stage) const
{
    if (stage == 0)
        return buildRtspUrl(m_serverIp, cameraName + QStringLiteral("_main"));

    if (stage == 1)
        return buildRtspUrl(m_serverIp, cameraName);

    if (stage == 2) {
        const QString direct = m_directMainUrls.value(cameraName);
        if (direct.isEmpty())
            return QString();
        if (direct.contains(QLatin1String(":8554/")))
            return QString();
        return injectRtspAuth(direct,
                              m_cameraUser.value(cameraName),
                              m_cameraPass.value(cameraName));
    }

    return QString();
}

static void stopWorkerThreadAsync(FFmpegWorker* worker, QThread* thread)
{
    Q_UNUSED(thread);
    if (!worker)
        return;
    QObject::disconnect(worker, &FFmpegWorker::openInputFailed, nullptr, nullptr);
    QObject::disconnect(worker, &FFmpegWorker::openInputOk, nullptr, nullptr);
    QObject::disconnect(worker, &FFmpegWorker::statsUpdated, nullptr, nullptr);
    QObject::disconnect(worker, &FFmpegWorker::streamStarted, nullptr, nullptr);
    QObject::disconnect(worker, &FFmpegWorker::streamStopped, nullptr, nullptr);
    QObject::disconnect(worker, &FFmpegWorker::hwDeviceChanged, nullptr, nullptr);
    QObject::disconnect(worker, &FFmpegWorker::usingHwChanged, nullptr, nullptr);
    worker->stopDecoding();
}

static void retireFrameQueue(FrameQueue* queue, QThread* thread, QObject* context)
{
    if (!queue)
        return;

    queue->setParent(nullptr);

    if (thread && thread->isRunning()) {
        QObject::connect(thread, &QThread::finished, context, [queue]() {
            queue->deleteLater();
        }, Qt::QueuedConnection);
    } else {
        QTimer::singleShot(0, queue, &QObject::deleteLater);
    }
}

static int retryDelayMs(int attempt)
{
    // Longer backoff so Frigate/go2rtc can finish restarting.
    static const int delays[] = { 2000, 3000, 5000, 8000, 12000, 15000, 20000, 30000 };
    if (attempt < 0)
        return delays[0];
    if (attempt >= int(sizeof(delays) / sizeof(delays[0])))
        return delays[sizeof(delays) / sizeof(delays[0]) - 1];
    return delays[attempt];
}

void FrigateStreamManager::stopGridWorkerOnly(const QString& cameraName)
{
    if (!m_workers.contains(cameraName))
        return;
    FFmpegWorker* worker = m_workers.take(cameraName);
    QThread* thread = m_threads.take(cameraName);
    stopWorkerThreadAsync(worker, thread);
}

void FrigateStreamManager::startGridWorker(const QString& cameraName,
                                           FrameQueue* queue,
                                           int attempt)
{
    if (!queue || cameraName.isEmpty() || m_serverIp.isEmpty())
        return;

    if (m_workers.contains(cameraName)) {
        FFmpegWorker* oldW = m_workers.take(cameraName);
        QThread* oldT = m_threads.take(cameraName);
        stopWorkerThreadAsync(oldW, oldT);
    }

    const QString url = buildRtspUrl(m_serverIp, cameraName);

    FFmpegWorker* worker = new FFmpegWorker(nullptr);
    worker->setUrl(url);
    worker->setCameraName(cameraName);
    worker->setSoftwareOnly(m_softwareOnlyCameras.contains(cameraName));
    worker->setFrameQueue(queue);
    worker->setHighQuality(false);
    m_workers.insert(cameraName, worker);

    connect(worker, &FFmpegWorker::openInputOk, this, [this, cameraName]() {
        emit cameraOnline(cameraName);
    }, Qt::QueuedConnection);

    auto scheduleGridRetry = [this, cameraName, attempt, queue]() {
        emit cameraOffline(cameraName);

        FFmpegWorker* w = m_workers.take(cameraName);
        QThread* t = m_threads.take(cameraName);
        stopWorkerThreadAsync(w, t);

        // More attempts than before so Frigate restarts can finish.
        if (attempt < 8) {
            const int delayMs = retryDelayMs(attempt);
            QPointer<FrameQueue> weakQueue(queue);
            QTimer::singleShot(delayMs, this, [this, cameraName, attempt, weakQueue]() {
                if (weakQueue.isNull() || m_queues.value(cameraName, nullptr) != weakQueue.data())
                    return;
                startGridWorker(cameraName, weakQueue.data(), attempt + 1);
            });
        }
    };

    connect(worker, &FFmpegWorker::openInputFailed, this,
            [scheduleGridRetry](const QString&) { scheduleGridRetry(); },
            Qt::QueuedConnection);

    // Mid-stream drop (Frigate/go2rtc restart after a successful open).
    connect(worker, &FFmpegWorker::streamStopped, this,
            [scheduleGridRetry]() { scheduleGridRetry(); },
            Qt::QueuedConnection);

    connect(worker, &FFmpegWorker::statsUpdated, this,
            [this, cameraName](const QString& resolution, double fps,
                               int bitrateKbps, const QString& codec) {
        const QString key = statsKey(cameraName, false);
        m_statResolution[key] = resolution;
        m_statFps[key] = fps;
        m_statBitrate[key] = bitrateKbps;
        m_statCodec[key] = codec;
        emit cameraStatsChanged(cameraName, resolution, fps, bitrateKbps, codec);
    }, Qt::QueuedConnection);

    connect(worker, &FFmpegWorker::hwDeviceChanged, this,
            [this, cameraName](const QString& device) {
        m_statHwDevice[statsKey(cameraName, false)] = device;
        emit cameraHwDeviceChanged(cameraName, device);
    }, Qt::QueuedConnection);

    connect(worker, &FFmpegWorker::usingHwChanged, this,
            [this, cameraName](bool usingHw) {
        m_statUsingHw[statsKey(cameraName, false)] = usingHw;
        emit cameraUsingHwChanged(cameraName, usingHw);
    }, Qt::QueuedConnection);

    QThread* thread = new QThread(nullptr);
    m_threads.insert(cameraName, thread);

    worker->moveToThread(thread);
    connect(thread, &QThread::started, worker, &FFmpegWorker::startDecoding);
    connect(worker, &FFmpegWorker::finished, thread, &QThread::quit);
    connect(thread, &QThread::finished, worker, &QObject::deleteLater);
    connect(thread, &QThread::finished, thread, &QObject::deleteLater);

    // If the thread ends without going through openInputFailed/streamStopped
    // cleanup, drop a stale map entry so getQueue() can start a new worker.
    QPointer<FFmpegWorker> weakWorker(worker);
    connect(thread, &QThread::finished, this, [this, cameraName, weakWorker]() {
        if (m_workers.value(cameraName, nullptr) == weakWorker.data())
            m_workers.remove(cameraName);
        if (m_threads.value(cameraName, nullptr) &&
            !m_threads.value(cameraName)->isRunning())
            m_threads.remove(cameraName);
    }, Qt::QueuedConnection);

    thread->start();
}

QObject* FrigateStreamManager::getQueue(const QString& cameraName)
{
    if (cameraName.trimmed().isEmpty() || m_serverIp.trimmed().isEmpty())
        return nullptr;

    // Alive worker + queue → reuse.
    if (m_queues.contains(cameraName) && m_workers.contains(cameraName))
        return m_queues[cameraName];

    FrameQueue* queue = m_queues.value(cameraName, nullptr);
    if (!queue) {
        queue = new FrameQueue(this);
        queue->setMaxSize(2);
        m_queues.insert(cameraName, queue);
    }

    // Queue exists but no worker (died after Frigate restart) → restart worker.
    startGridWorker(cameraName, queue, 0);
    return queue;
}

void FrigateStreamManager::startFullscreenWorker(const QString& cameraName,
                                                 FrameQueue* queue,
                                                 int stage)
{
    if (stage < 0 || stage > 2)
        return;

    QString url = urlForFullscreenStage(cameraName, stage);
    while (url.isEmpty() && stage < 2) {
        ++stage;
        url = urlForFullscreenStage(cameraName, stage);
    }
    if (url.isEmpty())
        return;

    if (m_fullscreenWorkers.contains(cameraName)) {
        FFmpegWorker* oldW = m_fullscreenWorkers.take(cameraName);
        QThread* oldT = m_fullscreenThreads.take(cameraName);
        stopWorkerThreadAsync(oldW, oldT);
    }

    m_fullscreenIsTrueMain.remove(cameraName);

    FFmpegWorker* worker = new FFmpegWorker(nullptr);
    worker->setUrl(url);
    worker->setCameraName(cameraName + QStringLiteral(" (fullscreen)"));
    worker->setSoftwareOnly(m_softwareOnlyCameras.contains(cameraName));
    worker->setFrameQueue(queue);
    worker->setHighQuality(true);
    m_fullscreenWorkers.insert(cameraName, worker);

    connect(worker, &FFmpegWorker::openInputOk, this, [this, cameraName, stage]() {
        const bool trueMain = (stage == 0)
            || (stage == 1 && m_mainMissing.contains(cameraName))
            || (stage == 2);
        if (trueMain) {
            m_fullscreenIsTrueMain.insert(cameraName);
            emit fullscreenMainStatus(cameraName, true);
        } else {
            m_fullscreenIsTrueMain.remove(cameraName);
            emit fullscreenMainStatus(cameraName, false);
        }
        emit cameraOnline(cameraName);
    }, Qt::QueuedConnection);

    connect(worker, &FFmpegWorker::statsUpdated, this,
            [this, cameraName](const QString& resolution, double fps,
                               int bitrateKbps, const QString& codec) {
        const QString key = statsKey(cameraName, true);
        m_statResolution[key] = resolution;
        m_statFps[key] = fps;
        m_statBitrate[key] = bitrateKbps;
        m_statCodec[key] = codec;
    }, Qt::QueuedConnection);

    connect(worker, &FFmpegWorker::hwDeviceChanged, this,
            [this, cameraName](const QString& device) {
        m_statHwDevice[statsKey(cameraName, true)] = device;
    }, Qt::QueuedConnection);

    connect(worker, &FFmpegWorker::usingHwChanged, this,
            [this, cameraName](bool usingHw) {
        m_statUsingHw[statsKey(cameraName, true)] = usingHw;
    }, Qt::QueuedConnection);

    connect(worker, &FFmpegWorker::openInputFailed, this,
            [this, cameraName, stage](const QString&) {
        FFmpegWorker* w = m_fullscreenWorkers.take(cameraName);
        QThread* t = m_fullscreenThreads.take(cameraName);
        stopWorkerThreadAsync(w, t);

        if (stage == 0)
            m_mainMissing.insert(cameraName);

        if (stage < 2) {
            QTimer::singleShot(50, this, [this, cameraName, stage]() {
                if (!m_fullscreenQueues.contains(cameraName))
                    return;
                FrameQueue* q = m_fullscreenQueues.value(cameraName);
                if (!q)
                    return;
                m_fullscreenFrameNotified.remove(cameraName);
                q->resetReceived();
                startFullscreenWorker(cameraName, q, stage + 1);
            });
        } else {
            m_fullscreenIsTrueMain.remove(cameraName);
            emit fullscreenMainStatus(cameraName, false);
            emit fullscreenUsingSub(cameraName);
        }
    }, Qt::QueuedConnection);

    // Mid-stream drop on fullscreen: restart from preferred stage.
    connect(worker, &FFmpegWorker::streamStopped, this,
            [this, cameraName]() {
        FFmpegWorker* w = m_fullscreenWorkers.take(cameraName);
        QThread* t = m_fullscreenThreads.take(cameraName);
        stopWorkerThreadAsync(w, t);

        QTimer::singleShot(2000, this, [this, cameraName]() {
            if (!m_fullscreenQueues.contains(cameraName))
                return;
            FrameQueue* q = m_fullscreenQueues.value(cameraName);
            if (!q)
                return;
            m_fullscreenFrameNotified.remove(cameraName);
            q->resetReceived();
            const int startStage = m_mainMissing.contains(cameraName) ? 1 : 0;
            startFullscreenWorker(cameraName, q, startStage);
        });
    }, Qt::QueuedConnection);

    QThread* thread = new QThread(nullptr);
    m_fullscreenThreads.insert(cameraName, thread);

    worker->moveToThread(thread);
    connect(thread, &QThread::started, worker, &FFmpegWorker::startDecoding);
    connect(worker, &FFmpegWorker::finished, thread, &QThread::quit);
    connect(thread, &QThread::finished, worker, &QObject::deleteLater);
    connect(thread, &QThread::finished, thread, &QObject::deleteLater);

    QPointer<FFmpegWorker> weakWorker(worker);
    connect(thread, &QThread::finished, this, [this, cameraName, weakWorker]() {
        if (m_fullscreenWorkers.value(cameraName, nullptr) == weakWorker.data())
            m_fullscreenWorkers.remove(cameraName);
        if (m_fullscreenThreads.value(cameraName, nullptr) &&
            !m_fullscreenThreads.value(cameraName)->isRunning())
            m_fullscreenThreads.remove(cameraName);
    }, Qt::QueuedConnection);

    thread->start();
}

QObject* FrigateStreamManager::getFullscreenQueue(const QString& cameraName)
{
    if (cameraName.trimmed().isEmpty() || m_serverIp.trimmed().isEmpty())
        return nullptr;

    if (m_fullscreenQueues.contains(cameraName) &&
        m_fullscreenWorkers.contains(cameraName)) {
        return m_fullscreenQueues[cameraName];
    }

    // Reuse existing queue if present (worker died); otherwise create new.
    FrameQueue* queue = m_fullscreenQueues.value(cameraName, nullptr);
    if (!queue) {
        m_fullscreenFrameNotified.remove(cameraName);
        m_fullscreenIsTrueMain.remove(cameraName);

        queue = new FrameQueue(this);
        queue->setMaxSize(2);
        queue->resetReceived();
        m_fullscreenQueues.insert(cameraName, queue);

        connect(queue, &FrameQueue::frameReady, this,
                [this, cameraName, queue]() {
            if (m_fullscreenQueues.value(cameraName, nullptr) != queue)
                return;
            if (!m_fullscreenFrameNotified.contains(cameraName))
                m_fullscreenFrameNotified.insert(cameraName);
            emit fullscreenFrameReady(cameraName);
        }, Qt::QueuedConnection);
    } else {
        m_fullscreenFrameNotified.remove(cameraName);
        queue->resetReceived();
    }

    const int startStage = m_mainMissing.contains(cameraName) ? 1 : 0;
    startFullscreenWorker(cameraName, queue, startStage);

    return queue;
}

bool FrigateStreamManager::isFullscreenTrueMain(const QString& cameraName) const
{
    return m_fullscreenIsTrueMain.contains(cameraName);
}

QObject* FrigateStreamManager::getPlaybackQueue(const QString& cameraName)
{
    if (cameraName.trimmed().isEmpty() || m_server.trimmed().isEmpty())
        return nullptr;

    if (m_playbackQueues.contains(cameraName))
        return m_playbackQueues[cameraName];

    FrameQueue* queue = new FrameQueue(this);
    queue->setMaxSize(1);
    m_playbackQueues.insert(cameraName, queue);
    return queue;
}

void FrigateStreamManager::stopFullscreenInternal(const QString& cameraName)
{
    m_fullscreenFrameNotified.remove(cameraName);
    m_fullscreenIsTrueMain.remove(cameraName);

    QThread* thread = nullptr;
    if (m_fullscreenWorkers.contains(cameraName)) {
        FFmpegWorker* worker = m_fullscreenWorkers.take(cameraName);
        thread = m_fullscreenThreads.take(cameraName);
        stopWorkerThreadAsync(worker, thread);
    }

    if (m_fullscreenQueues.contains(cameraName)) {
        FrameQueue* q = m_fullscreenQueues.take(cameraName);
        retireFrameQueue(q, thread, this);
    }
}

void FrigateStreamManager::stopFullscreenStream(const QString& cameraName)
{
    stopFullscreenInternal(cameraName);
}

void FrigateStreamManager::stopAllFullscreenStreams()
{
    const QStringList names = m_fullscreenWorkers.keys() + m_fullscreenQueues.keys();
    const QSet<QString> unique(names.begin(), names.end());
    for (const QString& name : unique)
        stopFullscreenInternal(name);
}

void FrigateStreamManager::stopStream(const QString& cameraName)
{
    stopFullscreenInternal(cameraName);

    QThread* workerThread = nullptr;
    if (m_workers.contains(cameraName)) {
        FFmpegWorker* worker = m_workers.take(cameraName);
        workerThread = m_threads.take(cameraName);
        stopWorkerThreadAsync(worker, workerThread);
    }

    if (m_queues.contains(cameraName)) {
        FrameQueue* q = m_queues.take(cameraName);
        retireFrameQueue(q, workerThread, this);
    }

    for (bool fullscreen : { false, true }) {
        const QString key = statsKey(cameraName, fullscreen);
        m_statResolution.remove(key);
        m_statFps.remove(key);
        m_statBitrate.remove(key);
        m_statCodec.remove(key);
        m_statHwDevice.remove(key);
        m_statUsingHw.remove(key);
    }

    QThread* playbackThread = nullptr;
    if (m_playbackWorkers.contains(cameraName)) {
        FFmpegWorker* worker = m_playbackWorkers.take(cameraName);
        playbackThread = m_playbackThreads.take(cameraName);
        stopWorkerThreadAsync(worker, playbackThread);
    }

    if (m_playbackQueues.contains(cameraName)) {
        FrameQueue* q = m_playbackQueues.take(cameraName);
        retireFrameQueue(q, playbackThread, this);
    }
}

void FrigateStreamManager::stopAllStreams()
{
    stopAllFullscreenStreams();

    QStringList names = m_workers.keys() + m_playbackWorkers.keys()
                      + m_queues.keys() + m_playbackQueues.keys();
    names = QSet<QString>(names.begin(), names.end()).values();
    for (const QString& name : names)
        stopStream(name);

    m_workers.clear();
    m_threads.clear();
    m_playbackWorkers.clear();
    m_playbackThreads.clear();
    m_queues.clear();
    m_playbackQueues.clear();
}

void FrigateStreamManager::stopAllStreamsAndWait(int timeoutMs)
{
    if (timeoutMs < 100)
        timeoutMs = 100;

    QList<FFmpegWorker*> workers;
    QList<QThread*> threads;
    QHash<QThread*, QString> threadKeys;

    auto harvest = [&](QHash<QString, FFmpegWorker*>& wh,
                       QHash<QString, QThread*>& th) {
        const QStringList keys = wh.keys();
        for (const QString& k : keys) {
            workers.append(wh.take(k));
            if (th.contains(k)) {
                QThread* t = th.take(k);
                threads.append(t);
                threadKeys.insert(t, k);
            }
        }
        th.clear();
    };

    harvest(m_workers, m_threads);
    harvest(m_fullscreenWorkers, m_fullscreenThreads);
    harvest(m_playbackWorkers, m_playbackThreads);

    m_fullscreenFrameNotified.clear();
    m_fullscreenIsTrueMain.clear();
    m_statResolution.clear();
    m_statFps.clear();
    m_statBitrate.clear();
    m_statCodec.clear();
    m_statHwDevice.clear();
    m_statUsingHw.clear();

    for (FFmpegWorker* w : workers) {
        if (!w)
            continue;
        QObject::disconnect(w, nullptr, nullptr, nullptr);
        w->stopDecoding();
    }

    for (QThread* t : threads) {
        if (t)
            t->quit();
    }

    QSet<QString> stillRunning;
    const qint64 startMs = QDateTime::currentMSecsSinceEpoch();
    for (QThread* t : threads) {
        if (!t)
            continue;
        const int left = timeoutMs - int(QDateTime::currentMSecsSinceEpoch() - startMs);
        const unsigned long waitMs = left > 0 ? unsigned(left) : 1u;
        if (!t->wait(waitMs)) {
            qWarning() << "[FrigateStreamManager] Decode thread still running after"
                       << waitMs << "ms; allowing 1000ms more to exit";
            if (!t->wait(1000)) {
                qWarning() << "[FrigateStreamManager] Decode thread still running; leaving it to exit naturally";
                const QString key = threadKeys.value(t);
                if (!key.isEmpty())
                    stillRunning.insert(key);
            }
        }
    }

    auto dropQueues = [&stillRunning](QHash<QString, FrameQueue*>& qs) {
        const QStringList keys = qs.keys();
        for (const QString& key : keys) {
            if (stillRunning.contains(key))
                continue;
            FrameQueue* q = qs.take(key);
            if (!q)
                continue;
            q->setParent(nullptr);
            q->deleteLater();
        }
    };
    dropQueues(m_queues);
    dropQueues(m_fullscreenQueues);
    dropQueues(m_playbackQueues);
}

void FrigateStreamManager::restartStream(const QString& cameraName)
{
    // Keep queues so QML video items stay bound; only recycle workers.
    const bool hadGrid = m_queues.contains(cameraName);
    const bool hadFullscreen = m_fullscreenQueues.contains(cameraName);

    stopGridWorkerOnly(cameraName);

    if (m_fullscreenWorkers.contains(cameraName)) {
        FFmpegWorker* w = m_fullscreenWorkers.take(cameraName);
        QThread* t = m_fullscreenThreads.take(cameraName);
        stopWorkerThreadAsync(w, t);
    }

    if (hadGrid) {
        FrameQueue* q = m_queues.value(cameraName);
        if (q)
            startGridWorker(cameraName, q, 0);
    }
    if (hadFullscreen) {
        FrameQueue* q = m_fullscreenQueues.value(cameraName);
        if (q) {
            m_fullscreenFrameNotified.remove(cameraName);
            q->resetReceived();
            const int startStage = m_mainMissing.contains(cameraName) ? 1 : 0;
            startFullscreenWorker(cameraName, q, startStage);
        }
    }
}

void FrigateStreamManager::restartActiveStreams()
{
    QSet<QString> names;
    for (auto it = m_queues.constBegin(); it != m_queues.constEnd(); ++it)
        names.insert(it.key());
    for (auto it = m_fullscreenQueues.constBegin(); it != m_fullscreenQueues.constEnd(); ++it)
        names.insert(it.key());

    qInfo() << "[FrigateStreamManager] restartActiveStreams for" << names.size() << "cameras";
    for (const QString& name : names)
        restartStream(name);
}

QObject* FrigateStreamManager::getWorker(const QString& cameraName)
{
    Q_UNUSED(cameraName);
    return nullptr;
}

QObject* FrigateStreamManager::getPlaybackWorker(const QString& cameraName)
{
    Q_UNUSED(cameraName);
    return nullptr;
}

QString FrigateStreamManager::cameraResolution(const QString& cameraName, bool fullscreen) const
{
    return m_statResolution.value(statsKey(cameraName, fullscreen));
}

double FrigateStreamManager::cameraFps(const QString& cameraName, bool fullscreen) const
{
    return m_statFps.value(statsKey(cameraName, fullscreen), 0.0);
}

int FrigateStreamManager::cameraBitrateKbps(const QString& cameraName, bool fullscreen) const
{
    return m_statBitrate.value(statsKey(cameraName, fullscreen), 0);
}

qint64 FrigateStreamManager::cameraLastFrameAgeMs(const QString& cameraName, bool fullscreen) const
{
    FrameQueue* q = fullscreen ? m_fullscreenQueues.value(cameraName, nullptr)
                               : m_queues.value(cameraName, nullptr);
    if (!q)
        return -1;
    const qint64 last = q->lastFrameAtMs();
    if (last <= 0)
        return -1;
    return QDateTime::currentMSecsSinceEpoch() - last;
}

QString FrigateStreamManager::cameraCodec(const QString& cameraName, bool fullscreen) const
{
    return m_statCodec.value(statsKey(cameraName, fullscreen));
}

QString FrigateStreamManager::cameraHwDevice(const QString& cameraName, bool fullscreen) const
{
    return m_statHwDevice.value(statsKey(cameraName, fullscreen));
}

bool FrigateStreamManager::cameraUsingHw(const QString& cameraName, bool fullscreen) const
{
    return m_statUsingHw.value(statsKey(cameraName, fullscreen), false);
}

void FrigateStreamManager::disableHardwareForCamera(const QString& cameraName)
{
    if (cameraName.isEmpty())
        return;

    if (!m_softwareOnlyCameras.contains(cameraName)) {
        m_softwareOnlyCameras.insert(cameraName);
        QSettings settings(QSettings::NativeFormat, QSettings::UserScope,
                           QStringLiteral("PXOpen"), QStringLiteral("PX Open"));
        settings.setValue(QStringLiteral("stream/softwareDecodeCameras"),
                          QStringList(m_softwareOnlyCameras.values()));
        settings.sync();
    }

    const bool hadGrid = m_queues.contains(cameraName);
    const bool hadFullscreen = m_fullscreenQueues.contains(cameraName);
    stopStream(cameraName);
    if (hadGrid)
        getQueue(cameraName);
    if (hadFullscreen)
        getFullscreenQueue(cameraName);
}