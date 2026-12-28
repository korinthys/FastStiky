#include "NoteImageHelper.h"
#include "PortablePaths.h"

#include <QChar>
#include <QClipboard>
#include <QDir>
#include <QGuiApplication>
#include <QImage>
#include <QMimeData>
#include <QQuickTextDocument>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QAbstractTextDocumentLayout>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>
#include <QTextLayout>
#include <QTextLine>
#include <QTextImageFormat>
#include <QUrl>
#include <QUuid>
#include <QVariant>
#include <QtMath>

namespace {
constexpr int kMaxStoredHeight = 1400;
const QString kImageUrlPrefix = QStringLiteral("image://faststiky/");
}

NoteImageHelper::NoteImageHelper(QObject *parent)
    : QObject(parent)
{}

QObject *NoteImageHelper::textDocument() const
{
    return m_quickDoc;
}

void NoteImageHelper::setTextDocument(QObject *doc)
{
    auto *quickDoc = qobject_cast<QQuickTextDocument *>(doc);
    if (quickDoc == m_quickDoc) {
        return;
    }
    m_quickDoc = quickDoc;
    m_doc = quickDoc ? quickDoc->textDocument() : nullptr;
    emit textDocumentChanged();
}

QString NoteImageHelper::ImagePath(const QString &name)
{
    return PortablePaths::DataDir() + QStringLiteral("/images/") + name;
}

bool NoteImageHelper::clipboardHasImage() const
{
    const QClipboard *cb = QGuiApplication::clipboard();
    return cb && cb->mimeData() && cb->mimeData()->hasImage() && !cb->image().isNull();
}

