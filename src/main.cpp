#include "AppFonts.h"
#include "AppTray.h"
#include "GlobalHotkey.h"
#include "NoteListModel.h"
#include "NoteSession.h"
#include "NoteLineHighlighter.h"
#include "NoteImageHelper.h"
#include "PortablePaths.h"

#include <QApplication>
#include <QCoreApplication>
#include <QCursor>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQuickWindow>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickStyle>
#include <QTextStream>
#include <QWindow>

static void LogToFile(QtMsgType type, const QMessageLogContext &, const QString &msg)
{
    if (type == QtDebugMsg || type == QtInfoMsg) {
        return;
    }
    const QString dir = PortablePaths::DataDir();
    QDir().mkpath(dir);
    QFile file(dir + QStringLiteral("/faststiky.log"));
    if (file.open(QIODevice::Append | QIODevice::Text)) {
        QTextStream out(&file);
        out << QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"))
            << (type == QtWarningMsg ? QStringLiteral(" WARN ")
                : type == QtCriticalMsg ? QStringLiteral(" CRIT ")
                                        : QStringLiteral(" FATAL "))
            << msg << Qt::endl;
    }
}

int main(int argc, char *argv[])
{
    QCoreApplication::setOrganizationName(QStringLiteral("FastStiky"));
    QCoreApplication::setApplicationName(QStringLiteral("FastStiky"));

#ifdef Q_OS_WIN
    // 深色界面下 DirectWrite + ClearType 子像素抗锯齿会产生红蓝彩边，看起来像文字发虚。
    // 切到 Windows GDI 字体引擎并禁用子像素抗锯齿，走纯灰度平滑，
    // 仅影响本进程，不改动用户的系统 ClearType 设置。
    if (qEnvironmentVariableIsEmpty("QT_QPA_PLATFORM")) {
        qputenv("QT_QPA_PLATFORM", "windows:nodirectwrite");
    }
#endif
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(
        Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);
    QApplication app(argc, argv);
    // 关闭主窗口只是隐藏到托盘，进程常驻（与钉钉便签一致）；仅托盘菜单「退出」结束进程
    QGuiApplication::setQuitOnLastWindowClosed(false);
    qInstallMessageHandler(LogToFile);
    PortablePaths::EnsureLayout();
    PortablePaths appPaths;
    // exe 图标来自 Win32 资源，窗口/托盘使用同一套应用图标
    const QIcon appIcon(QStringLiteral(":/app.svg"));
    app.setWindowIcon(appIcon);
    // 界面字体由用户在系统中安装、软件内选择；未设置或字体缺失时回退到内置优先链
    AppFonts fonts;
    fonts.applyStartupFont();

    QQuickStyle::setStyle(QStringLiteral("Basic"));
    // 原生文本渲染 + 全提示，配合 GDI 灰度平滑得到最锐利的笔画边缘
    QQuickWindow::setTextRenderType(QQuickWindow::NativeTextRendering);
    qmlRegisterType<NoteLineHighlighter>("FastStiky", 1, 0, "NoteLineHighlighter");
    qmlRegisterType<NoteImageHelper>("FastStiky", 1, 0, "NoteImageHelper");

    NoteListModel model;
    NoteSession session(&model);
    GlobalHotkey hotkey;
    AppTray tray(appIcon, &app);

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("appFonts"), &fonts);
    engine.rootContext()->setContextProperty(QStringLiteral("noteModel"), &model);
    engine.rootContext()->setContextProperty(QStringLiteral("noteSession"), &session);
    engine.rootContext()->setContextProperty(QStringLiteral("globalHotkey"), &hotkey);
    engine.rootContext()->setContextProperty(QStringLiteral("appPaths"), &appPaths);
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));

    if (engine.rootObjects().isEmpty()) {
        qCritical("FastStiky: failed to load qrc:/Main.qml");
        return -1;
    }

    QObject::connect(&tray, &AppTray::showMainWindowRequested, &app, [&engine]() {
        if (auto *win = qobject_cast<QWindow *>(engine.rootObjects().value(0))) {
            win->show();
            win->raise();
            win->requestActivate();
        }
    });
    QObject::connect(&tray, &AppTray::newStickyRequested, &app, [&engine]() {
        QObject *root = engine.rootObjects().value(0);
        if (!root) {
            return;
        }
        int id = 0;
        if (QMetaObject::invokeMethod(root, "createNote", Q_RETURN_ARG(int, id)) && id > 0) {
            QMetaObject::invokeMethod(root, "stickNote",
                                      Q_ARG(int, id), Q_ARG(QPoint, QCursor::pos()));
        }
    });
    QObject::connect(&tray, &AppTray::quitRequested, &app, [&engine, &app, &session]() {
        QObject *root = engine.rootObjects().value(0);
        if (root) {
            QMetaObject::invokeMethod(root, "quitApp");
        }
        session.flushAll();
        app.quit();
    });

    return app.exec();
}
