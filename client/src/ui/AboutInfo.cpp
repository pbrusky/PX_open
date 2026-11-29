#include "AboutInfo.h"

#include <QQuickWindow>
#include <QSGRendererInterface>
#include <QProcess>
#include <QSysInfo>
#include <QtConcurrent>
#include <QMetaObject>
#include <QFile>
#include <QTextStream>
#include <QPointer>
#include <QSettings>

extern "C" {
#include <libavutil/avutil.h>
}

#ifdef Q_OS_WIN
#  include <windows.h>
#else
#  include <unistd.h>
#endif

AboutInfo::AboutInfo(QObject* parent)
    : QObject(parent)
{
    detectGpus();
    detectCpu();
    detectMemory();
}

void AboutInfo::detectGpus()
{
    m_gpusLoading = true;
    emit gpusLoadingChanged();

    QPointer<AboutInfo> self = this;
    (void) QtConcurrent::run([self]() {
        QStringList lines;

#ifdef Q_OS_WIN
        DISPLAY_DEVICEW dd;
        dd.cb = sizeof(dd);
        DWORD deviceIndex = 0;
        while (EnumDisplayDevicesW(NULL, deviceIndex, &dd, 0)) {
            if (dd.StateFlags & DISPLAY_DEVICE_ACTIVE || dd.StateFlags & DISPLAY_DEVICE_ATTACHED_TO_DESKTOP) {
                QString gpuName = QString::fromWCharArray(dd.DeviceString).trimmed();
                if (!gpuName.isEmpty() && !lines.contains(gpuName)) {
                    lines.append(gpuName);
                }
            }
            deviceIndex++;
        }
        if (lines.isEmpty()) {
            lines.append(QStringLiteral("Unknown GPU"));
        }
#else
        QProcess p;
        p.start(QStringLiteral("lspci"), QStringList());
        if (!p.waitForFinished(3000)) {
            p.kill();
            p.waitForFinished(500);
            lines.append(QStringLiteral("lspci timed out or failed"));
        } else {
            const QString output = QString::fromLocal8Bit(p.readAllStandardOutput());
            const QStringList all = output.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            for (const QString& line : all) {
                const QString lower = line.toLower();
                if (lower.contains(QStringLiteral("vga")) ||
                    lower.contains(QStringLiteral("3d")) ||
                    lower.contains(QStringLiteral("display"))) {
                    const int colon = line.indexOf(QLatin1Char(':'));
                    QString name = (colon >= 0) ? line.mid(colon + 1).trimmed() : line.trimmed();
                    if (!name.isEmpty())
                        lines.append(name);
                }
            }
        }
        if (lines.isEmpty())
            lines.append(QStringLiteral("Unknown"));
#endif

        if (!self) return;
        QMetaObject::invokeMethod(self, [self, lines]() {
            if (!self) return;
            self->m_gpuList = lines;
            self->m_gpusLoading = false;
            emit self->gpuListChanged();
            emit self->gpusLoadingChanged();
        }, Qt::QueuedConnection);
    });
}

void AboutInfo::detectCpu()
{
    m_cpuLoading = true;
    emit cpuLoadingChanged();

    QPointer<AboutInfo> self = this;
    (void) QtConcurrent::run([self]() {
        QString name = QStringLiteral("Unknown");

#ifdef Q_OS_WIN
        QSettings reg(QStringLiteral("HKEY_LOCAL_MACHINE\\HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0"), QSettings::NativeFormat);
        name = reg.value(QStringLiteral("ProcessorNameString")).toString().trimmed();
        if (name.isEmpty())
            name = QStringLiteral("Unknown CPU");
#else
        auto readCpuFromProc = []() -> QString {
            QFile f(QStringLiteral("/proc/cpuinfo"));
            if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
                return {};
            const QString all = QString::fromUtf8(f.readAll());
            QString fallback;
            for (const QString& raw : all.split(QLatin1Char('\n'))) {
                const QString line = raw.trimmed();
                if (line.startsWith(QStringLiteral("model name"))) {
                    const int c = line.indexOf(QLatin1Char(':'));
                    if (c >= 0) {
                        const QString v = line.mid(c + 1).trimmed();
                        if (!v.isEmpty())
                            return v;
                    }
                }
                if (line.startsWith(QStringLiteral("Hardware")) ||
                    line.startsWith(QStringLiteral("Processor"))) {
                    const int c = line.indexOf(QLatin1Char(':'));
                    if (c >= 0) {
                        const QString v = line.mid(c + 1).trimmed();
                        if (!v.isEmpty())
                            fallback = v;
                    }
                }
            }
            return fallback;
        };

        name = readCpuFromProc();
        if (name.isEmpty()) {
            QProcess p;
            p.start(QStringLiteral("lscpu"), QStringList());
            if (!p.waitForFinished(3000)) {
                p.kill();
                p.waitForFinished(500);
            } else {
                const QString out = QString::fromUtf8(p.readAllStandardOutput());
                for (const QString& raw : out.split(QLatin1Char('\n'))) {
                    if (raw.startsWith(QStringLiteral("Model name:"))) {
                        name = raw.mid(QStringLiteral("Model name:").size()).trimmed();
                        break;
                    }
                }
            }
        }
        if (name.isEmpty())
            name = QStringLiteral("Unknown");
#endif

        if (!self) return;
        QMetaObject::invokeMethod(self, [self, name]() {
            if (!self) return;
            self->m_cpuName = name;
            self->m_cpuLoading = false;
            emit self->cpuNameChanged();
            emit self->cpuLoadingChanged();
        }, Qt::QueuedConnection);
    });
}

