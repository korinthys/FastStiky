#include "AppTray.h"

#include <QAction>
#include <QMenu>

AppTray::AppTray(const QIcon &icon, QObject *parent)
    : QObject(parent), m_tray(icon, this)
{
    m_menu = new QMenu(QStringLiteral("FastStiky"));
    QAction *showMain = m_menu->addAction(QStringLiteral("显示主界面"));
    QAction *newSticky = m_menu->addAction(QStringLiteral("新建贴片 (Ctrl+Space)"));
    m_menu->addSeparator();
    QAction *quit = m_menu->addAction(QStringLiteral("退出 FastStiky"));

    m_tray.setContextMenu(m_menu);
    m_tray.setToolTip(QStringLiteral("FastStiky"));
    m_tray.show();

    connect(showMain, &QAction::triggered, this, &AppTray::showMainWindowRequested);
    connect(newSticky, &QAction::triggered, this, &AppTray::newStickyRequested);
    connect(quit, &QAction::triggered, this, &AppTray::quitRequested);
    connect(&m_tray, &QSystemTrayIcon::activated, this, [this](QSystemTrayIcon::ActivationReason reason) {
        if (reason == QSystemTrayIcon::Trigger || reason == QSystemTrayIcon::DoubleClick) {
            emit showMainWindowRequested();
        }
    });
}
