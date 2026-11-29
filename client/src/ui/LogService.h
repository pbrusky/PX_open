#pragma once

#include <QObject>
#include <QMutex>
#include <QString>

class LogService : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(bool logDecode READ logDecode WRITE setLogDecode NOTIFY optionsChanged)
    Q_PROPERTY(bool logStream READ logStream WRITE setLogStream NOTIFY optionsChanged)
    Q_PROPERTY(bool logStats READ logStats WRITE setLogStats NOTIFY optionsChanged)
    Q_PROPERTY(bool logDiscovery READ logDiscovery WRITE setLogDiscovery NOTIFY optionsChanged)
    Q_PROPERTY(QString filePath READ filePath CONSTANT)
    Q_PROPERTY(QString logSize READ logSize NOTIFY logSizeChanged)

public:
    static LogService* instance();

    explicit LogService(QObject* parent = nullptr);

    bool enabled() const { return m_enabled; }
    bool logDecode() const { return m_logDecode; }
    bool logStream() const { return m_logStream; }
    bool logStats() const { return m_logStats; }
    bool logDiscovery() const { return m_logDiscovery; }
    QString filePath() const { return m_filePath; }
    QString logSize() const;

    // Safe to call from worker threads. Writes only when the master switch and
    // the matching category are enabled.
    void write(const QString& category, const QString& message);

public slots:
    void setEnabled(bool enabled);
    void setLogDecode(bool value) { setOption(QStringLiteral("logDecode"), value); }
    void setLogStream(bool value) { setOption(QStringLiteral("logStream"), value); }
    void setLogStats(bool value) { setOption(QStringLiteral("logStats"), value); }
    void setLogDiscovery(bool value) { setOption(QStringLiteral("logDiscovery"), value); }

    Q_INVOKABLE void clearLog();
    Q_INVOKABLE void openLogFile();
    Q_INVOKABLE void refreshLogSize();

signals:
    void enabledChanged();
    void optionsChanged();
    void logSizeChanged();

private:
    void setOption(const QString& key, bool value);
    void rotateIfNeeded();

    mutable QMutex m_mutex;
    bool m_enabled = false;
    bool m_logDecode = true;
    bool m_logStream = true;
    bool m_logStats = false;
    bool m_logDiscovery = true;
    QString m_filePath;
};
