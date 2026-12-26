#include "FrigateTimeline.h"
#include "HttpAuth.h"

#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QUrlQuery>
#include <QDateTime>
#include <QTimeZone>
#include <QStandardPaths>
#include <QDir>
#include <QFile>
#include <QUrl>
#include <algorithm>
#include <cmath>
#include <utility>

namespace {

// Soft-refresh window. Disk is always used for instant paint after restart;
// network still runs when this expires (or when forced).
constexpr qint64 kCacheTtlMs = 30 * 60 * 1000; // 30 minutes
constexpr int kEventPageLimit = 100;
constexpr int kMaxEventPages = 20;

QVariantList mergeTouchingOnly(QVariantList blocks, double gapTol = 120.0)
{
    if (blocks.isEmpty())
        return blocks;

    std::sort(blocks.begin(), blocks.end(), [](const QVariant& a, const QVariant& b) {
        return a.toMap().value(QStringLiteral("start")).toDouble()
             < b.toMap().value(QStringLiteral("start")).toDouble();
    });

    QVariantList out;
    QVariantMap cur = blocks.first().toMap();

    for (int i = 1; i < blocks.size(); ++i) {
        const QVariantMap next = blocks.at(i).toMap();
        const double cEnd = cur.value(QStringLiteral("end")).toDouble();
        const double nextStart = next.value(QStringLiteral("start")).toDouble();
        const double nextEnd = next.value(QStringLiteral("end")).toDouble();

        if (nextStart <= cEnd + gapTol) {
            if (nextEnd > cEnd)
                cur.insert(QStringLiteral("end"), nextEnd);
            const double curSize = cur.value(QStringLiteral("segment_size")).toDouble();
            const double nextSize = next.value(QStringLiteral("segment_size")).toDouble();
            if (curSize > 0 || nextSize > 0)
                cur.insert(QStringLiteral("segment_size"), curSize + nextSize);
        } else {
            out.append(cur);
            cur = next;
        }
    }
    out.append(cur);
    return out;
}

QVariantList capMotionPoints(QVariantList points, int maxKeep = 2000)
{
    if (points.size() <= maxKeep)
        return points;

    // Keep the strongest sample in each time bucket. Keeping only the global
    // top-N by motion drops entire stretches of the recording, which shows up
    // as large empty gaps on the timeline.
    std::sort(points.begin(), points.end(), [](const QVariant& a, const QVariant& b) {
        return a.toMap().value(QStringLiteral("start")).toDouble()
             < b.toMap().value(QStringLiteral("start")).toDouble();
    });

    const double first = points.first().toMap().value(QStringLiteral("start")).toDouble();
    const double last = points.last().toMap().value(QStringLiteral("start")).toDouble();
    const double span = qMax(1.0, last - first);
    const double bucketSec = qMax(1.0, std::ceil(span / double(maxKeep)));

    QVariantList out;
    out.reserve(maxKeep);
    double key = -1.0;
    QVariant best;
    double bestMotion = -1.0;
    for (const QVariant& v : std::as_const(points)) {
        const QVariantMap m = v.toMap();
        const double start = m.value(QStringLiteral("start")).toDouble();
        const double motion = m.value(QStringLiteral("motion")).toDouble();
        const double k = std::floor(start / bucketSec);
        if (k != key) {
            if (!best.isNull())
                out.append(best);
            key = k;
            best = v;
            bestMotion = motion;
        } else if (motion > bestMotion) {
            best = v;
            bestMotion = motion;
        }
    }
    if (!best.isNull())
        out.append(best);
    return out;
}

QString systemTzName()
{
    const QByteArray id = QTimeZone::systemTimeZoneId();
    if (!id.isEmpty())
        return QString::fromUtf8(id);
    return QStringLiteral("UTC");
}

QString sanitizeKey(QString s)
{
    for (QChar& c : s) {
        if (!c.isLetterOrNumber() && c != QLatin1Char('-') && c != QLatin1Char('_')
            && c != QLatin1Char('.'))
            c = QLatin1Char('_');
    }
    if (s.isEmpty())
        s = QStringLiteral("default");
    return s;
}

QString serverKey(const QString& server)
{
    QUrl u(server);
    QString host = u.host();
    if (host.isEmpty())
        host = server;
    const int port = u.port(80);
    return sanitizeKey(host + QLatin1Char('_') + QString::number(port));
}

QString cacheRoot()
{
    const QString base = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    const QString dir = base + QStringLiteral("/timeline_cache");
    QDir().mkpath(dir);
    return dir;
}

QString cacheFilePath(const QString& server, const QString& kind, const QString& cameraKey)
{
    const QString dir = cacheRoot() + QLatin1Char('/') + serverKey(server);
    QDir().mkpath(dir);
    return dir + QLatin1Char('/') + sanitizeKey(kind) + QLatin1Char('_')
         + sanitizeKey(cameraKey) + QStringLiteral(".json");
}

bool readCacheFile(const QString& path, QJsonObject* outObj, qint64* outSavedAtMs)
{
    if (!outObj)
        return false;
    QFile f(path);
    if (!f.exists() || !f.open(QIODevice::ReadOnly))
        return false;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    f.close();
    if (!doc.isObject())
        return false;
    const QJsonObject root = doc.object();
    if (outSavedAtMs)
        *outSavedAtMs = static_cast<qint64>(root.value(QStringLiteral("savedAt")).toDouble(0));
    *outObj = root;
    return true;
}

void writeCacheFile(const QString& path, const QJsonObject& payload)
{
    QJsonObject root = payload;
    root.insert(QStringLiteral("savedAt"),
                static_cast<double>(QDateTime::currentMSecsSinceEpoch()));
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return;
    f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    f.close();
}

bool cacheIsFresh(qint64 savedAtMs)
{
    if (savedAtMs <= 0)
        return false;
    return (QDateTime::currentMSecsSinceEpoch() - savedAtMs) < kCacheTtlMs;
}

bool diskCacheFresh(const QString& server, const QString& kind, const QString& cameraKey)
{
    if (server.isEmpty())
        return false;
    QJsonObject root;
    qint64 savedAt = 0;
    if (!readCacheFile(cacheFilePath(server, kind, cameraKey), &root, &savedAt))
        return false;
    return cacheIsFresh(savedAt);
}

QVariantList jsonArrayToList(const QJsonArray& arr)
{
    QVariantList list;
    list.reserve(arr.size());
    for (const QJsonValue& v : arr)
        list.append(v.toVariant());
    return list;
}

QJsonArray listToJsonArray(const QVariantList& list)
{
    return QJsonArray::fromVariantList(list);
}

bool loadListFromDisk(const QString& server, const QString& kind, const QString& key,
                      QVariantList* out)
{
    if (!out || server.isEmpty())
        return false;
    QJsonObject root;
    qint64 savedAt = 0;
    if (!readCacheFile(cacheFilePath(server, kind, key), &root, &savedAt))
        return false;
    *out = jsonArrayToList(root.value(QStringLiteral("data")).toArray());
    return !out->isEmpty() || root.contains(QStringLiteral("data"));
}

// One recordings cache file per camera. It holds a "live" range plus any
// calendar-day ranges, so switching days never overwrites the live window.
bool loadRecordingRangeFromDisk(const QString& server, const QString& cameraId,
                                const QString& rangeKey, QVariantList* out, qint64* outSavedAt)
{
    if (!out || server.isEmpty())
        return false;
    QJsonObject root;
    qint64 ignored = 0;
    if (!readCacheFile(cacheFilePath(server, QStringLiteral("rec"), cameraId), &root, &ignored))
        return false;

    QJsonObject entry;
    const QJsonObject ranges = root.value(QStringLiteral("ranges")).toObject();
    if (ranges.contains(rangeKey)) {
        entry = ranges.value(rangeKey).toObject();
    } else if (rangeKey == QLatin1String("live") && root.contains(QStringLiteral("data"))) {
        // Legacy single-range file.
        entry.insert(QStringLiteral("data"), root.value(QStringLiteral("data")));
        entry.insert(QStringLiteral("savedAt"), root.value(QStringLiteral("savedAt")));
    } else {
        return false;
    }

    *out = jsonArrayToList(entry.value(QStringLiteral("data")).toArray());
    if (outSavedAt)
        *outSavedAt = static_cast<qint64>(entry.value(QStringLiteral("savedAt")).toDouble(0));
    return true;
}

bool recordingRangeFresh(const QString& server, const QString& cameraId, const QString& rangeKey)
{
    QVariantList ignored;
    qint64 savedAt = 0;
    if (!loadRecordingRangeFromDisk(server, cameraId, rangeKey, &ignored, &savedAt))
        return false;
    return cacheIsFresh(savedAt);
}

void saveRecordingRangeToDisk(const QString& server, const QString& cameraId,
                              const QString& rangeKey, const QVariantList& segments)
{
    if (server.isEmpty())
        return;
    const QString path = cacheFilePath(server, QStringLiteral("rec"), cameraId);
    QJsonObject root;
    qint64 ignored = 0;
    readCacheFile(path, &root, &ignored);

    QJsonObject ranges = root.value(QStringLiteral("ranges")).toObject();
    if (!ranges.contains(QLatin1String("live")) && root.contains(QStringLiteral("data"))) {
        QJsonObject legacy;
        legacy.insert(QStringLiteral("data"), root.value(QStringLiteral("data")));
        legacy.insert(QStringLiteral("savedAt"), root.value(QStringLiteral("savedAt")));
        ranges.insert(QStringLiteral("live"), legacy);
    }
    QJsonObject entry;
    entry.insert(QStringLiteral("data"), listToJsonArray(segments));
    entry.insert(QStringLiteral("savedAt"),
                 static_cast<double>(QDateTime::currentMSecsSinceEpoch()));
    ranges.insert(rangeKey, entry);
    root.insert(QStringLiteral("ranges"), ranges);
    root.remove(QStringLiteral("data"));
    root.remove(QStringLiteral("savedAt"));

    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return;
    f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    f.close();
}

bool loadStringListFromDisk(const QString& server, const QString& kind, const QString& key,
                            QStringList* out)
{
    if (!out || server.isEmpty())
        return false;
    QJsonObject root;
    qint64 savedAt = 0;
    if (!readCacheFile(cacheFilePath(server, kind, key), &root, &savedAt))
        return false;
    out->clear();
    for (const QJsonValue& v : root.value(QStringLiteral("data")).toArray())
        out->append(v.toString());
    return true;
}

void saveListToDisk(const QString& server, const QString& kind, const QString& key,
                    const QVariantList& data)
{
    if (server.isEmpty())
        return;
    QJsonObject payload;
    payload.insert(QStringLiteral("data"), listToJsonArray(data));
    writeCacheFile(cacheFilePath(server, kind, key), payload);
}

void saveStringListToDisk(const QString& server, const QString& kind, const QString& key,
                          const QStringList& data)
{
    if (server.isEmpty())
        return;
    QJsonArray arr;
    for (const QString& d : data)
        arr.append(d);
    QJsonObject payload;
    payload.insert(QStringLiteral("data"), arr);
    writeCacheFile(cacheFilePath(server, kind, key), payload);
}

QString eventsWindowKey(const QString& cameraId, qint64 afterSec, qint64 beforeSec)
{
    const QString base = cameraId.isEmpty() ? QStringLiteral("__all__") : cameraId;
    return QStringLiteral("%1_%2_%3")
        .arg(base)
        .arg(afterSec / 3600)
        .arg(beforeSec / 3600);
}

void removeCameraDiskFiles(const QString& server, const QString& cameraId)
{
    if (server.isEmpty() || cameraId.isEmpty())
        return;
    QFile::remove(cacheFilePath(server, QStringLiteral("rec"), cameraId));
    QFile::remove(cacheFilePath(server, QStringLiteral("days"), cameraId));
    QFile::remove(cacheFilePath(server, QStringLiteral("evt"), cameraId));
    QFile::remove(cacheFilePath(server, QStringLiteral("mot"), cameraId));

    const QString dirPath = cacheRoot() + QLatin1Char('/') + serverKey(server);
    QDir dir(dirPath);
    const QString prefix = QStringLiteral("evt_") + sanitizeKey(cameraId)
                         + QLatin1Char('_');
    const QStringList files = dir.entryList(QStringList{prefix + QStringLiteral("*.json")},
                                            QDir::Files);
    for (const QString& name : files)
        dir.remove(name);
}

QVariantList parseEventsJson(const QByteArray& data, const QString& server,
                             const QString& cameraId)
{
    QVariantList events;
    const QJsonDocument doc = QJsonDocument::fromJson(data);
    if (!doc.isArray())
        return events;

    QString base = server;
    while (base.endsWith(QLatin1Char('/')))
        base.chop(1);

    for (const QJsonValue& v : doc.array()) {
        const QJsonObject o = v.toObject();
        const QString cam = o.value(QStringLiteral("camera")).toString();
        if (!cameraId.isEmpty() && !cam.isEmpty() && cam != cameraId)
            continue;

        double start = o.value(QStringLiteral("start_time")).toDouble();
        double end   = o.value(QStringLiteral("end_time")).toDouble();
        if (end <= 0.0)
            end = start;

        const QString id = o.value(QStringLiteral("id")).toString();
        const QString label = o.value(QStringLiteral("label")).toString();

        double score = o.value(QStringLiteral("score")).toDouble();
        if (score <= 0.0) {
            const QJsonObject dataObj = o.value(QStringLiteral("data")).toObject();
            score = dataObj.value(QStringLiteral("top_score")).toDouble();
            if (score <= 0.0)
                score = dataObj.value(QStringLiteral("score")).toDouble();
        }

        QVariantMap ev;
        ev.insert(QStringLiteral("id"), id);
        ev.insert(QStringLiteral("camera"), cam.isEmpty() ? cameraId : cam);
        ev.insert(QStringLiteral("label"), label);
        ev.insert(QStringLiteral("start"), start);
        ev.insert(QStringLiteral("end"), end);
        ev.insert(QStringLiteral("score"), score);
        ev.insert(QStringLiteral("has_snapshot"),
                  o.value(QStringLiteral("has_snapshot")).toBool());
        ev.insert(QStringLiteral("has_clip"),
                  o.value(QStringLiteral("has_clip")).toBool());

        const bool hasSnapshot = o.value(QStringLiteral("has_snapshot")).toBool();
        const bool hasClip = o.value(QStringLiteral("has_clip")).toBool();
        if ((hasSnapshot || hasClip) && !id.isEmpty() && !base.isEmpty()) {
            ev.insert(QStringLiteral("thumbnail"),
                      base + QStringLiteral("/api/events/") + id
                          + QStringLiteral("/thumbnail.jpg"));
            if (hasSnapshot)
                ev.insert(QStringLiteral("snapshot"),
                          base + QStringLiteral("/api/events/") + id
                              + QStringLiteral("/snapshot.jpg"));
        }

        events.append(ev);
    }

    std::sort(events.begin(), events.end(), [](const QVariant& a, const QVariant& b) {
        return a.toMap().value(QStringLiteral("start")).toDouble()
             > b.toMap().value(QStringLiteral("start")).toDouble();
    });
    return events;
}

} // namespace

