#include "NoteLineHighlighter.h"

#include <QColor>
#include <QFont>
#include <QQuickTextDocument>
#include <QSyntaxHighlighter>
#include <QTextBlock>
#include <QTextBlockFormat>
#include <QTextCharFormat>
#include <QTextCursor>
#include <QTextDocument>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>
#include <QtMath>
#include <QSignalBlocker>
#include <QRegularExpression>
#include <algorithm>
#include <vector>

namespace {
struct LineStyle
{
    int heading = 0;
    QString textColor;
    QString bgColor;
    bool done = false;
};

struct SpanStyle
{
    int start = 0;
    int end = 0;
    QString textColor;
    QString bgColor;
    bool bold = false;
    bool strike = false;
};

LineStyle ParseLine(const QVariant &v)
{
    const QVariantMap m = v.toMap();
    LineStyle s;
    s.heading = m.value(QStringLiteral("heading")).toInt();
    s.textColor = m.value(QStringLiteral("textColor")).toString();
    s.bgColor = m.value(QStringLiteral("bgColor")).toString();
    s.done = m.value(QStringLiteral("done")).toBool();
    return s;
}

QVector<SpanStyle> ParseSpans(const QVariantList &list)
{
    QVector<SpanStyle> out;
    for (const QVariant &v : list) {
        const QVariantMap m = v.toMap();
        SpanStyle s;
        s.start = m.value(QStringLiteral("s")).toInt();
        s.end = m.value(QStringLiteral("e")).toInt();
        s.textColor = m.value(QStringLiteral("c")).toString();
        s.bgColor = m.value(QStringLiteral("b")).toString();
        s.bold = m.value(QStringLiteral("w")).toBool();
        s.strike = m.value(QStringLiteral("x")).toBool();
        if (s.end > s.start && (!s.textColor.isEmpty() || !s.bgColor.isEmpty()
                                || s.bold || s.strike)) {
            out.push_back(s);
        }
    }
    return out;
}

QRegularExpression BuildSearchRe(const QVariantList &list)
{
    QStringList tokens;
    for (const QVariant &v : list) {
        const QString t = v.toString().trimmed();
        if (!t.isEmpty()) {
            tokens.push_back(QRegularExpression::escape(t));
        }
    }
    if (tokens.isEmpty()) {
        return {};
    }
    // 长词优先，与列表高亮的正则交替匹配行为一致
    std::sort(tokens.begin(), tokens.end(), [](const QString &a, const QString &b) {
        return a.length() > b.length();
    });
    return QRegularExpression(tokens.join(QLatin1Char('|')),
                              QRegularExpression::CaseInsensitiveOption);
}

class BlockHighlighter : public QSyntaxHighlighter
{
public:
    BlockHighlighter(QTextDocument *doc, const QVariantList *lines,
                     const int *basePx, const QString *defaultColor)
        : QSyntaxHighlighter(doc)
        , m_lines(lines)
        , m_basePx(basePx)
        , m_defaultColor(defaultColor)
    {}

    void setSpans(const QVector<SpanStyle> &spans) { m_spans = spans; }
    void setSearchRe(const QRegularExpression &re) { m_searchRe = re; }

protected:
    void highlightBlock(const QString &text) override
    {
        const int line = currentBlock().firstLineNumber();
        if (text.isEmpty() || !m_lines || line < 0 || line >= m_lines->size()) {
            return;
        }
        const LineStyle st = ParseLine(m_lines->at(line));
        QTextCharFormat base;
        const int extra = st.heading == 1 ? 6 : st.heading == 2 ? 3 : st.heading == 3 ? 1 : 0;
        base.setProperty(QTextFormat::FontPixelSize, *m_basePx + extra);
        // 正文跟随应用字体字重（单字重细体会启用合成粗体以保持笔画饱满）；
        // 标题与搜索命中仍用 Bold
        base.setFontWeight(st.heading > 0 ? QFont::Bold
                                          : document()->defaultFont().weight());

        QColor fg = st.textColor.isEmpty() ? QColor(*m_defaultColor) : QColor(st.textColor);
        if (!fg.isValid()) {
            fg = QColor(*m_defaultColor);
        }
        if (st.done) {
            fg = QColor(QStringLiteral("#8E8D8A"));
            base.setFontStrikeOut(true);
        }
        base.setForeground(fg);
        if (!st.bgColor.isEmpty()) {
            const QColor bg(st.bgColor);
            if (bg.isValid()) {
                base.setBackground(bg);
            }
        }

        const int blockPos = currentBlock().position();
        const int blockLen = text.length();
        const int blockEnd = blockPos + blockLen;

        // 搜索命中区间（块内坐标，按从左到右不重叠匹配，与列表高亮一致）
        std::vector<QPair<int, int>> searchHits;
        if (m_searchRe.isValid()) {
            QRegularExpressionMatchIterator it = m_searchRe.globalMatch(text);
            while (it.hasNext()) {
                const QRegularExpressionMatch m = it.next();
                if (m.capturedLength() > 0) {
                    searchHits.push_back({m.capturedStart(), m.capturedEnd()});
                }
            }
        }

        // 把本块内所有字符级颜色与搜索命中边界切成片段，逐段构造完整格式后一次 setFormat，
        // 不依赖 QSyntaxHighlighter 多次重叠 setFormat 的合并行为。
        std::vector<int> cuts;
        cuts.push_back(0);
        cuts.push_back(blockLen);
        for (const SpanStyle &sp : m_spans) {
            if (sp.end <= blockPos || sp.start >= blockEnd) {
                continue;
            }
            const int s = qMax(0, sp.start - blockPos);
            const int e = qMin(blockLen, sp.end - blockPos);
            if (s > 0) cuts.push_back(s);
            if (e > 0 && e < blockLen) cuts.push_back(e);
        }
        for (const auto &hit : searchHits) {
            if (hit.first > 0) cuts.push_back(hit.first);
            if (hit.second < blockLen) cuts.push_back(hit.second);
        }
        std::sort(cuts.begin(), cuts.end());
        cuts.erase(std::unique(cuts.begin(), cuts.end()), cuts.end());

        for (size_t i = 0; i + 1 < cuts.size(); ++i) {
            const int s = cuts[i];
            const int e = cuts[i + 1];
            if (e <= s) continue;
            QTextCharFormat fmt = base;
            const int absS = blockPos + s;
            const int absE = blockPos + e;
            for (const SpanStyle &sp : m_spans) {
                if (sp.end <= absS || sp.start >= absE) continue;
                if (!sp.textColor.isEmpty()) {
                    const QColor c(sp.textColor);
                    if (c.isValid()) fmt.setForeground(c);
                }
                if (!sp.bgColor.isEmpty()) {
                    const QColor c(sp.bgColor);
                    if (c.isValid()) fmt.setBackground(c);
                }
                if (sp.bold) {
                    fmt.setFontWeight(QFont::Bold);
                }
                if (sp.strike) {
                    fmt.setFontStrikeOut(true);
                }
            }
            // 搜索关键字为临时视觉高亮，优先级高于用户设置的字符/行颜色
            for (const auto &hit : searchHits) {
                if (hit.first <= s && e <= hit.second) {
                    fmt.setForeground(QColor(QStringLiteral("#FFD479")));
                    fmt.setFontWeight(QFont::Bold);
                    fmt.setBackground(QColor(255, 212, 121, 52));
                    break;
                }
            }
            setFormat(s, e - s, fmt);
        }
    }

private:
    const QVariantList *m_lines;
    const int *m_basePx;
    const QString *m_defaultColor;
    QVector<SpanStyle> m_spans;
    QRegularExpression m_searchRe;
};
}

