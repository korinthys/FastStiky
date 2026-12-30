#include "NoteSession.h"
#include "NoteListModel.h"

#include <QTimer>
#include <QVariantMap>

namespace {
constexpr int kSaveDelayMs = 450;
}

NoteSession::State::State(QObject *parent)
    : timer(new QTimer(parent))
{
    timer->setSingleShot(true);
    timer->setInterval(kSaveDelayMs);
}

NoteSession::NoteSession(NoteListModel *model, QObject *parent)
    : QObject(parent)
    , m_model(model)
{}

NoteSession::State *NoteSession::ensureState(qint64 noteId)
{
    if (State *st = m_states.value(noteId)) {
        return st;
    }
    State *st = new State(this);
    const QVariantMap rec = m_model->NoteById(noteId);
    st->content = rec.value(QStringLiteral("content")).toString();
    st->styles = rec.value(QStringLiteral("styles")).toString();
    connect(st->timer, &QTimer::timeout, this, [this, noteId]() {
        saveState(noteId);
    });
    m_states.insert(noteId, st);
    return st;
}

void NoteSession::saveState(qint64 noteId)
{
    State *st = m_states.value(noteId);
    if (!st || !st->dirty) {
        return;
    }
    st->timer->stop();
    st->dirty = false;
    // 唯一落盘入口；NoteListModel 会先更新缓存再发 noteUpdated，编辑器不回灌
    m_model->UpdateNote(noteId, QString(), st->content, st->styles);
}

void NoteSession::releaseStateIfIdle(qint64 noteId)
{
    State *st = m_states.value(noteId);
    if (!st || st->dirty || !st->views.isEmpty() || st->activeViewId >= 0) {
        return;
    }
    st->timer->stop();
    delete st->timer;
    m_states.remove(noteId);
    delete st;
}

int NoteSession::registerView(QObject *view, qint64 noteId)
{
    const int id = ++m_nextViewId;
    View v;
    v.object = view;
    v.noteId = noteId;
    m_views.insert(id, v);

    State *st = ensureState(noteId);
    st->views.append(id);
    if (st->activeViewId < 0) {
        activateView(id);
    }
    return id;
}

void NoteSession::unregisterView(int viewId)
{
    auto it = m_views.find(viewId);
    if (it == m_views.end()) {
        return;
    }
    const qint64 noteId = it->noteId;
    m_views.erase(it);
    if (State *st = m_states.value(noteId)) {
        st->views.removeAll(viewId);
        if (st->activeViewId == viewId) {
            st->activeViewId = st->views.isEmpty() ? -1 : st->views.last();
            if (st->activeViewId >= 0) {
                emit syncView(st->activeViewId, QString(), QString(), true, false);
            } else if (st->dirty) {
                saveState(noteId);
            }
        }
        releaseStateIfIdle(noteId);
    }
}

void NoteSession::attachView(int viewId, qint64 noteId)
{
    auto it = m_views.find(viewId);
    if (it == m_views.end() || it->noteId == noteId) {
        return;
    }
    const qint64 oldId = it->noteId;
    it->noteId = noteId;

    if (State *old = m_states.value(oldId)) {
        old->views.removeAll(viewId);
        if (old->activeViewId == viewId) {
            old->activeViewId = old->views.isEmpty() ? -1 : old->views.last();
            if (old->activeViewId >= 0) {
                emit syncView(old->activeViewId, QString(), QString(), true, false);
            } else {
                saveState(oldId);
            }
        }
        releaseStateIfIdle(oldId);
    }
    State *st = ensureState(noteId);
    st->views.append(viewId);
}

void NoteSession::activateView(int viewId)
{
    auto it = m_views.find(viewId);
    if (it == m_views.end()) {
        return;
    }
    State *st = ensureState(it->noteId);
    if (st->activeViewId == viewId) {
        return;
    }
    if (st->activeViewId >= 0) {
        emit syncView(st->activeViewId, QString(), QString(), false, false);
    }
    st->activeViewId = viewId;
    emit syncView(viewId, QString(), QString(), true, false);
}

void NoteSession::publish(int viewId, const QString &content, const QString &styles)
{
    auto it = m_views.find(viewId);
    if (it == m_views.end()) {
        return;
    }
    State *st = m_states.value(it->noteId);
    if (!st || st->activeViewId != viewId) {
        return;
    }
    if (st->content == content && st->styles == styles) {
        return;
    }
    st->content = content;
    st->styles = styles;
    st->dirty = true;
    st->timer->start();
    // 同一事件内同步给所有其他视图，无数据库往返、无 450ms 延时
    for (int other : st->views) {
        if (other != viewId) {
            emit syncView(other, content, styles, false, true);
        }
    }
}

void NoteSession::flushNote(qint64 noteId)
{
    saveState(noteId);
}

void NoteSession::flushAll()
{
    const QList<qint64> ids = m_states.keys();
    for (qint64 id : ids) {
        saveState(id);
    }
}

QVariantMap NoteSession::viewSnapshot(int viewId) const
{
    auto it = m_views.constFind(viewId);
    if (it == m_views.constEnd()) {
        return {};
    }
    const State *st = m_states.value(it->noteId);
    if (!st) {
        return {};
    }
    return {
        {"content", st->content},
        {"styles", st->styles},
        {"active", st->activeViewId == viewId}
    };
}