FrigateTimeline::FrigateTimeline(QObject* parent)
    : QObject(parent),
      m_net(new AuthNetworkAccessManager(this))
{
}

void FrigateTimeline::setServer(const QString& server)
{
    m_server = server;
    while (m_server.endsWith(QLatin1Char('/')))
        m_server.chop(1);
    m_recordingsRequestSerial.clear();
}

void FrigateTimeline::setModuleServer(const QString& server)
{
    m_moduleServer = server;
    while (m_moduleServer.endsWith(QLatin1Char('/')))
        m_moduleServer.chop(1);
}

void FrigateTimeline::loadRecordings(const QString& cameraId)
{
    if (m_server.isEmpty() || cameraId.isEmpty()) {
        m_recordingsByCamera[cameraId] = QVariantList();
        emit recordingsLoaded(cameraId, QVariantList());
        emit recordingsRefreshFinished(cameraId);
        return;
    }

    // Memory → disk → emit immediately (survives app restart)
    if (m_recordingsByCamera.contains(cameraId)) {
        emit recordingsLoaded(cameraId, m_recordingsByCamera.value(cameraId));
    } else {
        QVariantList fromDisk;
        if (loadRecordingRangeFromDisk(m_server, cameraId, QLatin1String("live"),
                                       &fromDisk, nullptr)) {
            m_recordingsByCamera[cameraId] = fromDisk;
            emit recordingsLoaded(cameraId, fromDisk);
        }
    }

    if (m_recordingDaysByCamera.contains(cameraId)) {
        emit recordingDaysLoaded(cameraId, m_recordingDaysByCamera.value(cameraId));
    } else {
        QStringList daysDisk;
        if (loadStringListFromDisk(m_server, QStringLiteral("days"), cameraId, &daysDisk)) {
            m_recordingDaysByCamera[cameraId] = daysDisk;
            emit recordingDaysLoaded(cameraId, daysDisk);
        }
    }

    // Always keep calendar days reasonably fresh
    if (!diskCacheFresh(m_server, QStringLiteral("days"), cameraId))
        loadRecordingDays(cameraId);

    if (recordingRangeFresh(m_server, cameraId, QLatin1String("live"))) {
        emit recordingsRefreshFinished(cameraId);
        return;
    }

    const qint64 nowSec = QDateTime::currentSecsSinceEpoch();
    loadRecordingsRange(cameraId, nowSec - 24 * 3600, nowSec);
}

