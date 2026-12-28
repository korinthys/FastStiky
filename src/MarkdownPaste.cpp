#include "MarkdownPaste.h"

#include <QClipboard>
#include <QGuiApplication>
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
    bool operator==(const Flags &o) const { return bold == o.bold && strike == o.strike; }
    bool operator!=(const Flags &o) const { return !(*this == o); }
    bool any() const { return bold || strike; }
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
        QStringLiteral("^\\s*[-*+]\\s+\\[([ xX])\\]\\s+(.*)$"));
    static const QRegularExpression kBullet(
        QStringLiteral("^\\s*[-*+]\\s+(.*)$"));
    static const QRegularExpression kOrdered(
        QStringLiteral("^\\s*\\d+[.)]\\s+(.*)$"));
    static const QRegularExpression kHeading(
        QStringLiteral("^\\s*(#{1,6})\\s+(.*?)\\s*#*\\s*$"));

    QString outText;
    QVector<Flags> allFlags;
    QVariantList lines;
    bool found = false;
    bool inCodeBlock = false;

    bool hasEmittedLine = false;
    const QStringList rawLines = text.split(QLatin1Char('\n'));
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

    // 合并连续字符样式区间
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
        sp.insert(QStringLiteral("c"), QString());
        sp.insert(QStringLiteral("b"), QString());
        sp.insert(QStringLiteral("w"), cur.bold);
        sp.insert(QStringLiteral("x"), cur.strike);
        spans.push_back(sp);
        s = e;
    }

    result.insert(QStringLiteral("ok"), true);
    result.insert(QStringLiteral("text"), outText);
    result.insert(QStringLiteral("lines"), lines);
    result.insert(QStringLiteral("spans"), spans);
    return result;
}
