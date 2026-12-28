#pragma once

#include <QObject>
#include <QSystemTrayIcon>

class QAction;
class QMenu;

// Windows 通知区域（托盘）图标与右键菜单
class AppTray : public QObject
{
    Q_OBJECT
public:
    explicit AppTray(const QIcon &icon, QObject *parent = nullptr);

signals:
    void showMainWindowRequested();
    void newStickyRequested();
    void quitRequested();

private:
    QSystemTrayIcon m_tray;
    QMenu *m_menu = nullptr;
};