void FrigateTimeline::loadRecordingsRange(const QString& cameraId, qint64 afterSec, qint64 beforeSec,
                                          bool dayRange)
{
    if (m_server.isEmpty() || cameraId.isEmpty()) {
        if (!dayRange)
            m_recordingsByCamera[cameraId] = QVariantList();
        emit recordingsLoaded(cameraId, QVariantList());
        emit recordingsRefreshFinished(cameraId);
        return;
    }

    // All ranges live in the camera's single cache file. Only the in-memory
    // key is composite so a day never replaces the recent/live window.
    const QString rangeKey = dayRange ? QString::number(afterSec) : QLatin1String("live");
    const QString cacheKey = dayRange
            ? cameraId + QLatin1Char('|') + rangeKey
            : cameraId;

    if (dayRange) {
        if (m_recordingsByCamera.contains(cacheKey)) {
            emit recordingsLoaded(cameraId, m_recordingsByCamera.value(cacheKey));
            emit recordingsRefreshFinished(cameraId);
            return;
        }
        QVariantList fromDisk;
        if (loadRecordingRangeFromDisk(m_server, cameraId, rangeKey, &fromDisk, nullptr)) {
            m_recordingsByCamera[cacheKey] = fromDisk;
            emit recordingsLoaded(cameraId, fromDisk);
        }
        if (recordingRangeFresh(m_server, cameraId, rangeKey)) {
            emit recordingsRefreshFinished(cameraId);
            return;
        }
    }

    // Only one in-flight request per range key. Several UI paths ask for the
    // same live window at once; the server processes them slowly, so extra
    // requests only delay the one that actually updates the timeline.
    if (m_recordingsRequestActive.value(cacheKey, false))
        return;
    m_recordingsRequestActive.insert(cacheKey, true);

    // Serialise per range, not per camera: a live refresh must not discard a
    // calendar-day response (or vice versa).
    const quint64 requestId = ++m_recordingsRequestSerial[cacheKey];

    QUrl url(QStringLiteral("%1/api/%2/recordings").arg(m_server, cameraId));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("after"), QString::number(afterSec));
    query.addQueryItem(QStringLiteral("before"), QString::number(beforeSec));
    url.setQuery(query);

    QNetworkRequest req(url);
    QNetworkReply* reply = m_net->get(req);

    connect(reply, &QNetworkReply::finished, this,
            [this, reply, cameraId, cacheKey, rangeKey, requestId]() {
        const QByteArray data = reply->readAll();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QNetworkReply::NetworkError networkError = reply->error();
        reply->deleteLater();
        m_recordingsRequestActive.remove(cacheKey);

        // Ignore a stale response from a previously selected day/range, but
        // still report completion so the UI doesn't stay stuck on
        // "Timeline loading" while a newer request is in flight.
        if (m_recordingsRequestSerial.value(cacheKey) != requestId) {
                emit recordingsRefreshFinished(cameraId);
            return;
        }

        // A failed/cancelled request has no authoritative day data. Do not
        // overwrite the cached timeline or emit an empty replacement for it.
        if (networkError != QNetworkReply::NoError || status < 200 || status >= 400) {
                emit recordingsRefreshFinished(cameraId);
            return;
        }

        QVariantList segments;
        const QJsonDocument doc = QJsonDocument::fromJson(data);
        if (doc.isArray()) {
            for (const QJsonValue& v : doc.array()) {
                const QJsonObject o = v.toObject();
                double start = o.value(QStringLiteral("start_time")).toDouble();
                double end   = o.value(QStringLiteral("end_time")).toDouble();
                if (start <= 0.0)
                    start = o.value(QStringLiteral("start")).toDouble();
                if (end <= 0.0)
                    end = o.value(QStringLiteral("end")).toDouble();
                if (end <= start)
                    continue;

                QVariantMap seg;
                seg.insert(QStringLiteral("start"), start);
                seg.insert(QStringLiteral("end"), end);
                seg.insert(QStringLiteral("segment_size"),
                           o.value(QStringLiteral("segment_size")).toDouble());
                segments.append(seg);
            }
        }

        segments = mergeTouchingOnly(segments, 120.0);
        m_recordingsByCamera[cacheKey] = segments;
        saveRecordingRangeToDisk(m_server, cameraId, rangeKey, segments);
        emit recordingsLoaded(cameraId, segments);
        emit recordingsRefreshFinished(cameraId);
    });
}

