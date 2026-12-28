#pragma once

#include <QObject>
#include <QVariantMap>

// 粘贴入口的格式自适应转换：只在粘贴时把 Markdown 语法或 HTML 富文本转换为
// FastStiky 原生「纯文本 + 行样式 + 字符样式」，不引入 Markdown/HTML 存储或渲染兼容层。
class MarkdownPaste : public QObject
{
    Q_OBJECT
public:
    explicit MarkdownPaste(QObject *parent = nullptr);

    Q_INVOKABLE QVariantMap clipboardMarkdown() const;
    Q_INVOKABLE QVariantMap parse(const QString &text) const;
    Q_INVOKABLE QVariantMap parseHtml(const QString &html) const;
};
