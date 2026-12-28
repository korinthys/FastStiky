#include "GlobalHotkey.h"

#include <QCursor>
#include <QElapsedTimer>
#include <QGuiApplication>

#ifdef Q_OS_WIN
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>

static const UINT kHotkeyId = 1;
static const UINT kModNoRepeat = 0x4000;
#endif

GlobalHotkey::GlobalHotkey(QObject *parent)
    : QObject(parent)
{
#ifdef Q_OS_WIN
    if (QGuiApplication::instance()) {
        QGuiApplication::instance()->installNativeEventFilter(this);
    }
    // Ctrl+Space，MOD_NOREPEAT 避免长按连续弹窗
    m_registered = RegisterHotKey(nullptr, kHotkeyId, MOD_CONTROL | kModNoRepeat, VK_SPACE) != 0;
    if (!m_registered) {
        qWarning("FastStiky: RegisterHotKey(Ctrl+Space) failed, error=%lu",
                 static_cast<unsigned long>(GetLastError()));
    }
#endif
}

GlobalHotkey::~GlobalHotkey()
{
#ifdef Q_OS_WIN
    if (m_registered) {
        UnregisterHotKey(nullptr, kHotkeyId);
    }
    if (QGuiApplication::instance()) {
        QGuiApplication::instance()->removeNativeEventFilter(this);
    }
#endif
}

QPoint GlobalHotkey::cursorPos() const
{
    return QCursor::pos();
}

bool GlobalHotkey::nativeEventFilter(const QByteArray &eventType, void *message, qintptr *result)
{
    Q_UNUSED(result);
#ifdef Q_OS_WIN
    if (eventType != "windows_generic_MSG" && eventType != "windows_dispatcher_MSG") {
        return false;
    }
    const MSG *msg = static_cast<const MSG *>(message);
    if (msg && msg->message == WM_HOTKEY && msg->wParam == kHotkeyId) {
        // Windows 可能把同一条 WM_HOTKEY 分别以 generic / dispatcher 投递两次，去重避免一次按键建两条便签
        static QElapsedTimer timer;
        static qint64 lastMs = -1000;
        if (!timer.isValid()) {
            timer.start();
        }
        const qint64 now = timer.elapsed();
        if (now - lastMs >= 120) {
            lastMs = now;
            emit triggered();
        }
        return true;
    }
#else
    Q_UNUSED(eventType);
    Q_UNUSED(message);
#endif
    return false;
}