void FrigateTimeline::loadRecordingDays(const QString& cameraId)
{
    if (m_server.isEmpty() || cameraId.isEmpty()) {
        m_recordingDaysByCamera[cameraId] = QStringList();
        emit recordingDaysLoaded(cameraId, QStringList());
        return;
    }

    if (m_recordingDaysByCamera.contains(cameraId)) {
        emit recordingDaysLoaded(cameraId, m_recordingDaysByCamera.value(cameraId));
    } else {
        QStringList daysDisk;
        if (loadStringListFromDisk(m_server, QStringLiteral("days"), cameraId, &daysDisk)) {
            m_recordingDaysByCamera[cameraId] = daysDisk;
            emit recordingDaysLoaded(cameraId, daysDisk);
        }
    }

    if (diskCacheFresh(m_server, QStringLiteral("days"), cameraId))
        return;

    QUrl url(QStringLiteral("%1/api/recordings/summary").arg(m_server));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("cameras"), cameraId);
    query.addQueryItem(QStringLiteral("timezone"), systemTzName());
    url.setQuery(query);

    QNetworkRequest req(url);
    QNetworkReply* reply = m_net->get(req);

    connect(reply, &QNetworkReply::finished, this, [this, reply, cameraId]() {
        const QByteArray data = reply->readAll();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        reply->deleteLater();

        QStringList days;
        if (status < 400) {
            const QJsonDocument doc = QJsonDocument::fromJson(data);
            if (doc.isObject()) {
                const QJsonObject obj = doc.object();
                for (auto it = obj.begin(); it != obj.end(); ++it) {
                    if (it.key().size() >= 10)
                        days.append(it.key().left(10));
                }
            }
        }

        if (!days.isEmpty()) {
            days.removeDuplicates();
            days.sort();
            m_recordingDaysByCamera[cameraId] = days;
            saveStringListToDisk(m_server, QStringLiteral("days"), cameraId, days);
            emit recordingDaysLoaded(cameraId, days);
            return;
        }

        QUrl url2(QStringLiteral("%1/api/%2/recordings/summary").arg(m_server, cameraId));
        QUrlQuery q2;
        q2.addQueryItem(QStringLiteral("timezone"), systemTzName());
        url2.setQuery(q2);

        QNetworkRequest req2(url2);
        QNetworkReply* reply2 = m_net->get(req2);
        connect(reply2, &QNetworkReply::finished, this, [this, reply2, cameraId]() {
            const QByteArray data2 = reply2->readAll();
            const int status2 = reply2->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            reply2->deleteLater();

            QStringList days2;
            if (status2 < 400) {
                const QJsonDocument doc2 = QJsonDocument::fromJson(data2);
                if (doc2.isArray()) {
                    for (const QJsonValue& v : doc2.array()) {
                        const QJsonObject o = v.toObject();
                        QString date = o.value(QStringLiteral("date")).toString();
                        if (date.isEmpty()) {
                            const QString hour = o.value(QStringLiteral("hour")).toString();
                            if (hour.size() >= 10)
                                date = hour.left(10);
                        }
                        if (date.size() >= 10)
                            days2.append(date.left(10));
                    }
                } else if (doc2.isObject()) {
                    const QJsonObject root = doc2.object();
                    for (auto it = root.begin(); it != root.end(); ++it) {
                        if (it.key().size() >= 10)
                            days2.append(it.key().left(10));
                    }
                }
            }

            days2.removeDuplicates();
            days2.sort();
            m_recordingDaysByCamera[cameraId] = days2;
            saveStringListToDisk(m_server, QStringLiteral("days"), cameraId, days2);
            emit recordingDaysLoaded(cameraId, days2);
        });
    });
}

