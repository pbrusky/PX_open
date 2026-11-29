#include "LogService.h"

#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMutexLocker>
#include <QSettings>
#include <QStandardPaths>
#include <QUrl>

namespace {
QString settingsKey(const QString& name)
{
    return QStringLiteral("logging/") + name;
}
}

LogService* LogService::instance()
{
    static LogService* service = new LogService();
    return service;
}

LogService::LogService(QObject* parent)
    : QObject(parent)
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    m_filePath = QDir(dir).filePath(QStringLiteral("px_open.log"));

    QSettings settings(QSettings::NativeFormat, QSettings::UserScope,
                       QStringLiteral("PXOpen"), QStringLiteral("PX Open"));
    m_enabled = settings.value(settingsKey(QStringLiteral("enabled")),
                               settings.value(QStringLiteral("general/loggingEnabled"), false)).toBool();
    m_logDecode = settings.value(settingsKey(QStringLiteral("logDecode")), true).toBool();
    m_logStream = settings.value(settingsKey(QStringLiteral("logStream")), true).toBool();
    m_logStats = settings.value(settingsKey(QStringLiteral("logStats")), false).toBool();
    m_logDiscovery = settings.value(settingsKey(QStringLiteral("logDiscovery")), true).toBool();
}

void LogService::setEnabled(bool enabled)
{
    {
        QMutexLocker locker(&m_mutex);
        if (m_enabled == enabled)
            return;
        m_enabled = enabled;
    }

    QSettings settings(QSettings::NativeFormat, QSettings::UserScope,
                       QStringLiteral("PXOpen"), QStringLiteral("PX Open"));
    settings.setValue(settingsKey(QStringLiteral("enabled")), enabled);
    settings.sync();

    emit enabledChanged();
    write(QStringLiteral("LOG"), enabled ? QStringLiteral("Logging enabled")
                                         : QStringLiteral("Logging disabled"));
}

void LogService::setOption(const QString& key, bool value)
{
    {
        QMutexLocker locker(&m_mutex);
        bool* target = nullptr;
        if (key == QStringLiteral("logDecode")) target = &m_logDecode;
        else if (key == QStringLiteral("logStream")) target = &m_logStream;
        else if (key == QStringLiteral("logStats")) target = &m_logStats;
        else if (key == QStringLiteral("logDiscovery")) target = &m_logDiscovery;
        if (!target || *target == value)
            return;
        *target = value;
    }

    QSettings settings(QSettings::NativeFormat, QSettings::UserScope,
                       QStringLiteral("PXOpen"), QStringLiteral("PX Open"));
    settings.setValue(settingsKey(key), value);
    settings.sync();

    emit optionsChanged();
}

void LogService::rotateIfNeeded()
{
    QFileInfo info(m_filePath);
    if (!info.exists() || info.size() < 1024 * 1024)
        return;

    const QString oldPath = m_filePath + QStringLiteral(".old");
    QFile::remove(oldPath);
    QFile::rename(m_filePath, oldPath);
}

void LogService::write(const QString& category, const QString& message)
{
    QMutexLocker locker(&m_mutex);
    if (!m_enabled)
        return;

    if (category == QStringLiteral("DECODE") && !m_logDecode) return;
    if (category == QStringLiteral("STREAM") && !m_logStream) return;
    if (category == QStringLiteral("STATS") && !m_logStats) return;
    if (category == QStringLiteral("DISCOVERY") && !m_logDiscovery) return;

    rotateIfNeeded();

    QFile file(m_filePath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Append | QIODevice::Text))
        return;

    const QString line = QStringLiteral("%1 [%2] %3\n")
                             .arg(QDateTime::currentDateTime().toString(Qt::ISODate),
                                  category, message);
    file.write(line.toUtf8());
}

void LogService::clearLog()
{
    QMutexLocker locker(&m_mutex);
    QFile::remove(m_filePath);
    QFile::remove(m_filePath + QStringLiteral(".old"));
}

void LogService::openLogFile()
{
    QDesktopServices::openUrl(QUrl::fromLocalFile(m_filePath));
}

QString LogService::logSize() const
{
    QMutexLocker locker(&m_mutex);
    const qint64 bytes = QFileInfo(m_filePath).size();
    if (bytes < 1024)
        return QStringLiteral("%1 B").arg(bytes);
    if (bytes < 1024 * 1024)
        return QStringLiteral("%1 KB").arg(double(bytes) / 1024.0, 0, 'f', 1);
    return QStringLiteral("%1 MB").arg(double(bytes) / (1024.0 * 1024.0), 0, 'f', 1);
}

void LogService::refreshLogSize()
{
    emit logSizeChanged();
}
