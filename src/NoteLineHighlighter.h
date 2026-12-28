#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>

class QFont;
class QQuickTextDocument;
class QSyntaxHighlighter;

// 把逐行样式（标题级别 / 字体颜色 / 背景颜色 / 待办完成）施加到 TextArea 底层 QTextDocument。
// 样式走 QSyntaxHighlighter，不写入纯文本，光标、选区、序列化均不受影响。
class NoteLineHighlighter : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QObject *textDocument READ textDocument WRITE setTextDocument NOTIFY textDocumentChanged)

public:
    explicit NoteLineHighlighter(QObject *parent = nullptr);
    ~NoteLineHighlighter() override;

    QObject *textDocument() const;
    void setTextDocument(QObject *doc);

    // lines: [{heading:int, textColor:string, bgColor:string, done:bool,
    //          indent:int, hasMarker:bool}, ...]
    // spans: [{s:int, e:int, c:string, b:string}, ...] 字符级颜色，绝对纯文本坐标，覆盖行级颜色
    // searchTokens: 搜索关键字，命中处临时暖黄加粗（仅显示，不写入正文/样式）
    // 逐行文字起点 = basePad + indent * indentStep + (hasMarker ? markerWidth : 0)
    Q_INVOKABLE void setLineStyles(const QVariantList &lines, int baseFontSize,
                                   const QString &defaultColor, int basePad,
                                   int markerWidth, int indentStep,
                                   const QVariantList &spans = {},
                                   const QVariantList &searchTokens = {});
    // 界面字体切换后同步底层文档默认字体并重新高亮，保证正文与行首标记一致
    Q_INVOKABLE void refreshFont(const QFont &font);

signals:
    void textDocumentChanged();

private:
    QQuickTextDocument *m_quickDoc = nullptr;
    QSyntaxHighlighter *m_highlighter = nullptr;
    QVariantList m_lines;
    QVariantList m_spans;
    int m_baseFontSize = 15;
    QString m_defaultColor = QStringLiteral("#F2F2F5");
};
