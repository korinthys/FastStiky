#pragma once

#include <QObject>
#include <QString>

// 绿色便携版路径与开机启动管理：
// 所有数据（数据库、图片、设置、日志）均放在 exe 同级 Data 目录，不写 AppData 与注册表。
class PortablePaths : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool autoStart READ autoStart WRITE setAutoStart NOTIFY autoStartChanged)
public:
    explicit PortablePaths(QObject *parent = nullptr);

    static QString DataDir();
    static QString ExeDir();
    static QString ExePath();

    // 首次便携启动时把旧 AppData 中的便签/图片/排序偏好迁移到 Data 目录
    static void EnsureLayout();

    static bool IsAutoStartEnabled();
    static bool SetAutoStartEnabled(bool enabled);

    bool autoStart() const { return IsAutoStartEnabled(); }
    void setAutoStart(bool enabled);

    Q_INVOKABLE QString dataDir() const { return DataDir(); }
    Q_INVOKABLE bool openDataFolder() const;
    Q_INVOKABLE void refreshAutoStart() { emit autoStartChanged(); }

Q_SIGNALS:
    void autoStartChanged();
};
