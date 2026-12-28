#include "NoteStore.h"
#include "PortablePaths.h"

#include <QDateTime>
#include <QDir>
#include <QLocale>
#include <QSqlError>
#include <QSqlQuery>
#include <QStandardPaths>
#include <QStringList>
#include <QRegularExpression>

namespace {
// 图片在正文中以内部占位串 "![图片](文件名|宽x高)" 保存，仅此一种形式代表图片
bool IsImageLine(const QString &line)
{
    return line.trimmed().startsWith(QStringLiteral("![图片]("));
}
}

NoteStore::NoteStore(QObject *parent)
    : QObject(parent)
{
    InitDb();
}

NoteStore::~NoteStore()
{
    if (m_db.isOpen()) {
        m_db.close();
    }
}

void NoteStore::InitDb()
{
    const QString dir = PortablePaths::DataDir();
    QDir().mkpath(dir);

    m_db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), QStringLiteral("faststiky_main"));
    m_db.setDatabaseName(dir + QStringLiteral("/faststiky.sqlite"));
    if (!m_db.open()) {
        qWarning("FastStiky: cannot open database: %s", qPrintable(m_db.lastError().text()));
        return;
    }

    QSqlQuery query(m_db);
    query.exec(QStringLiteral(
        "CREATE TABLE IF NOT EXISTS notes ("
        "id INTEGER PRIMARY KEY AUTOINCREMENT,"
        "title TEXT NOT NULL DEFAULT '',"
        "content TEXT NOT NULL DEFAULT '',"
        "styles TEXT NOT NULL DEFAULT '',"
        "created_at TEXT NOT NULL,"
        "updated_at TEXT NOT NULL,"
        "deleted INTEGER NOT NULL DEFAULT 0,"
        "pinned INTEGER NOT NULL DEFAULT 0)"));
    query.exec(QStringLiteral(
        "CREATE INDEX IF NOT EXISTS idx_notes_updated ON notes(updated_at DESC)"));
}

QString NoteStore::NowIso()
{
    return QLocale::c().toString(QDateTime::currentDateTime(), QStringLiteral("yyyy-MM-dd HH:mm"));
}

qint64 NoteStore::CreateNote()
{
    if (!m_db.isOpen()) {
        return 0;
    }
    const QString now = NowIso();
    QSqlQuery query(m_db);
    query.prepare(QStringLiteral(
        "INSERT INTO notes (title, content, created_at, updated_at, deleted, pinned) "
        "VALUES ('', '', ?, ?, 0, 0)"));
    query.addBindValue(now);
    query.addBindValue(now);
    if (!query.exec()) {
        qWarning("FastStiky: create note failed: %s", qPrintable(query.lastError().text()));
        return 0;
    }
    return query.lastInsertId().toLongLong();
}

bool NoteStore::UpdateNote(qint64 id, const QString &title, const QString &content,
                           const QString &styles)
{
    QSqlQuery query(m_db);
    query.prepare(QStringLiteral(
        "UPDATE notes SET title = ?, content = ?, styles = ?, updated_at = ? WHERE id = ?"));
    // QML 传入的空字符串可能是 null QString，直接绑定会变成 SQL NULL 触发 NOT NULL 约束
    query.addBindValue(title.isEmpty() ? QStringLiteral("") : title);
    query.addBindValue(content.isEmpty() ? QStringLiteral("") : content);
    query.addBindValue(styles.isEmpty() ? QStringLiteral("") : styles);
    query.addBindValue(NowIso());
    query.addBindValue(id);
    if (!query.exec()) {
        qWarning("FastStiky: update note %lld failed: %s",
                 static_cast<long long>(id), qPrintable(query.lastError().text()));
        return false;
    }
    return true;
}

bool NoteStore::SetDeleted(qint64 id, bool deleted)
{
    QSqlQuery query(m_db);
    query.prepare(QStringLiteral("UPDATE notes SET deleted = ?, updated_at = ? WHERE id = ?"));
    query.addBindValue(deleted ? 1 : 0);
    query.addBindValue(NowIso());
    query.addBindValue(id);
    return query.exec();
}

bool NoteStore::SetPinned(qint64 id, bool pinned)
{
    QSqlQuery query(m_db);
    query.prepare(QStringLiteral("UPDATE notes SET pinned = ? WHERE id = ?"));
    query.addBindValue(pinned ? 1 : 0);
    query.addBindValue(id);
    return query.exec();
}

bool NoteStore::DeleteForever(qint64 id)
{
    QSqlQuery query(m_db);
    query.prepare(QStringLiteral("DELETE FROM notes WHERE id = ?"));
    query.addBindValue(id);
    return query.exec();
}

