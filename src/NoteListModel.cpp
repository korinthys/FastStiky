#include "NoteListModel.h"
#include "NoteImageHelper.h"
#include "PortablePaths.h"

#include <QFileInfo>
#include <QRegularExpression>
#include <QSettings>
#include <QUrl>

NoteListModel::NoteListModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_store(std::make_unique<NoteStore>())
{
    QSettings settings(PortablePaths::DataDir() + QStringLiteral("/settings.ini"),
                       QSettings::IniFormat);
    m_sortMode = settings.value(QStringLiteral("list/sortMode"), 0).toInt();
    if (m_sortMode != 0 && m_sortMode != 1) {
        m_sortMode = 0;
    }
    Reload();
}

int NoteListModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_notes.size();
}

QVariant NoteListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_notes.size()) {
        return {};
    }
    const NoteRecord &rec = m_notes.at(index.row());
    switch (role) {
    case IdRole: return rec.id;
    case TitleRole: return NoteStore::TitleOf(rec.content);
    case ContentRole: return rec.content;
    case PreviewRole: return NoteStore::PreviewOf(rec.content, m_searchTokens);
    case CreatedAtRole: return rec.createdAt;
    case UpdatedAtRole: return rec.updatedAt;
    case ShortTimeRole: return ShortTimeOf(rec.createdAt, rec.updatedAt);
    case ThumbnailRole: return ThumbnailOf(rec.content);
    case PinnedRole: return rec.pinned;
    case DeletedRole: return rec.deleted;
    case SectionRole: return m_showTrash ? QString() : (rec.pinned ? QStringLiteral("置顶") : QStringLiteral("其他"));
    default: return {};
    }
}

QHash<int, QByteArray> NoteListModel::roleNames() const
{
    return {
        {IdRole, "noteId"},
        {TitleRole, "title"},
        {ContentRole, "content"},
        {PreviewRole, "preview"},
        {CreatedAtRole, "createdAt"},
        {UpdatedAtRole, "updatedAt"},
        {ShortTimeRole, "shortTime"},
        {ThumbnailRole, "thumbnail"},
        {PinnedRole, "pinned"},
        {DeletedRole, "deleted"},
        {SectionRole, "section"}
    };
}

bool NoteListModel::ShowTrash() const
{
    return m_showTrash;
}

void NoteListModel::SetShowTrash(bool showTrash)
{
    if (m_showTrash == showTrash) {
        return;
    }
    m_showTrash = showTrash;
    emit ViewChanged();
    Reload();
}

QString NoteListModel::SearchText() const
{
    return m_searchText;
}

void NoteListModel::SetSearchText(const QString &text)
{
    if (m_searchText == text) {
        return;
    }
    m_searchText = text;
    emit searchChanged();
    Reload();
}

int NoteListModel::ActiveCount() const
{
    return m_activeCount;
}

int NoteListModel::TrashCount() const
{
    return m_trashCount;
}

int NoteListModel::SortMode() const
{
    return m_sortMode;
}

void NoteListModel::SetSortMode(int mode)
{
    if (mode != 0 && mode != 1) {
        return;
    }
    if (m_sortMode == mode) {
        return;
    }
    m_sortMode = mode;
    QSettings settings(PortablePaths::DataDir() + QStringLiteral("/settings.ini"),
                       QSettings::IniFormat);
    settings.setValue(QStringLiteral("list/sortMode"), m_sortMode);
    emit sortModeChanged();
    Reload();
}

void NoteListModel::Reload()
{
    const auto active = m_store->LoadNotes(false);
    const auto trash = m_store->LoadNotes(true);
    m_activeCount = active.size();
    m_trashCount = trash.size();

    m_searchTokens = NoteStore::SearchTokens(m_searchText);
    beginResetModel();
    m_notes = m_store->LoadNotes(m_showTrash, m_searchText,
                                 static_cast<NoteStore::SortMode>(m_sortMode));
    endResetModel();
    emit CountsChanged();
}

