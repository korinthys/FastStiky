#include "MarkdownPaste.h"

#include <QClipboard>
#include <QColor>
#include <QGuiApplication>
#include <QMimeData>
#include <QRegularExpression>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>
#include <algorithm>

namespace {

struct Flags
{
    bool bold = false;
    bool strike = false;
    QString color;
    QString bg;
    bool operator==(const Flags &o) const {
        return bold == o.bold && strike == o.strike
               && color == o.color && bg == o.bg;
    }
    bool operator!=(const Flags &o) const { return !(*this == o); }
    bool any() const { return bold || strike || !color.isEmpty() || !bg.isEmpty(); }
};

struct LineStyle
{
    QString kind = QStringLiteral("text");
    bool done = false;
    int heading = 0;
    int indent = 0;

    QVariantMap toMap() const
    {
        QVariantMap m;
        m.insert(QStringLiteral("kind"), kind);
        m.insert(QStringLiteral("done"), done);
        m.insert(QStringLiteral("heading"), heading);
        m.insert(QStringLiteral("indent"), indent);
        m.insert(QStringLiteral("textColor"), QString());
        m.insert(QStringLiteral("bgColor"), QString());
        return m;
    }
};

bool IsWordChar(QChar c)
{
    return c.isLetterOrNumber() || c == QLatin1Char('_');
}

bool IsEscapable(QChar c)
{
    static const QString kEscapable = QStringLiteral("\\`*_{}[]()#+-.!~>|");
    return kEscapable.contains(c);
}

// 对单行正文解析行内标记，剥离语法字符并在 flags 中记录加粗/删除线
bool ParseInline(const QString &src, QString &out, QVector<Flags> &flags)
{
    bool consumed = false;
    int i = 0;
    const int n = src.size();
    while (i < n) {
        const QChar c = src.at(i);
        if (c == QLatin1Char('\\') && i + 1 < n && IsEscapable(src.at(i + 1))) {
            out.append(src.at(i + 1));
            flags.push_back(Flags{});
            consumed = true;
            i += 2;
            continue;
        }
        // 链接 [文字](地址)：只保留可见文字
        if (c == QLatin1Char('[')) {
            const int mid = src.indexOf(QStringLiteral("]("), i + 1);
            const int end = mid >= 0 ? src.indexOf(QLatin1Char(')'), mid + 2) : -1;
            if (end > mid + 2) {
                const QString label = src.mid(i + 1, mid - i - 1);
                QString subOut;
                QVector<Flags> subFlags;
                if (ParseInline(label, subOut, subFlags)) {
                    consumed = true;
                }
                out.append(subOut);
                flags.append(subFlags);
                consumed = true;
                i = end + 1;
                continue;
            }
        }
        // 行内代码 `code`：剥离反引号，保留内容
        if (c == QLatin1Char('`')) {
            const int end = src.indexOf(QLatin1Char('`'), i + 1);
            if (end > i + 1) {
                out.append(src.mid(i + 1, end - i - 1));
                flags.append(QVector<Flags>(end - i - 1, Flags{}));
                consumed = true;
                i = end + 1;
                continue;
            }
        }
        // 加粗 **bold** / __bold__
        bool isBold = false;
        QString delim;
        if (c == QLatin1Char('*') && i + 1 < n && src.at(i + 1) == QLatin1Char('*')) {
            isBold = true;
            delim = QStringLiteral("**");
        } else if (c == QLatin1Char('_') && i + 1 < n && src.at(i + 1) == QLatin1Char('_')) {
            // 避免误伤标识符中的 foo_bar_baz
            const bool atWordBoundary = (i == 0) || !IsWordChar(src.at(i - 1));
            if (atWordBoundary) {
                isBold = true;
                delim = QStringLiteral("__");
            }
        }
        if (isBold) {
            const int end = src.indexOf(delim, i + 2);
            if (end > i + 2) {
                const QString inner = src.mid(i + 2, end - i - 2);
                QString subOut;
                QVector<Flags> subFlags;
                ParseInline(inner, subOut, subFlags);
                for (Flags &f : subFlags) {
                    f.bold = true;
                }
                out.append(subOut);
                flags.append(subFlags);
                consumed = true;
                i = end + 2;
                continue;
            }
        }
        // 删除线 ~~text~~
        if (c == QLatin1Char('~') && i + 1 < n && src.at(i + 1) == QLatin1Char('~')) {
            const int end = src.indexOf(QStringLiteral("~~"), i + 2);
            if (end > i + 2) {
                const QString inner = src.mid(i + 2, end - i - 2);
                QString subOut;
                QVector<Flags> subFlags;
                ParseInline(inner, subOut, subFlags);
                for (Flags &f : subFlags) {
                    f.strike = true;
                }
                out.append(subOut);
                flags.append(subFlags);
                consumed = true;
                i = end + 2;
                continue;
            }
        }
        out.append(c);
        flags.push_back(Flags{});
        ++i;
    }
    return consumed;
}

int LeadingIndent(const QString &line)
{
    int spaces = 0;
    for (const QChar c : line) {
        if (c == QLatin1Char(' ')) {
            ++spaces;
        } else if (c == QLatin1Char('\t')) {
            spaces += 2;
        } else {
            break;
        }
    }
    return qMin(8, spaces / 2);
}

bool IsFence(const QString &line)
{
    const QString t = line.trimmed();
    return t.startsWith(QStringLiteral("```")) || t.startsWith(QStringLiteral("~~~"));
}

QVariantList BuildSpans(const QVector<Flags> &allFlags)
{
    QVariantList spans;
    int s = 0;
    while (s < allFlags.size()) {
        if (!allFlags.at(s).any()) {
            ++s;
            continue;
        }
        const Flags cur = allFlags.at(s);
        int e = s + 1;
        while (e < allFlags.size() && allFlags.at(e) == cur) {
            ++e;
        }
        QVariantMap sp;
        sp.insert(QStringLiteral("s"), s);
        sp.insert(QStringLiteral("e"), e);
        sp.insert(QStringLiteral("c"), cur.color);
        sp.insert(QStringLiteral("b"), cur.bg);
        sp.insert(QStringLiteral("w"), cur.bold);
        sp.insert(QStringLiteral("x"), cur.strike);
        spans.push_back(sp);
        s = e;
    }
    return spans;
}

// ---------- HTML 富文本粘贴解析 ----------

QString AttrValue(const QString &attrs, const QString &name)
{
    QRegularExpression re(QStringLiteral("\\b") + name
                          + QStringLiteral("\\s*=\\s*\"([^\"]*)\""));
    QRegularExpressionMatch m = re.match(attrs);
    if (m.hasMatch()) {
        return m.captured(1);
    }
    re.setPattern(QStringLiteral("\\b") + name + QStringLiteral("\\s*=\\s*'([^']*)'"));
    m = re.match(attrs);
    return m.hasMatch() ? m.captured(1) : QString();
}

QString CssColor(const QString &css, const QString &prop)
{
    QRegularExpression re(QStringLiteral("(?:^|;)\\s*") + prop
                          + QStringLiteral("\\s*:\\s*(#[0-9a-fA-F]{3,8}|rgba?\\([^)]*\\))"));
    const QRegularExpressionMatch m = re.match(css);
    if (!m.hasMatch()) {
        return QString();
    }
    const QColor c(m.captured(1));
    return c.isValid() ? c.name(QColor::HexRgb) : QString();
}

void ApplyCssStyle(const QString &style, Flags &f)
{
    if (QRegularExpression(QStringLiteral("font-weight\\s*:\\s*(bold|[6-9]00)"))
            .match(style).hasMatch()) {
        f.bold = true;
    }
    if (QRegularExpression(QStringLiteral("text-decoration[^;]*line-through|text-decoration-line\\s*:\\s*line-through"))
            .match(style).hasMatch()) {
        f.strike = true;
    }
    const QString col = CssColor(style, QStringLiteral("color"));
    if (!col.isEmpty()) {
        f.color = col;
    }
    const QString bg = CssColor(style, QStringLiteral("background-color"));
    if (!bg.isEmpty()) {
        f.bg = bg;
    }
}

QString DecodeEntities(const QString &s)
{
    if (!s.contains(QLatin1Char('&'))) {
        return s;
    }
    QString out;
    out.reserve(s.size());
    for (int i = 0; i < s.size();) {
        if (s.at(i) != QLatin1Char('&')) {
            out.append(s.at(i++));
            continue;
        }
        const int end = s.indexOf(QLatin1Char(';'), i + 1);
        if (end < 0 || end - i > 12) {
            out.append(s.at(i++));
            continue;
        }
        const QString ent = s.mid(i + 1, end - i - 1);
        if (ent == QLatin1String("amp")) {
            out.append(QLatin1Char('&'));
        } else if (ent == QLatin1String("lt")) {
            out.append(QLatin1Char('<'));
        } else if (ent == QLatin1String("gt")) {
            out.append(QLatin1Char('>'));
        } else if (ent == QLatin1String("quot")) {
            out.append(QLatin1Char('"'));
        } else if (ent == QLatin1String("apos")) {
            out.append(QLatin1Char('\''));
        } else if (ent == QLatin1String("nbsp")) {
            out.append(QChar(0x00A0));
        } else if (ent.startsWith(QLatin1Char('#'))) {
            bool ok = false;
            const int base = (ent.size() > 1
                              && (ent.at(1) == QLatin1Char('x') || ent.at(1) == QLatin1Char('X')))
                             ? 16 : 10;
            const int cp = ent.mid(base == 16 ? 2 : 1).toInt(&ok, base);
            if (ok && cp > 0 && cp <= 0x10FFFF) {
                if (cp > 0xFFFF) {
                    const char32_t uc = static_cast<char32_t>(cp);
                    out.append(QString::fromUcs4(&uc, 1));
                } else {
                    out.append(QChar(cp));
                }
            } else {
                out.append(s.mid(i, end - i + 1));
            }
        } else {
            out.append(s.mid(i, end - i + 1));
        }
        i = end + 1;
    }
    return out;
}

struct HtmlFlagsLevel
{
    QString tag;
    Flags saved;
};

struct HtmlBuilder
{
    QString outText;
    QVector<Flags> allFlags;
    QVariantList lines;
    bool hasEmittedLine = false;
    bool found = false;