bool NoteStore::EmptyTrash()
{
    QSqlQuery query(m_db);
    return query.exec(QStringLiteral("DELETE FROM notes WHERE deleted = 1"));
}

QVector<NoteRecord> NoteStore::LoadNotes(bool showDeleted, const QString &keyword,
                                         SortMode sortMode) const
{
    QVector<NoteRecord> result;
    if (!m_db.isOpen()) {
        return result;
    }

    const QStringList tokens = SearchTokens(keyword);

    QSqlQuery query(m_db);
    const QString orderBy = sortMode == SortMode::Updated
        ? QStringLiteral("ORDER BY pinned DESC, updated_at DESC, id DESC")
        : QStringLiteral("ORDER BY pinned DESC, created_at DESC, id DESC");
    query.prepare(QStringLiteral(
        "SELECT id, title, content, styles, created_at, updated_at, deleted, pinned FROM notes "
        "WHERE deleted = ? ") + orderBy);
    query.addBindValue(showDeleted ? 1 : 0);

    if (!query.exec()) {
        qWarning("FastStiky: load notes failed: %s", qPrintable(query.lastError().text()));
        return result;
    }

    while (query.next()) {
        NoteRecord rec;
        rec.id = query.value(0).toLongLong();
        rec.title = query.value(1).toString();
        rec.content = query.value(2).toString();
        rec.styles = query.value(3).toString();
        rec.createdAt = query.value(4).toString();
        rec.updatedAt = query.value(5).toString();
        rec.deleted = query.value(6).toBool();
        rec.pinned = query.value(7).toBool();
        if (!tokens.isEmpty()) {
            const QString haystack = TitleOf(rec.content) + QChar::LineFeed + rec.content;
            bool matched = true;
            for (const QString &token : tokens) {
                if (!haystack.contains(token, Qt::CaseInsensitive)) {
                    matched = false;
                    break;
                }
            }
            if (!matched) {
                continue;
            }
        }
        result.push_back(rec);
    }
    return result;
}

QStringList NoteStore::SearchTokens(const QString &keyword)
{
    return keyword.trimmed().split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
}

QString NoteStore::TitleOf(const QString &content)
{
    const QStringList lines = content.split(QLatin1Char('\n'));
    for (const QString &line : lines) {
        const QString t = line.trimmed();
        if (t.isEmpty()) {
            continue;
        }
        const QString cleaned = t;
        if (IsImageLine(cleaned)) {
            return QStringLiteral("图片");
        }
        if (!cleaned.isEmpty()) {
            return cleaned;
        }
    }
    return {};
}

QString NoteStore::PreviewOf(const QString &content, const QStringList &tokens)
{
    const QStringList lines = content.split(QLatin1Char('\n'));
    int titleRow = -1;
    for (int i = 0; i < lines.size(); ++i) {
        if (!lines.at(i).trimmed().isEmpty()) {
            titleRow = i;
            break;
        }
    }
    if (titleRow < 0) {
        return {};
    }
    QStringList rest;
    for (int i = titleRow + 1; i < lines.size(); ++i) {
        const QString t = lines.at(i).trimmed();
        if (t.isEmpty()) {
            continue;
        }
        const QString cleaned = t;
        if (cleaned.isEmpty()) {
            continue;
        }
        rest.push_back(IsImageLine(t) ? QStringLiteral("[图片]") : cleaned);
    }
    const QString full = rest.join(QLatin1Char(' ')).simplified();
    if (full.isEmpty()) {
        return {};
    }
    constexpr int kPreviewLen = 48;
    const auto containsAny = [&tokens](const QString &text) {
        for (const QString &token : tokens) {
            if (text.contains(token, Qt::CaseInsensitive)) {
                return true;
            }
        }
        return false;
    };
    const QString head = full.length() > kPreviewLen
                             ? full.left(kPreviewLen) + QStringLiteral("…")
                             : full;
    if (tokens.isEmpty() || containsAny(head)) {
        return head;
    }
    // 命中位置在前 48 字之外时，截取命中附近的上下文，保证列表里能看到高亮
    int hit = full.length();
    for (const QString &token : tokens) {
        const int idx = full.indexOf(token, 0, Qt::CaseInsensitive);
        if (idx >= 0 && idx < hit) {
            hit = idx;
        }
    }
    if (hit >= full.length()) {
        return head;
    }
    // 让首个命中尽量靠近预览开头，避免被单行 elide 截掉
    int start = qMax(0, hit - 6);
    int end = qMin(full.length(), start + kPreviewLen);
    QString snippet = full.mid(start, end - start);
    if (start > 0) {
        snippet.prepend(QStringLiteral("…"));
    }
    if (end < full.length()) {
        snippet.append(QStringLiteral("…"));
    }
    return snippet;
}