void FrigateTimeline::fetchEventsPage(
    const QString& cameraId, qint64 afterSec, double beforeSec,
    QVariantList accumulated, int pageCount,
    const std::function<void(const QVariantList&)>& done)
{
    if (m_server.isEmpty() || pageCount >= kMaxEventPages) {
        done(accumulated);
        return;
    }

    QString base = m_server;
    while (base.endsWith(QLatin1Char('/')))
        base.chop(1);

    QUrl url(base + QStringLiteral("/api/events"));
    QUrlQuery query;
    if (!cameraId.isEmpty())
        query.addQueryItem(QStringLiteral("cameras"), cameraId);
    query.addQueryItem(QStringLiteral("after"), QString::number(afterSec));
    query.addQueryItem(QStringLiteral("before"), QString::number(beforeSec, 'f', 6));
    query.addQueryItem(QStringLiteral("limit"), QString::number(kEventPageLimit));
    query.addQueryItem(QStringLiteral("include_thumbnails"), QStringLiteral("0"));
    url.setQuery(query);

    QNetworkRequest req(url);
    QNetworkReply* reply = m_net->get(req);
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, cameraId, afterSec, beforeSec, accumulated, pageCount, done]() mutable {
        const QByteArray data = reply->readAll();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        reply->deleteLater();

        const QVariantList page = (status < 400)
            ? parseEventsJson(data, m_server, cameraId)
            : QVariantList();
        accumulated.append(page);

        const int nextPageCount = pageCount + 1;
        if (page.size() >= kEventPageLimit && nextPageCount < kMaxEventPages
            && !page.isEmpty()) {
            const double oldest = page.last().toMap().value(QStringLiteral("start")).toDouble();
            const double nextBefore = oldest - 0.001;
            if (nextBefore > static_cast<double>(afterSec)) {
                fetchEventsPage(cameraId, afterSec, nextBefore, accumulated,
                                nextPageCount, done);
                return;
            }
        }
        done(accumulated);
    });
}

