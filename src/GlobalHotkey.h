#pragma once

#include <QAbstractNativeEventFilter>
#include <QObject>
#include <QPoint>

// Windows 系统级热键：Ctrl+Space 在任意窗口下新建贴片
class GlobalHotkey : public QObject, public QAbstractNativeEventFilter
{
    Q_OBJECT
public:
    explicit GlobalHotkey(QObject *parent = nullptr);
    ~GlobalHotkey() override;

    Q_INVOKABLE QPoint cursorPos() const;

signals:
    void triggered();

protected:
    bool nativeEventFilter(const QByteArray &eventType, void *message, qintptr *result) override;

private:
    bool m_registered = false;
};
