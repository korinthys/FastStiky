#pragma once

#include "NoteStore.h"

#include <QAbstractListModel>
#include <QVariantMap>
#include <memory>

class NoteListModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(bool showTrash READ ShowTrash WRITE SetShowTrash NOTIFY ViewChanged)
    Q_PROPERTY(QString searchText READ SearchText WRITE SetSearchText NOTIFY searchChanged)
    Q_PROPERTY(int sortMode READ SortMode WRITE SetSortMode NOTIFY sortModeChanged)
    Q_PROPERTY(int activeCount READ ActiveCount NOTIFY CountsChanged)
    Q_PROPERTY(int trashCount READ TrashCount NOTIFY CountsChanged)

public:
    enum Role {
        IdRole = Qt::UserRole + 1,
        TitleRole,
        ContentRole,
        PreviewRole,
        CreatedAtRole,
        UpdatedAtRole,
        ShortTimeRole,
        ThumbnailRole,
        PinnedRole,
        DeletedRole,
        SectionRole
    };
    Q_ENUM(Role)

    explicit NoteListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    bool ShowTrash() const;
    void SetShowTrash(bool showTrash);
    QString SearchText() const;
    void SetSearchText(const QString &text);
    int ActiveCount() const;
    int TrashCount() const;
    int SortMode() const;
    void SetSortMode(int mode);

    Q_INVOKABLE qint64 CreateNote();
    Q_INVOKABLE void UpdateNote(qint64 id, const QString &title, const QString &content,
                                const QString &styles = {});
    Q_INVOKABLE void SetDeleted(qint64 id, bool deleted);
    Q_INVOKABLE void SetPinned(qint64 id, bool pinned);
    Q_INVOKABLE void DeleteForever(qint64 id);
    Q_INVOKABLE void EmptyTrash();
    Q_INVOKABLE int RowOfId(qint64 id) const;
    Q_INVOKABLE qint64 IdAt(int row) const;
    Q_INVOKABLE QVariantMap NoteById(qint64 id) const;

signals:
    void ViewChanged();
    void searchChanged();
    void sortModeChanged();
    void CountsChanged();
    void NoteCreated(qint64 id);
    void noteUpdated(qint64 id);

private:
    void Reload();
    static QString ShortTimeOf(const QString &createdIso, const QString &updatedIso, int sortMode);
    static QString ThumbnailOf(const QString &content);

    std::unique_ptr<NoteStore> m_store;
    QVector<NoteRecord> m_notes;
    bool m_showTrash = false;
    QString m_searchText;
    QStringList m_searchTokens;
    int m_activeCount = 0;
    int m_trashCount = 0;
    int m_sortMode = 0; // 0=最近创建, 1=最近编辑
};
