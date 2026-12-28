#pragma once

#include <QObject>
#include <QRectF>
#include <QString>
#include <QStringList>

class QQuickTextDocument;
class QTextDocument;

class NoteImageHelper : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QObject *textDocument READ textDocument WRITE setTextDocument NOTIFY textDocumentChanged)
public:
    explicit NoteImageHelper(QObject *parent = nullptr);

    static QString ImagePath(const QString &name);

    QObject *textDocument() const;
    void setTextDocument(QObject *doc);

    Q_INVOKABLE bool clipboardHasImage() const;
    Q_INVOKABLE QString saveClipboardImage(int maxWidth);
    Q_INVOKABLE void applyImage(const QString &name, int pos, int maxWidth,
                                qreal forcedWidth = 0, qreal forcedHeight = 0);
    Q_INVOKABLE void restoreImages(const QStringList &names, int maxWidth);
    Q_INVOKABLE void applyPendingImages(int maxWidth);
    Q_INVOKABLE QStringList imageNames() const;
    Q_INVOKABLE QString encodeText(const QString &text) const;
    Q_INVOKABLE QString decodeText(const QString &encoded);
    Q_INVOKABLE int imagePosAt(qreal x, qreal y) const;
    Q_INVOKABLE QRectF imageRectAt(int pos) const;
    Q_INVOKABLE void setImageSizeAt(int pos, qreal width, qreal height);

signals:
    void textDocumentChanged();

private:
    QQuickTextDocument *m_quickDoc = nullptr;
    QTextDocument *m_doc = nullptr;
    QStringList m_pendingNames;
};
