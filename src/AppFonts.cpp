#include "AppFonts.h"
#include "PortablePaths.h"

#include <QDir>
#include <QFont>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QSettings>

namespace {
constexpr char kFontKey[] = "appearance/fontFamily";

QString SettingsPath()
{
    return QDir(PortablePaths::DataDir()).filePath(QStringLiteral("settings.ini"));
}

QString DefaultFamily()
{
    const QStringList preferred = {
        QStringLiteral("Noto Sans SC"),
        QStringLiteral("Microsoft YaHei UI"),
        QStringLiteral("Segoe UI")
    };
    const QStringList installed = QFontDatabase::families();
    for (const QString &family : preferred) {
        if (installed.contains(family, Qt::CaseInsensitive)) {
            return family;
        }
    }
    return QString();
}

void ApplyAppFont(const QString &family)
{
    QFont font = QGuiApplication::font();
    if (!family.isEmpty()) {
        font.setFamily(family);
    }
    font.setWeight(QFont::Medium);
#ifdef Q_OS_WIN
    // 与 nodirectwrite + NativeTextRendering 配合，避免深色背景子像素彩边
    font.setStyleStrategy(
        static_cast<QFont::StyleStrategy>(font.styleStrategy() | QFont::NoSubpixelAntialias));
#endif
    QGuiApplication::setFont(font);
}
}

AppFonts::AppFonts(QObject *parent)
    : QObject(parent)
{}

void AppFonts::applyStartupFont()
{
    const QSettings settings(SettingsPath(), QSettings::IniFormat);
    m_preferred = settings.value(QLatin1String(kFontKey)).toString().trimmed();
    apply(m_preferred);
}

QStringList AppFonts::chineseFamilies() const
{
    QStringList families = QFontDatabase::families(QFontDatabase::SimplifiedChinese);
    families.removeAll(QString());
    families.sort();
    families.removeDuplicates();
    return families;
}

bool AppFonts::isInstalled(const QString &family) const
{
    return !family.trimmed().isEmpty()
           && QFontDatabase::families().contains(family.trimmed(), Qt::CaseInsensitive);
}

void AppFonts::setFontFamily(const QString &family)
{
    const QString trimmed = family.trimmed();
    if (trimmed == m_preferred) {
        return;
    }
    m_preferred = trimmed;
    QSettings settings(SettingsPath(), QSettings::IniFormat);
    if (trimmed.isEmpty()) {
        settings.remove(QLatin1String(kFontKey));
    } else {
        settings.setValue(QLatin1String(kFontKey), trimmed);
    }
    settings.sync();
    apply(trimmed);
    emit fontFamilyChanged();
}

void AppFonts::apply(const QString &preferred)
{
    const bool hasPreferred = isInstalled(preferred);
    m_installed = preferred.isEmpty() || hasPreferred;
    m_effective = hasPreferred ? preferred : DefaultFamily();
    ApplyAppFont(m_effective);
}