    LineStyle line;
    QString text;
    QVector<Flags> flags;
    Flags active;

    struct ListLevel { QString tag; };
    QVector<ListLevel> listStack;
    QVector<HtmlFlagsLevel> inlineStack;
    int blockquoteDepth = 0;
    int preDepth = 0;
    int skipDepth = 0;

    void appendChar(const QChar &c)
    {
        text.append(c);
        flags.push_back(active);
    }

    void flushLine(bool force = false)
    {
        if (!force && text.isEmpty() && line.kind == QLatin1String("text")
                && line.heading == 0 && line.indent == 0) {
            return;
        }
        if (hasEmittedLine) {
            outText.append(QLatin1Char('\n'));
            allFlags.push_back(Flags{});
        }
        outText.append(text);
        allFlags.append(flags);
        lines.push_back(line.toMap());
        hasEmittedLine = true;
        line = LineStyle{};
        text.clear();
        flags.clear();
    }

    void emitDivider()
    {
        flushLine();
        if (hasEmittedLine) {
            outText.append(QLatin1Char('\n'));
            allFlags.push_back(Flags{});
        }
        lines.push_back(LineStyle{QStringLiteral("divider"), false, 0, 0}.toMap());
        hasEmittedLine = true;
    }

    void pushInline(const QString &tag, const Flags &next)
    {
        inlineStack.push_back(HtmlFlagsLevel{tag, active});
        active = next;
    }

