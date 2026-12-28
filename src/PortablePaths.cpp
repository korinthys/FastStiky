#include "PortablePaths.h"

#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSettings>
#include <QStandardPaths>
#include <QUrl>

#ifdef Q_OS_WIN
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shlobj.h>
#endif

namespace {
constexpr char kAutoStartLinkName[] = "FastStiky.url";

void CopyDirRecursive(const QString &from, const QString &to)
{
    QDir src(from);
    if (!src.exists()) {
        return;
    }
    QDir().mkpath(to);
    const auto entries = src.entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QFileInfo &entry : entries) {
        const QString dst = QDir(to).filePath(entry.fileName());
        if (entry.isDir()) {
            CopyDirRecursive(entry.absoluteFilePath(), dst);
        } else if (!QFileInfo::exists(dst)) {
            QFile::copy(entry.absoluteFilePath(), dst);
        }
    }
}

#ifdef Q_OS_WIN
QString StartupFolder()
{
    wchar_t path[MAX_PATH] = {};
    if (SHGetFolderPathW(nullptr, CSIDL_STARTUP, nullptr, SHGFP_TYPE_CURRENT, path) == S_OK) {
        return QString::fromWCharArray(path);
    }
    return QStandardPaths::writableLocation(QStandardPaths::ApplicationsLocation)
           + QStringLiteral("/Startup");
}

QString AutoStartLinkPath()
{
    return QDir(StartupFolder()).filePath(QString::fromLatin1(kAutoStartLinkName));
}

QString ReadStartupTarget(const QString &urlPath)
{
    QFile file(urlPath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    const QString text = QString::fromUtf8(file.readAll());
    const auto lines = text.split(QLatin1Char('\n'));
    for (const QString &line : lines) {
        const QString trimmed = line.trimmed();
        if (trimmed.startsWith(QStringLiteral("URL="), Qt::CaseInsensitive)) {
            const QString url = trimmed.mid(4).trimmed();
            if (url.isEmpty()) {
                return {};
            }
            return QUrl::fromEncoded(url.toUtf8()).toLocalFile();
        }
    }
    return {};
}

bool WriteStartupShortcut()
{
    const QString link = AutoStartLinkPath();
    const QString exe = PortablePaths::ExePath();
    const QString dir = PortablePaths::ExeDir();
    if (link.isEmpty() || exe.isEmpty()) {
        return false;
    }
    QDir().mkpath(QFileInfo(link).absolutePath());

    // 纯文本 .url 启动快捷方式：Windows 登录时由资源管理器直接执行，
    // 不依赖 COM 创建 .lnk，也不写注册表，适合绿色便携版整包移动。
    QFile file(link);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        qWarning("FastStiky: cannot write startup shortcut: %s", qPrintable(file.errorString()));
        return false;
    }
    const QString content =
        QStringLiteral("[InternetShortcut]\r\n"
                       "URL=%1\r\n"
                       "WorkingDirectory=%2\r\n"
                       "IconFile=%3\r\n"
                       "IconIndex=0\r\n")
            .arg(QUrl::fromLocalFile(exe).toString(QUrl::FullyEncoded),
                 QDir::toNativeSeparators(dir), QDir::toNativeSeparators(exe));
    const QByteArray bytes = content.toUtf8();
    return file.write(bytes) == bytes.size();
}
#endif
}

PortablePaths::PortablePaths(QObject *parent)
    : QObject(parent)
{}

QString PortablePaths::ExePath()
{
    return QCoreApplication::applicationFilePath();
}

QString PortablePaths::ExeDir()
{
    return QCoreApplication::applicationDirPath();
}

QString PortablePaths::DataDir()
{
    const QString override = qEnvironmentVariable("FASTSTIKY_DATA_DIR").trimmed();
    if (!override.isEmpty()) {
        return QDir(override).absolutePath();
    }
    return QDir(ExeDir()).filePath(QStringLiteral("Data"));
}

void PortablePaths::EnsureLayout()
{
    const QString data = DataDir();
    QDir().mkpath(data);

    const QString db = QDir(data).filePath(QStringLiteral("faststiky.sqlite"));
    if (!QFileInfo::exists(db)) {
        // 从旧的 AppData 位置迁移现有便签与图片，保证切换到绿色版后数据不丢
        const QString legacy = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
        const QString oldDb = QDir(legacy).filePath(QStringLiteral("faststiky.sqlite"));
        if (QFileInfo::exists(oldDb)) {
            QFile::copy(oldDb, db);
            CopyDirRecursive(QDir(legacy).filePath(QStringLiteral("images")),
                             QDir(data).filePath(QStringLiteral("images")));
        }
    }

    const QString ini = QDir(data).filePath(QStringLiteral("settings.ini"));
    if (!QFileInfo::exists(ini)) {
        QSettings legacy(QSettings::NativeFormat, QSettings::UserScope,
                         QStringLiteral("FastStiky"), QStringLiteral("FastStiky"));
        const QVariant sortMode = legacy.value(QStringLiteral("list/sortMode"));
        if (sortMode.isValid()) {
            QSettings portable(ini, QSettings::IniFormat);
            portable.setValue(QStringLiteral("list/sortMode"), sortMode);
            portable.sync();
        }
    }

#ifdef Q_OS_WIN
    // 绿色版整包移动目录后，自动把启动快捷方式指向当前 exe
    const QString link = AutoStartLinkPath();
    if (QFileInfo::exists(link)) {
        const QString target = ReadStartupTarget(link);
        if (!target.isEmpty()
            && QFileInfo(target).canonicalFilePath().compare(
                   QFileInfo(ExePath()).canonicalFilePath(), Qt::CaseInsensitive) != 0) {
            WriteStartupShortcut();
        }
    }
#endif
}

bool PortablePaths::IsAutoStartEnabled()
{
#ifdef Q_OS_WIN
    const QString link = AutoStartLinkPath();
    const QString target = ReadStartupTarget(link);
    if (target.isEmpty()) {
        return false;
    }
    return QFileInfo(target).canonicalFilePath().compare(
               QFileInfo(ExePath()).canonicalFilePath(), Qt::CaseInsensitive) == 0;
#else
    return false;
#endif
}

bool PortablePaths::SetAutoStartEnabled(bool enabled)
{
#ifdef Q_OS_WIN
    const QString link = AutoStartLinkPath();
    if (!enabled) {
        if (!QFileInfo::exists(link)) {
            return true;
        }
        QFile file(QDir::toNativeSeparators(link));
        if (file.remove()) {
            return true;
        }
        // 某些受保护环境下不允许删除启动目录文件，改为写入空 URL 禁用该启动项
        const QByteArray disabled = "[InternetShortcut]\r\nURL=\r\n";
        if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            qWarning("FastStiky: cannot disable startup shortcut %s: %s",
                     qPrintable(link), qPrintable(file.errorString()));
            return false;
        }
        return file.write(disabled) == disabled.size();
    }
    return WriteStartupShortcut();
#else
    Q_UNUSED(enabled);
    return false;
#endif
}

void PortablePaths::setAutoStart(bool enabled)
{
    if (SetAutoStartEnabled(enabled)) {
        emit autoStartChanged();
    } else {
        qWarning("FastStiky: setAutoStart(%d) failed", enabled ? 1 : 0);
    }
}

bool PortablePaths::openDataFolder() const
{
    return QDesktopServices::openUrl(QUrl::fromLocalFile(DataDir()));
}