void FrigateTimeline::loadEvents(const QString& cameraId)
{
    const qint64 nowSec = QDateTime::currentSecsSinceEpoch();
    loadEventsRange(cameraId, nowSec - 24 * 3600, nowSec);
}

void FrigateTimeline::loadEventsRange(const QString& cameraId, qint64 afterSec, qint64 beforeSec)
{
    const QString windowKey = eventsWindowKey(cameraId, afterSec, beforeSec);
    if (m_server.isEmpty()) {
        const QString plainKey = cameraId.isEmpty() ? QStringLiteral("__all__") : cameraId;
        m_eventsByCamera[plainKey] = QVariantList();
        m_eventWindowCache[windowKey] = QVariantList();
        emit eventsLoaded(cameraId, QVariantList());
        return;
    }

    if (m_eventWindowCache.contains(windowKey)) {
        emit eventsLoaded(cameraId, m_eventWindowCache.value(windowKey));
    } else {
        QVariantList fromDisk;
        if (loadListFromDisk(m_server, QStringLiteral("evt"), windowKey, &fromDisk)) {
            m_eventWindowCache[windowKey] = fromDisk;
            emit eventsLoaded(cameraId, fromDisk);
        }
    }

    if (diskCacheFresh(m_server, QStringLiteral("evt"), windowKey))
        return;

    fetchEventsPage(cameraId, afterSec, static_cast<double>(beforeSec), {}, 0,
                    [this, cameraId, windowKey](const QVariantList& events) {
        const QString plainKey = cameraId.isEmpty() ? QStringLiteral("__all__") : cameraId;
        m_eventsByCamera[plainKey] = events;
        m_eventWindowCache[windowKey] = events;
        saveListToDisk(m_server, QStringLiteral("evt"), windowKey, events);
        emit eventsLoaded(cameraId, events);
    });
}