    void popInline(const QString &tag)
    {
        for (int i = inlineStack.size() - 1; i >= 0; --i) {
            if (inlineStack.at(i).tag == tag) {
                active = inlineStack.at(i).saved;
                inlineStack.resize(i);
                return;
            }
        }
    }
};

void AppendHtmlText(HtmlBuilder &b, const QString &raw)
{
    QString s = DecodeEntities(raw);
    if (b.preDepth > 0) {
        s.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
        s.replace(QLatin1Char('\r'), QLatin1Char('\n'));
        for (const QChar c : s) {
            b.appendChar(c);
        }
        return;
    }
    s.replace(QLatin1Char('\r'), QLatin1Char(' '));
    s.replace(QLatin1Char('\n'), QLatin1Char(' '));
    s.replace(QLatin1Char('\t'), QLatin1Char(' '));
    bool lastSpace = false;
    for (const QChar c : s) {
        if (c == QLatin1Char(' ')) {
            if (!lastSpace && !b.text.isEmpty()) {
                b.appendChar(c);
            }
            lastSpace = true;
        } else {
            b.appendChar(c);
            lastSpace = false;
        }
    }
}

bool IsHeadingTag(const QString &tag)
{
    return tag.size() == 2 && tag.at(0) == QLatin1Char('h') && tag.at(1).isDigit();
}

void HandleHtmlTag(HtmlBuilder &b, const QString &tag, const QString &attrs, bool closing)
{
    if (tag == QLatin1String("script") || tag == QLatin1String("style")
            || tag == QLatin1String("head")) {
        if (closing) {
            b.skipDepth = qMax(0, b.skipDepth - 1);
        } else {
            ++b.skipDepth;
        }
        return;
    }
    if (b.skipDepth > 0) {
        return;
    }

    if (!closing) {
        if (IsHeadingTag(tag)) {
            b.flushLine();
            b.line.heading = qMin(3, tag.at(1).digitValue());
            b.found = true;
        } else if (tag == QLatin1String("blockquote")) {
            b.flushLine();
            ++b.blockquoteDepth;
            b.line.indent = qMin(8, b.line.indent + 1);
            b.found = true;
        } else if (tag == QLatin1String("ul") || tag == QLatin1String("ol")) {
            b.listStack.push_back(HtmlBuilder::ListLevel{tag});
            b.found = true;
        } else if (tag == QLatin1String("li")) {
            b.flushLine();
            const int listLevel = qMax(0, b.listStack.size() - 1);
            const QString lt = AttrValue(attrs, QStringLiteral("listtype"));
            const QString lv = AttrValue(attrs, QStringLiteral("listvalue"));
            const bool isTodo = lt == QLatin1String("todo")
                                || lv == QLatin1String("checked")
                                || lv == QLatin1String("unchecked");
            if (isTodo) {
                b.line.kind = QStringLiteral("todo");
                b.line.done = (lv == QLatin1String("checked"));
            } else if (lt == QLatin1String("ordered")
                       || (!b.listStack.isEmpty()
                           && b.listStack.last().tag == QLatin1String("ol"))) {
                b.line.kind = QStringLiteral("ordered");
            } else {
                b.line.kind = QStringLiteral("bullet");
            }
            int indent = qMax(listLevel, b.blockquoteDepth);
            bool ok = false;
            const int explicitLevel = AttrValue(attrs, QStringLiteral("listlevel")).toInt(&ok);
            if (ok && explicitLevel > 0) {
                indent = qMax(indent, explicitLevel);
            }
            b.line.indent = qMin(8, indent);
            b.found = true;
        } else if (tag == QLatin1String("hr")) {
            b.emitDivider();
            b.found = true;
        } else if (tag == QLatin1String("br")) {
            b.flushLine(true);
        } else if (tag == QLatin1String("pre")) {
            b.flushLine();
            ++b.preDepth;
            b.line.indent = qMax(b.line.indent, 1);
            b.found = true;
        } else if (tag == QLatin1String("p") || tag == QLatin1String("div")
                   || tag == QLatin1String("table") || tag == QLatin1String("tr")
                   || tag == QLatin1String("section") || tag == QLatin1String("article")
                   || tag == QLatin1String("header") || tag == QLatin1String("footer")) {
            b.flushLine();
        } else if (tag == QLatin1String("strong") || tag == QLatin1String("b")) {
            Flags f = b.active;
            f.bold = true;
            b.pushInline(tag, f);
            b.found = true;
        } else if (tag == QLatin1String("s") || tag == QLatin1String("del")
                   || tag == QLatin1String("strike")) {
            Flags f = b.active;
            f.strike = true;
            b.pushInline(tag, f);
            b.found = true;
        } else if (tag == QLatin1String("span") || tag == QLatin1String("font")
                   || tag == QLatin1String("a") || tag == QLatin1String("code")) {
            Flags f = b.active;
            ApplyCssStyle(AttrValue(attrs, QStringLiteral("style")), f);
            const QString col = AttrValue(attrs, QStringLiteral("color"));
            if (!col.isEmpty()) {
                const QColor c(col);
                if (c.isValid()) {
                    f.color = c.name(QColor::HexRgb);
                }
            }
            if (f != b.active) {
                b.found = true;
            }
            b.pushInline(tag, f);
        }
        return;
    }

    if (IsHeadingTag(tag) || tag == QLatin1String("p") || tag == QLatin1String("div")
            || tag == QLatin1String("li") || tag == QLatin1String("tr")
            || tag == QLatin1String("blockquote")) {
        b.flushLine();
    }
    if (tag == QLatin1String("blockquote")) {
        b.blockquoteDepth = qMax(0, b.blockquoteDepth - 1);
    } else if (tag == QLatin1String("ul") || tag == QLatin1String("ol")) {
        if (!b.listStack.isEmpty()) {
            b.listStack.removeLast();
        }
    } else if (tag == QLatin1String("pre")) {
        b.preDepth = qMax(0, b.preDepth - 1);
    } else {
        b.popInline(tag);
    }
}

void ProcessHtml(HtmlBuilder &b, const QString &html)
{
    int i = 0;
    const int n = html.size();
    while (i < n) {
        const int lt = html.indexOf(QLatin1Char('<'), i);
        if (lt < 0) {
            if (b.skipDepth == 0) {
                AppendHtmlText(b, html.mid(i));
            }
            break;
        }
        if (lt > i && b.skipDepth == 0) {
            AppendHtmlText(b, html.mid(i, lt - i));
        }
        int gt = lt + 1;
        bool inQuote = false;
        QChar quote;
        while (gt < n) {
            const QChar c = html.at(gt);
            if (inQuote) {
                if (c == quote) {
                    inQuote = false;
                }
            } else if (c == QLatin1Char('"') || c == QLatin1Char('\'')) {
                inQuote = true;
                quote = c;
            } else if (c == QLatin1Char('>')) {
                break;
            }
            ++gt;
        }
        if (gt >= n) {
            break;
        }
        QString tagPart = html.mid(lt + 1, gt - lt - 1).trimmed();
        i = gt + 1;
        if (tagPart.startsWith(QLatin1Char('!'))) {
            continue; // 注释 / DOCTYPE
        }
        const bool closing = tagPart.startsWith(QLatin1Char('/'));
        if (closing) {
            tagPart.remove(0, 1);
        }
        int nameEnd = 0;
        while (nameEnd < tagPart.size()
               && (tagPart.at(nameEnd).isLetterOrNumber()
                   || tagPart.at(nameEnd) == QLatin1Char('-')
                   || tagPart.at(nameEnd) == QLatin1Char(':'))) {
            ++nameEnd;
        }
        const QString tag = tagPart.left(nameEnd).toLower();
        const QString attrs = tagPart.mid(nameEnd);
        if (tag.isEmpty()) {
            continue;
        }
        HandleHtmlTag(b, tag, attrs, closing || attrs.trimmed().endsWith(QLatin1Char('/')));
    }
}

} // namespace