QString NoteImageHelper::saveClipboardImage(int maxWidth)
{
    QClipboard *cb = QGuiApplication::clipboard();
    if (!cb || !cb->mimeData() || !cb->mimeData()->hasImage()) {
        return {};
    }
    QImage img = cb->image();
    if (img.isNull()) {
        return {};
    }
    const int limitW = qMax(80, maxWidth);
    if (img.width() > limitW || img.height() > kMaxStoredHeight) {
        const qreal ratio = qMin(qreal(limitW) / qreal(img.width()),
                                 qreal(kMaxStoredHeight) / qreal(img.height()));
        const int w = qMax(1, qRound(img.width() * ratio));
        const int h = qMax(1, qRound(img.height() * ratio));
        img = img.scaled(w, h, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }
    const QString dir = PortablePaths::DataDir() + QStringLiteral("/images");
    if (!QDir().mkpath(dir)) {
        qWarning("FastStiky: cannot create image directory: %s", qPrintable(dir));
        return {};
    }
    const QString name = QUuid::createUuid().toString(QUuid::WithoutBraces)
                         + QStringLiteral(".png");
    if (!img.save(ImagePath(name), "PNG")) {
        qWarning("FastStiky: cannot save pasted image: %s", qPrintable(name));
        return {};
    }
    return name;
}

void NoteImageHelper::applyImage(const QString &name, int pos, int maxWidth,
                                 qreal forcedWidth, qreal forcedHeight)
{
    if (!m_doc || name.isEmpty() || pos < 0 || pos >= m_doc->characterCount() - 1) {
        return;
    }
    if (m_doc->characterAt(pos) != QChar::ObjectReplacementCharacter) {
        return;
    }
    const QString path = ImagePath(name);
    const QImage img(path);
    if (img.isNull()) {
        qWarning("FastStiky: cannot load note image: %s", qPrintable(path));
        return;
    }
    const QString url = kImageUrlPrefix + name;
    QTextImageFormat fmt;
    fmt.setName(url);
    if (forcedWidth > 0 && forcedHeight > 0) {
        fmt.setWidth(forcedWidth);
        fmt.setHeight(forcedHeight);
    } else {
        const int limitW = qMax(80, maxWidth);
        const qreal ratio = img.width() > limitW ? qreal(limitW) / qreal(img.width()) : 1.0;
        fmt.setWidth(qMax(1, qRound(img.width() * ratio)));
        fmt.setHeight(qMax(1, qRound(img.height() * ratio)));
    }
    fmt.setVerticalAlignment(QTextCharFormat::AlignMiddle);

    m_doc->addResource(QTextDocument::ImageResource, QUrl(url), QVariant(img));
    QTextCursor cursor(m_doc);
    cursor.setPosition(pos);
    cursor.setPosition(pos + 1, QTextCursor::KeepAnchor);
    cursor.setCharFormat(fmt);
}

void NoteImageHelper::restoreImages(const QStringList &names, int maxWidth)
{
    if (!m_doc || names.isEmpty()) {
        return;
    }
    const QString text = m_doc->toPlainText();
    int idx = 0;
    for (int pos = 0; pos < text.length() && idx < names.size(); ++pos) {
        if (text.at(pos) != QChar::ObjectReplacementCharacter) {
            continue;
        }
        const QString spec = names.at(idx++);
        const int sep = spec.indexOf(QLatin1Char('|'));
        const QString name = sep >= 0 ? spec.left(sep) : spec;
        qreal w = 0;
        qreal h = 0;
        if (sep >= 0) {
            const QStringList wh = spec.mid(sep + 1).split(QLatin1Char('x'));
            if (wh.size() == 2) {
                bool okW = false;
                bool okH = false;
                w = wh.at(0).toDouble(&okW);
                h = wh.at(1).toDouble(&okH);
                if (!okW || !okH || w <= 0 || h <= 0) {
                    w = h = 0;
                }
            }
        }
        applyImage(name, pos, maxWidth, w, h);
    }
}

void NoteImageHelper::applyPendingImages(int maxWidth)
{
    restoreImages(m_pendingNames, maxWidth);
    m_pendingNames.clear();
}

QStringList NoteImageHelper::imageNames() const
{
    QStringList names;
    if (!m_doc) {
        return names;
    }
    const QString text = m_doc->toPlainText();
    for (int pos = 0; pos < text.length(); ++pos) {
        if (text.at(pos) != QChar::ObjectReplacementCharacter) {
            continue;
        }
        QTextCursor cursor(m_doc);
        cursor.setPosition(pos);
        cursor.setPosition(pos + 1, QTextCursor::KeepAnchor);
        const QTextImageFormat fmt = cursor.charFormat().toImageFormat();
        const QString url = fmt.isValid() ? fmt.name() : QString();
        names.append(url.startsWith(kImageUrlPrefix) ? url.mid(kImageUrlPrefix.length()) : QString());
    }
    return names;
}

QString NoteImageHelper::encodeText(const QString &text) const
{
    const QStringList names = imageNames();
    QString out;
    int idx = 0;
    int pos = 0;
    for (const QChar &ch : text) {
        if (ch != QChar::ObjectReplacementCharacter) {
            out += ch;
            ++pos;
            continue;
        }
        const QString name = idx < names.size() ? names.at(idx) : QString();
        qreal w = 0;
        qreal h = 0;
        if (m_doc && pos < m_doc->characterCount() - 1) {
            QTextCursor cursor(m_doc);
            cursor.setPosition(pos);
            cursor.setPosition(pos + 1, QTextCursor::KeepAnchor);
            const QTextImageFormat fmt = cursor.charFormat().toImageFormat();
            if (fmt.isValid()) {
                w = fmt.width();
                h = fmt.height();
            }
        }
        ++idx;
        ++pos;
        if (name.isEmpty()) {
            out += QStringLiteral("![图片]");
            continue;
        }
        QString spec = name;
        if (w > 0 && h > 0) {
            spec += QStringLiteral("|%1x%2").arg(qRound(w)).arg(qRound(h));
        }
        out += QStringLiteral("![图片](") + spec + QStringLiteral(")");
    }
    return out;
}

QString NoteImageHelper::decodeText(const QString &encoded)
{
    m_pendingNames.clear();
    QString out;
    const QRegularExpression re(QStringLiteral("!\\[图片\\]\\(([^)]+)\\)"));
    int last = 0;
    auto it = re.globalMatch(encoded);
    while (it.hasNext()) {
        const QRegularExpressionMatch m = it.next();
        out += encoded.mid(last, m.capturedStart() - last);
        m_pendingNames.append(m.captured(1));
        out += QChar::ObjectReplacementCharacter;
        last = m.capturedEnd();
    }
    out += encoded.mid(last);
    return out;
}

int NoteImageHelper::imagePosAt(qreal x, qreal y) const
{
    if (!m_doc) {
        return -1;
    }
    const QPointF pt(x, y);
    const int hit = m_doc->documentLayout()->hitTest(pt, Qt::ExactHit);
    const int candidates[3] = {hit, hit - 1, hit + 1};
    for (int pos : candidates) {
        if (pos < 0 || pos >= m_doc->characterCount() - 1) {
            continue;
        }
        if (m_doc->characterAt(pos) != QChar::ObjectReplacementCharacter) {
            continue;
        }
        QTextCursor cursor(m_doc);
        cursor.setPosition(pos);
        cursor.setPosition(pos + 1, QTextCursor::KeepAnchor);
        if (cursor.charFormat().isImageFormat()) {
            return pos;
        }
    }
    return -1;
}

QRectF NoteImageHelper::imageRectAt(int pos) const
{
    if (!m_doc || pos < 0 || pos >= m_doc->characterCount() - 1
        || m_doc->characterAt(pos) != QChar::ObjectReplacementCharacter) {
        return {};
    }
    QTextCursor cursor(m_doc);
    cursor.setPosition(pos);
    cursor.setPosition(pos + 1, QTextCursor::KeepAnchor);
    const QTextImageFormat fmt = cursor.charFormat().toImageFormat();
    if (!fmt.isValid()) {
        return {};
    }
    const QTextBlock block = m_doc->findBlock(pos);
    if (!block.isValid()) {
        return {};
    }
    const QRectF blockRect = m_doc->documentLayout()->blockBoundingRect(block);
    QTextLayout *layout = block.layout();
    if (!layout) {
        return blockRect;
    }
    const QTextLine line = layout->lineForTextPosition(pos - block.position());
    if (!line.isValid()) {
        return blockRect;
    }
    const QRectF lineRect = line.rect();
    const qreal w = fmt.width() > 0 ? fmt.width() : 80;
    const qreal h = fmt.height() > 0 ? fmt.height() : 60;
    // 同一行可能有文字/多张图片，用光标在该行内的 x 定位当前图片而非整行起点
    const qreal x = blockRect.x() + line.cursorToX(pos - block.position());
    return QRectF(x,
                  blockRect.y() + lineRect.y() + qMax<qreal>(0, (lineRect.height() - h) / 2),
                  w, h);
}

void NoteImageHelper::setImageSizeAt(int pos, qreal width, qreal height)
{
    if (!m_doc || pos < 0 || pos >= m_doc->characterCount() - 1
        || m_doc->characterAt(pos) != QChar::ObjectReplacementCharacter) {
        return;
    }
    QTextCursor cursor(m_doc);
    cursor.setPosition(pos);
    cursor.setPosition(pos + 1, QTextCursor::KeepAnchor);
    QTextImageFormat fmt = cursor.charFormat().toImageFormat();
    if (!fmt.isValid()) {
        return;
    }
    fmt.setWidth(qMax(48.0, width));
    fmt.setHeight(qMax(32.0, height));
    cursor.setCharFormat(fmt);
}