void AboutInfo::detectMemory()
{
    m_memoryLoading = true;
    emit memoryLoadingChanged();

    QPointer<AboutInfo> self = this;
    (void) QtConcurrent::run([self]() {
        QString info = QStringLiteral("Unknown");

#ifdef Q_OS_WIN
        MEMORYSTATUSEX st;
        st.dwLength = sizeof(st);
        if (GlobalMemoryStatusEx(&st)) {
            const double totalGb = double(st.ullTotalPhys) / (1024.0 * 1024.0 * 1024.0);
            const double availGb = double(st.ullAvailPhys) / (1024.0 * 1024.0 * 1024.0);
            const double usedGb  = totalGb - availGb;
            info = QStringLiteral("%1 GB total  ·  %2 GB used  ·  %3 GB free")
                       .arg(totalGb, 0, 'f', 1)
                       .arg(usedGb, 0, 'f', 1)
                       .arg(availGb, 0, 'f', 1);
        }
#else
        qint64 totalBytes = 0;
        qint64 availBytes = 0;

        QFile f(QStringLiteral("/proc/meminfo"));
        if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            qint64 totalKb = 0;
            qint64 availKb = 0;
            const QString all = QString::fromUtf8(f.readAll());
            for (const QString& raw : all.split(QLatin1Char('\n'))) {
                if (raw.startsWith(QStringLiteral("MemTotal:"))) {
                    const QStringList parts = raw.split(QLatin1Char(' '), Qt::SkipEmptyParts);
                    if (parts.size() >= 2)
                        totalKb = parts[1].toLongLong();
                } else if (raw.startsWith(QStringLiteral("MemAvailable:"))) {
                    const QStringList parts = raw.split(QLatin1Char(' '), Qt::SkipEmptyParts);
                    if (parts.size() >= 2)
                        availKb = parts[1].toLongLong();
                }
            }
            totalBytes = totalKb * 1024;
            availBytes = availKb * 1024;
        }

        if (totalBytes <= 0) {
#if defined(_SC_PHYS_PAGES) && defined(_SC_PAGESIZE)
            const long physPages = sysconf(_SC_PHYS_PAGES);
            const long physPageSize = sysconf(_SC_PAGESIZE);
            if (physPages > 0 && physPageSize > 0)
                totalBytes = qint64(physPages) * qint64(physPageSize);
#endif
#if defined(_SC_AVPHYS_PAGES) && defined(_SC_PAGESIZE)
            const long availPages = sysconf(_SC_AVPHYS_PAGES);
            const long availPageSize = sysconf(_SC_PAGESIZE);
            if (availPages > 0 && availPageSize > 0)
                availBytes = qint64(availPages) * qint64(availPageSize);
#endif
        }

        if (totalBytes > 0) {
            const double totalGb = double(totalBytes) / (1024.0 * 1024.0 * 1024.0);
            const double availGb = double(availBytes) / (1024.0 * 1024.0 * 1024.0);
            const double usedGb  = qMax(0.0, totalGb - availGb);
            info = QStringLiteral("%1 GB total  ·  %2 GB used  ·  %3 GB free")
                       .arg(totalGb, 0, 'f', 1)
                       .arg(usedGb, 0, 'f', 1)
                       .arg(availGb, 0, 'f', 1);
        }
#endif

        if (!self) return;
        QMetaObject::invokeMethod(self, [self, info]() {
            if (!self) return;
            self->m_memoryInfo = info;
            self->m_memoryLoading = false;
            emit self->memoryInfoChanged();
            emit self->memoryLoadingChanged();
        }, Qt::QueuedConnection);
    });
}

QStringList AboutInfo::gpuList() const
{
    return m_gpuList;
}

QString AboutInfo::graphicsApi() const
{
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    switch (QQuickWindow::graphicsApi()) {
    case QSGRendererInterface::Direct3D11: return QStringLiteral("Direct3D 11");
    case QSGRendererInterface::OpenGL:     return QStringLiteral("OpenGL");
    case QSGRendererInterface::Software:   return QStringLiteral("Software Renderer");
    default:                               return QStringLiteral("Unknown");
    }
#else
    return QStringLiteral("Qt 5 SceneGraph (OpenGL)");
#endif
}

QString AboutInfo::qtVersion() const
{
    return QString::fromLatin1(qVersion());
}

QString AboutInfo::ffmpegVersion() const
{
    const char* version = av_version_info();
    return version ? QString::fromUtf8(version) : QStringLiteral("unknown");
}

QString AboutInfo::osName() const
{
    const QString pretty = QSysInfo::prettyProductName();
    if (!pretty.isEmpty())
        return pretty;
    return QSysInfo::productType() + QLatin1Char(' ') + QSysInfo::productVersion();
}   