MarkdownPaste::MarkdownPaste(QObject *parent)
    : QObject(parent)
{}

QVariantMap MarkdownPaste::clipboardMarkdown() const
{
    const QClipboard *clipboard = QGuiApplication::clipboard();
    if (!clipboard) {
        return {};
    }
    // 优先读取 HTML 富文本（WPS 笔记 / 网页 / 钉钉等复制时结构只在 text/html 里）
    const QMimeData *mime = clipboard->mimeData(QClipboard::Clipboard);
    if (mime && mime->hasHtml()) {
        const QVariantMap htmlResult = parseHtml(mime->html());
        if (htmlResult.value(QStringLiteral("ok")).toBool()) {
            return htmlResult;
        }
    }
    return parse(clipboard->text(QClipboard::Clipboard));
}

QVariantMap MarkdownPaste::parse(const QString &text) const
{
    QVariantMap result;
    if (text.isEmpty()) {
        return result;
    }

    static const QRegularExpression kDivider(
        QStringLiteral("^\\s*([-*_])\\s*(\\1\\s*){2,}$"));
    static const QRegularExpression kTask(
        QStringLiteral("^\\s*(?:[-*+]\\s+)?\\[([ xX])\\]\\s+(.*)$"));
    static const QRegularExpression kBullet(
        QStringLiteral("^\\s*(?:[-*+]|[\\x{2022}\\x{25CF}\\x{25AA}\\x{25E6}\\x{00B7}])\\s+(.*)$"));
    static const QRegularExpression kOrdered(
        QStringLiteral("^\\s*(?:\\d+[.)]\\s+|\\d+[、．]\\s*)(.*)$"));
    static const QRegularExpression kHeading(
        QStringLiteral("^\\s*(#{1,6})\\s+(.*?)\\s*#*\\s*$"));

    QString outText;
    QVector<Flags> allFlags;
    QVariantList lines;
    bool found = false;
    bool inCodeBlock = false;

    bool hasEmittedLine = false;
    QStringList rawLines = text.split(QLatin1Char('\n'));
    for (QString &raw : rawLines) {
        if (raw.endsWith(QLatin1Char('\r'))) {
            raw.chop(1);
        }
    }
    for (const QString &raw : rawLines) {
        if (inCodeBlock) {
            if (IsFence(raw)) {
                inCodeBlock = false;
                found = true;
                continue;
            }
            if (hasEmittedLine) {
                outText.append(QLatin1Char('\n'));
                allFlags.push_back(Flags{});
            }
            outText.append(raw);
            allFlags.append(QVector<Flags>(raw.size(), Flags{}));
            lines.push_back(LineStyle{QStringLiteral("text"), false, 0, 1}.toMap());
            hasEmittedLine = true;
            continue;
        }

        if (IsFence(raw)) {
            inCodeBlock = true;
            found = true;
            continue;
        }

        QString body = raw;
        LineStyle style;
        if (kDivider.match(body).hasMatch()) {
            found = true;
            if (hasEmittedLine) {
                outText.append(QLatin1Char('\n'));
                allFlags.push_back(Flags{});
            }
            // 分割线是空行标记，不产出可见正文但需要占一行
            lines.push_back(LineStyle{QStringLiteral("divider"), false, 0, 0}.toMap());
            hasEmittedLine = true;
            continue;
        }

        style.indent = LeadingIndent(body);
        QRegularExpressionMatch m = kTask.match(body);
        if (m.hasMatch()) {
            found = true;
            style.kind = QStringLiteral("todo");
            style.done = (m.captured(1) == QLatin1String("x")
                          || m.captured(1) == QLatin1String("X"));
            body = m.captured(2);
        } else if ((m = kBullet.match(body)).hasMatch()) {
            found = true;
            style.kind = QStringLiteral("bullet");
            body = m.captured(1);
        } else if ((m = kOrdered.match(body)).hasMatch()) {
            found = true;
            style.kind = QStringLiteral("ordered");
            body = m.captured(1);
        } else if ((m = kHeading.match(body)).hasMatch()) {
            found = true;
            style.heading = qMin(3, m.captured(1).size());
            body = m.captured(2);
        } else {
            // 引用行逐层剥离 >，其余保持普通文本
            QString stripped = body.trimmed();
            bool quoted = false;
            while (stripped.startsWith(QLatin1Char('>'))) {
                quoted = true;
                stripped.remove(0, 1);
                while (stripped.startsWith(QLatin1Char(' '))) {
                    stripped.remove(0, 1);
                }
            }
            if (quoted) {
                found = true;
                style.indent = qMin(8, style.indent + 1);
                body = stripped;
            }
        }

        QString inlineOut;
        QVector<Flags> inlineFlags;
        if (ParseInline(body, inlineOut, inlineFlags)) {
            found = true;
        }
        if (hasEmittedLine) {
            outText.append(QLatin1Char('\n'));
            allFlags.push_back(Flags{});
        }
        outText.append(inlineOut);
        allFlags.append(inlineFlags);
        lines.push_back(style.toMap());
        hasEmittedLine = true;
    }

    if (!found || lines.isEmpty()) {
        return result;
    }

    result.insert(QStringLiteral("ok"), true);
    result.insert(QStringLiteral("text"), outText);
    result.insert(QStringLiteral("lines"), lines);
    result.insert(QStringLiteral("spans"), BuildSpans(allFlags));
    return result;
}

QVariantMap MarkdownPaste::parseHtml(const QString &html) const
{
    QVariantMap result;
    if (html.isEmpty()) {
        return result;
    }
    QString fragment = html;
    const int sf = fragment.indexOf(QStringLiteral("<!--StartFragment-->"));
    const int ef = fragment.indexOf(QStringLiteral("<!--EndFragment-->"));
    if (sf >= 0 && ef > sf) {
        fragment = fragment.mid(sf + 20, ef - sf - 20);
    } else if (fragment.contains(QStringLiteral("StartFragment:"))) {
        const int pos = fragment.indexOf(QLatin1Char('<'));
        if (pos > 0) {
            fragment = fragment.mid(pos);
        }
    }

    HtmlBuilder b;
    ProcessHtml(b, fragment);
    b.flushLine();
    if (!b.found || b.lines.isEmpty()) {
        return result;
    }

    result.insert(QStringLiteral("ok"), true);
    result.insert(QStringLiteral("text"), b.outText);
    result.insert(QStringLiteral("lines"), b.lines);
    result.insert(QStringLiteral("spans"), BuildSpans(b.allFlags));
    return result;
}
