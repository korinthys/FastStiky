#pragma once

#include <QObject>
#include <QSqlDatabase>
#include <QString>
#include <QStringList>
#include <QVector>

struct NoteRecord
{
    qint64 id = 0;
    QString title;
    QString content;
    QString styles;
    QString createdAt;
    QString updatedAt;
    bool deleted = false;
    bool pinned = false;
};

class NoteStore : public QObject
{
    Q_OBJECT
public:
    explicit NoteStore(QObject *parent = nullptr);
    ~NoteStore() override;

    qint64 CreateNote();
    bool UpdateNote(qint64 id, const QString &title, const QString &content,
                    const QString &styles = {});
    bool SetDeleted(qint64 id, bool deleted);
    bool SetPinned(qint64 id, bool pinned);
    bool DeleteForever(qint64 id);
    bool EmptyTrash();

    enum class SortMode { Created = 0, Updated = 1 };
    QVector<NoteRecord> LoadNotes(bool showDeleted, const QString &keyword = {},
                                  SortMode sortMode = SortMode::Created) const;
    static QString NowIso();
    static QString TitleOf(const QString &content);
    static QString PreviewOf(const QString &content, const QStringList &tokens = {});
    static QStringList SearchTokens(const QString &keyword);

private:
    void InitDb();

    QSqlDatabase m_db;
};
