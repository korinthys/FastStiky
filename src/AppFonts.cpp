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

// 是否仅有 Regular 一个字重（例如只安装了 LXGWWenKai-Regular 的霞鹜文楷）
bool HasMediumOrBoldFace(const QString &family)
{
    const QStringList styles = QFontDatabase::styles(family);
    for (const QString &st : styles) {
        const QString lower = st.toLower();
        if (lower.contains(QStringLiteral("medium")) || lower.contains(QStringLiteral("bold"))
            || lower.contains(QStringLiteral("semibold")) || lower.contains(QStringLiteral("demibold"))
            || lower.contains(QStringLiteral("heavy")) || lower.contains(QStringLiteral("black"))) {
            return true;
        }
    }
    return false;
}

void ApplyAppFont(const QString &family, int weight, int hinting)
{
    QFont font = QGuiApplication::font();
    if (!family.isEmpty()) {
        font.setFamily(family);
    }
    font.setWeight(static_cast<QFont::Weight>(weight));
    font.setHintingPreference(static_cast<QFont::HintingPreference>(hinting));
#ifdef Q_OS_WIN
    // DirectWrite + 禁用子像素抗锯齿：深色背景无红蓝彩边，且比 GDI 灰度渲染更锐利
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
    // 只有一个 Regular 字重的楷体/细体：笔画细、小字号下发虚，
    // 用合成粗体 + 关闭全提示 + 字号 +1 补足笔画分量与清晰度；
    // 有真实 Medium/Bold 字重的黑体保持原有锐利调校。
    const bool singleWeight = !m_effective.isEmpty() && !HasMediumOrBoldFace(m_effective);
    m_bodyWeight = singleWeight ? QFont::Bold : QFont::Medium;
    m_hintingPreference = singleWeight ? QFont::PreferNoHinting : QFont::PreferFullHinting;
    m_fontSizeDelta = singleWeight ? 1 : 0;
    ApplyAppFont(m_effective, m_bodyWeight, m_hintingPreference);
}