// Lightweight notification poll: never touches m_eventsByCamera or the disk
// cache, so a short 60-second window cannot clobber the event panel's range.
void FrigateTimeline::pollRecentEvents(qint64 afterSec, qint64 beforeSec)
{
    if (m_server.isEmpty()) {
        emit recentEventsLoaded(QVariantList());
        return;
    }

    fetchEventsPage(QString(), afterSec, static_cast<double>(beforeSec), {}, 0,
                    [this](const QVariantList& events) {
        emit recentEventsLoaded(events);
    });
}

void FrigateTimeline::loadMotionActivity(const QString& cameraId)
{
    if (cameraId.isEmpty())
        return;

    // 1) RAM  2) disk  3) emit so ticks show after app restart
    if (m_motionByCamera.contains(cameraId)) {
        emit motionActivityLoaded(cameraId, m_motionByCamera.value(cameraId));
    } else if (!m_server.isEmpty()) {
        QVariantList fromDisk;
        if (loadListFromDisk(m_server, QStringLiteral("mot"), cameraId, &fromDisk)
            && !fromDisk.isEmpty()) {
            m_motionByCamera[cameraId] = fromDisk;
            emit motionActivityLoaded(cameraId, fromDisk);
        }
    }

    if (m_server.isEmpty())
        return;

    // Skip network only while disk/RAM is still fresh
    if (diskCacheFresh(m_server, QStringLiteral("mot"), cameraId)
        && m_motionByCamera.contains(cameraId)
        && !m_motionByCamera.value(cameraId).isEmpty())
        return;

    const qint64 nowSec = QDateTime::currentSecsSinceEpoch();
    loadMotionActivityRange(cameraId, nowSec - 24 * 3600, nowSec);
}

void FrigateTimeline::loadMotionActivityRange(const QString& cameraId, qint64 afterSec, qint64 beforeSec)
{
    if (m_server.isEmpty() || cameraId.isEmpty()) {
        m_motionByCamera[cameraId] = QVariantList();
        emit motionActivityLoaded(cameraId, QVariantList());
        return;
    }

    // Instant paint from memory/disk before network returns
    if (m_motionByCamera.contains(cameraId)) {
        emit motionActivityLoaded(cameraId, m_motionByCamera.value(cameraId));
    } else {
        QVariantList fromDisk;
        if (loadListFromDisk(m_server, QStringLiteral("mot"), cameraId, &fromDisk)
            && !fromDisk.isEmpty()) {
            m_motionByCamera[cameraId] = fromDisk;
            emit motionActivityLoaded(cameraId, fromDisk);
        }
    }

    QUrl url(QStringLiteral("%1/api/review/activity/motion").arg(m_server));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("cameras"), cameraId);
    query.addQueryItem(QStringLiteral("after"), QString::number(afterSec));
    query.addQueryItem(QStringLiteral("before"), QString::number(beforeSec));
    query.addQueryItem(QStringLiteral("scale"), QStringLiteral("300"));
    url.setQuery(query);

    QNetworkRequest req(url);
    QNetworkReply* reply = m_net->get(req);

    connect(reply, &QNetworkReply::finished, this, [this, reply, cameraId]() {
        const QByteArray data = reply->readAll();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        reply->deleteLater();

        QVariantList points;
        if (status < 400) {
            const QJsonDocument doc = QJsonDocument::fromJson(data);
            if (doc.isArray()) {
                for (const QJsonValue& v : doc.array()) {
                    const QJsonObject o = v.toObject();
                    const QString cam = o.value(QStringLiteral("camera")).toString();
                    if (!cam.isEmpty() && cam != cameraId)
                        continue;

                    const double motion = o.value(QStringLiteral("motion")).toDouble();
                    if (motion <= 0.0)
                        continue;

                    double start = o.value(QStringLiteral("start_time")).toDouble();
                    if (start <= 0.0)
                        start = o.value(QStringLiteral("start")).toDouble();
                    if (start <= 0.0)
                        continue;

                    QVariantMap pt;
                    pt.insert(QStringLiteral("start"), start);
                    pt.insert(QStringLiteral("motion"), motion);
                    points.append(pt);
                }
            }
        }

        // Keep previous disk/RAM ticks if network failed or returned empty
        if (points.isEmpty() && m_motionByCamera.contains(cameraId)
            && !m_motionByCamera.value(cameraId).isEmpty()) {
            emit motionActivityLoaded(cameraId, m_motionByCamera.value(cameraId));
            return;
        }

        points = capMotionPoints(points, 2000);
        m_motionByCamera[cameraId] = points;
        saveListToDisk(m_server, QStringLiteral("mot"), cameraId, points);
        emit motionActivityLoaded(cameraId, points);
    });
}

