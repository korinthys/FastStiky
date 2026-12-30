#pragma once

#include <QHash>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QVector>

class NoteListModel;
class QTimer;

// 同一条便签在主界面与多个贴片中同时显示时的唯一权威数据源。
// 只有当前激活的视图可写，其余视图在本类发出 syncView 时同步只读投影；
// 落盘也只由本类统一负责（每份便签一个延迟保存计时器），彻底去掉多副本与互相覆盖。
class NoteSession : public QObject
{
    Q_OBJECT
public:
    explicit NoteSession(NoteListModel *model, QObject *parent = nullptr);

    Q_INVOKABLE int registerView(QObject *view, qint64 noteId);
    Q_INVOKABLE void unregisterView(int viewId);
    Q_INVOKABLE void attachView(int viewId, qint64 noteId);
    Q_INVOKABLE void activateView(int viewId);
    Q_INVOKABLE void publish(int viewId, const QString &content, const QString &styles);
    Q_INVOKABLE void flushNote(qint64 noteId);
    Q_INVOKABLE void flushAll();
    Q_INVOKABLE QVariantMap viewSnapshot(int viewId) const;

signals:
    // 通知某个视图更新激活状态或同步只读内容；source 视图不会被回灌
    void syncView(int viewId, const QString &content, const QString &styles,
                  bool active, bool applyContent);

private:
    struct State {
        explicit State(QObject *parent);
        QString content;
        QString styles;
        bool dirty = false;
        int activeViewId = -1;
        QVector<int> views;
        QTimer *timer = nullptr;
    };
    struct View {
        QPointer<QObject> object;
        qint64 noteId = -1;
    };

    State *ensureState(qint64 noteId);
    void saveState(qint64 noteId);
    void releaseStateIfIdle(qint64 noteId);

    NoteListModel *m_model = nullptr;
    QHash<qint64, State *> m_states;
    QHash<int, View> m_views;
    int m_nextViewId = 0;
};