NoteLineHighlighter::NoteLineHighlighter(QObject *parent)
    : QObject(parent)
{}

NoteLineHighlighter::~NoteLineHighlighter()
{
    delete m_highlighter;
}

QObject *NoteLineHighlighter::textDocument() const
{
    return m_quickDoc;
}

void NoteLineHighlighter::setTextDocument(QObject *doc)
{
    auto *quickDoc = qobject_cast<QQuickTextDocument *>(doc);
    if (quickDoc == m_quickDoc) {
        return;
    }
    delete m_highlighter;
    m_highlighter = nullptr;
    m_quickDoc = quickDoc;
    if (m_quickDoc && m_quickDoc->textDocument()) {
        m_highlighter = new BlockHighlighter(m_quickDoc->textDocument(),
                                            &m_lines, &m_baseFontSize, &m_defaultColor);
    }
    emit textDocumentChanged();
}

void NoteLineHighlighter::setLineStyles(const QVariantList &lines, int baseFontSize,
                                        const QString &defaultColor, int basePad,
                                        int markerWidth, int indentStep,
                                        const QVariantList &spans,
                                        const QVariantList &searchTokens)
{
    m_lines = lines;
    m_spans = spans;
    m_baseFontSize = baseFontSize;
    m_defaultColor = defaultColor;
    if (!m_highlighter) {
        return;
    }
    auto *hl = static_cast<BlockHighlighter *>(m_highlighter);
    hl->setSpans(ParseSpans(spans));
    hl->setSearchRe(BuildSearchRe(searchTokens));
    QTextDocument *doc = m_highlighter->document();
    {
        // 阻断文档信号重入，避免 setBlockFormat 期间 QQuickTextEdit 反应导致块位置失效
        const QSignalBlocker blocker(doc);
        for (int i = 0; i < doc->blockCount(); ++i) {
            const QTextBlock block = doc->findBlockByNumber(i);
            if (!block.isValid()) {
                continue;
            }
            qreal left = basePad;
            if (i < lines.size()) {
                const QVariantMap m = lines.at(i).toMap();
                const int indent = qMax(0, m.value(QStringLiteral("indent")).toInt());
                const bool hasMarker = m.value(QStringLiteral("hasMarker")).toBool();
                left = basePad + indent * indentStep + (hasMarker ? markerWidth : 0);
            }
            QTextBlockFormat fmt = block.blockFormat();
            bool changed = false;
            if (qAbs(fmt.leftMargin() - left) > 0.5) {
                fmt.setLeftMargin(left);
                changed = true;
            }
            // 对齐钉钉便签的紧凑节奏：14px 正文配约 25px 行距（118% + 段后 3px）
            if (fmt.lineHeight() != 118 || fmt.lineHeightType() != QTextBlockFormat::ProportionalHeight) {
                fmt.setLineHeight(118, QTextBlockFormat::ProportionalHeight);
                changed = true;
            }
            if (qAbs(fmt.bottomMargin() - 3.0) > 0.5) {
                fmt.setBottomMargin(3.0);
                changed = true;
            }
            if (changed) {
                QTextCursor cursor(block);
                cursor.setBlockFormat(fmt);
            }
        }
    }
    m_highlighter->rehighlight();
}

void NoteLineHighlighter::refreshFont(const QFont &font)
{
    if (!m_highlighter) {
        return;
    }
    QTextDocument *doc = m_highlighter->document();
    if (!doc) {
        return;
    }
    doc->setDefaultFont(font);
    m_highlighter->rehighlight();
}