qint64 NoteListModel::CreateNote()
{
    const qint64 id = m_store->CreateNote();
    if (id > 0) {
        Reload();
        emit NoteCreated(id);
    }
    return id;
}

void NoteListModel::UpdateNote(qint64 id, const QString &title, const QString &content,
                               const QString &styles)
{
    if (!m_store->UpdateNote(id, title, content, styles)) {
        return;
    }
    const QString updated = NoteStore::NowIso();
    // 必须先刷新内存缓存再发 noteUpdated：主界面与贴片各自持有 NoteEditor，
    // 它们收到信号后会立刻调用 NoteById() 重新载入，若缓存仍是旧值就会载入上一版内容
    for (int i = 0; i < m_notes.size(); ++i) {
        if (m_notes[i].id == id) {
            m_notes[i].title = title;
            m_notes[i].content = content;
            m_notes[i].styles = styles;
            m_notes[i].updatedAt = updated;
            const QModelIndex idx = index(i);
            emit dataChanged(idx, idx, {TitleRole, ContentRole, PreviewRole, UpdatedAtRole, ShortTimeRole,
                                        ThumbnailRole});
            break;
        }
    }
    emit noteUpdated(id);
}

void NoteListModel::SetDeleted(qint64 id, bool deleted)
{
    if (m_store->SetDeleted(id, deleted)) {
        Reload();
    }
}

void NoteListModel::SetPinned(qint64 id, bool pinned)
{
    if (m_store->SetPinned(id, pinned)) {
        Reload();
    }
}

void NoteListModel::DeleteForever(qint64 id)
{
    if (m_store->DeleteForever(id)) {
        Reload();
    }
}

void NoteListModel::EmptyTrash()
{
    if (m_store->EmptyTrash()) {
        Reload();
    }
}

int NoteListModel::RowOfId(qint64 id) const
{
    for (int i = 0; i < m_notes.size(); ++i) {
        if (m_notes[i].id == id) {
            return i;
        }
    }
    return -1;
}

qint64 NoteListModel::IdAt(int row) const
{
    if (row < 0 || row >= m_notes.size()) {
        return -1;
    }
    return m_notes.at(row).id;
}

QVariantMap NoteListModel::NoteById(qint64 id) const
{
    const int row = RowOfId(id);
    if (row < 0) {
        return {};
    }
    const NoteRecord &rec = m_notes.at(row);
    return {
        {"id", rec.id},
        {"title", rec.title},
        {"content", rec.content},
        {"styles", rec.styles},
        {"createdAt", rec.createdAt},
        {"updatedAt", rec.updatedAt},
        {"pinned", rec.pinned},
        {"deleted", rec.deleted}
    };
}

QString NoteListModel::ThumbnailOf(const QString &content)
{
    static const QRegularExpression re(QStringLiteral("!\\[图片\\]\\(([^)|]+)(?:\\|[^)]*)?\\)"));
    const auto m = re.match(content);
    if (!m.hasMatch()) {
        return {};
    }
    const QString path = NoteImageHelper::ImagePath(m.captured(1));
    if (!QFileInfo::exists(path)) {
        return {};
    }
    return QUrl::fromLocalFile(path).toString();
}

namespace {
// 仅显示月日与时间，如 "yyyy-MM-dd HH:mm" → "MM-dd HH:mm"；排序仍使用库中完整年份
QString ShortStamp(const QString &iso)
{
    const QStringList parts = iso.split(QLatin1Char(' '));
    if (parts.size() == 2) {
        const QStringList date = parts.at(0).split(QLatin1Char('-'));
        if (date.size() == 3) {
            return QStringLiteral("%1-%2 %3")
                .arg(date.at(1), date.at(2), parts.at(1));
        }
    }
    return iso;
}
}

QString NoteListModel::ShortTimeOf(const QString &createdIso, const QString &updatedIso)
{
    // C = Create（创建时间），E = Edit（编辑时间）；排序仍使用库中完整年份
    return QStringLiteral("C %1 · E %2").arg(ShortStamp(createdIso), ShortStamp(updatedIso));
}