QVariantList FrigateTimeline::getRecordings(const QString& cameraId) const
{
    if (m_recordingsByCamera.contains(cameraId))
        return m_recordingsByCamera.value(cameraId);

    // Hydrate from disk so QML can paint without waiting for load*()
    if (!m_server.isEmpty() && !cameraId.isEmpty()) {
        QVariantList fromDisk;
        if (loadRecordingRangeFromDisk(m_server, cameraId, QLatin1String("live"),
                                       &fromDisk, nullptr))
            return fromDisk;
    }
    return {};
}

QVariantList FrigateTimeline::getEvents(const QString& cameraId) const
{
    const QString key = cameraId.isEmpty() ? QStringLiteral("__all__") : cameraId;
    if (m_eventsByCamera.contains(key))
        return m_eventsByCamera.value(key);

    if (!m_server.isEmpty()) {
        QVariantList fromDisk;
        if (loadListFromDisk(m_server, QStringLiteral("evt"), key, &fromDisk))
            return fromDisk;
    }
    return {};
}

QVariantList FrigateTimeline::getMotionActivity(const QString& cameraId) const
{
    if (m_motionByCamera.contains(cameraId))
        return m_motionByCamera.value(cameraId);

    // Critical for ticks after app restart when QML calls getMotionActivity first
    if (!m_server.isEmpty() && !cameraId.isEmpty()) {
        QVariantList fromDisk;
        if (loadListFromDisk(m_server, QStringLiteral("mot"), cameraId, &fromDisk))
            return fromDisk;
    }
    return {};
}

QStringList FrigateTimeline::getRecordingDays(const QString& cameraId) const
{
    if (m_recordingDaysByCamera.contains(cameraId))
        return m_recordingDaysByCamera.value(cameraId);

    if (!m_server.isEmpty() && !cameraId.isEmpty()) {
        QStringList fromDisk;
        if (loadStringListFromDisk(m_server, QStringLiteral("days"), cameraId, &fromDisk))
            return fromDisk;
    }
    return {};
}

void FrigateTimeline::loadPlaybackWindow(const QString& cameraId, qint64 timestampMs)
{
    if (m_moduleServer.isEmpty() || cameraId.isEmpty())
        return;

    QUrl url(QStringLiteral("%1/api/playback/%2?timestamp=%3")
                 .arg(m_moduleServer, cameraId, QString::number(timestampMs)));
    QNetworkRequest req(url);
    QNetworkReply* reply = m_net->get(req);
    connect(reply, &QNetworkReply::finished, this, [reply]() {
        reply->deleteLater();
    });
}

void FrigateTimeline::clearCamera(const QString& cameraId)
{
    m_recordingsByCamera.remove(cameraId);
    m_recordingsRequestSerial.remove(cameraId);
    const QString eventKey = cameraId.isEmpty() ? QStringLiteral("__all__") : cameraId;
    m_eventsByCamera.remove(eventKey);
    const QString windowPrefix = eventKey + QLatin1Char('_');
    for (auto it = m_eventWindowCache.begin(); it != m_eventWindowCache.end(); ) {
        if (it.key().startsWith(windowPrefix))
            it = m_eventWindowCache.erase(it);
        else
            ++it;
    }
    m_motionByCamera.remove(cameraId);
    m_recordingDaysByCamera.remove(cameraId);
    removeCameraDiskFiles(m_server, cameraId);
}
