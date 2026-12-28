#pragma once

#include <QFont>
#include <QObject>
#include <QString>
#include <QStringList>

// 绿色便携版界面字体偏好：
// 字体由用户在操作系统中预先安装，本软件只负责选择并持久化，不打包字体文件。
class AppFonts : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString fontFamily READ fontFamily WRITE setFontFamily NOTIFY fontFamilyChanged)
    Q_PROPERTY(QString effectiveFamily READ effectiveFamily NOTIFY fontFamilyChanged)
    Q_PROPERTY(bool installed READ installed NOTIFY fontFamilyChanged)
    Q_PROPERTY(int bodyWeight READ bodyWeight NOTIFY fontFamilyChanged)
    Q_PROPERTY(int hintingPreference READ hintingPreference NOTIFY fontFamilyChanged)
    Q_PROPERTY(int fontSizeDelta READ fontSizeDelta NOTIFY fontFamilyChanged)
public:
    explicit AppFonts(QObject *parent = nullptr);

    // 在 QApplication 构造完成后调用：读取 settings.ini 并应用到应用默认字体
    void applyStartupFont();

    QString fontFamily() const { return m_preferred; }
    QString effectiveFamily() const { return m_effective; }
    bool installed() const { return m_installed; }
    int bodyWeight() const { return m_bodyWeight; }
    int hintingPreference() const { return m_hintingPreference; }
    int fontSizeDelta() const { return m_fontSizeDelta; }

    Q_INVOKABLE QStringList chineseFamilies() const;
    Q_INVOKABLE bool isInstalled(const QString &family) const;
    Q_INVOKABLE void resetFont() { setFontFamily(QString()); }

public Q_SLOTS:
    void setFontFamily(const QString &family);

Q_SIGNALS:
    void fontFamilyChanged();

private:
    void apply(const QString &preferred);
    QString m_preferred;
    QString m_effective;
    bool m_installed = true;
    int m_bodyWeight = QFont::Medium;
    int m_hintingPreference = QFont::PreferFullHinting;
    int m_fontSizeDelta = 0;
};
