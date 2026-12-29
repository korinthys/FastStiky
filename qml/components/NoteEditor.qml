import QtQuick
import QtQuick.Controls
import FastStiky 1.0

// 单个连续 TextArea（纯正文）+ 行首标记覆盖层 + 逐行样式高亮：
// 退格/Delete/Ctrl+A/选区/输入法/光标全部由 Qt 原生处理；
// 正文只存纯文本，行类型与字符样式存 styles；
// 行样式（标题、字色、背景色）由 QSyntaxHighlighter 施加，不污染纯文本；
// 撤销重做由编辑器级快照栈统一接管。
Rectangle {
    id: root
    color: root.background
    property color background: th.editorBg
    property int contentLeftMargin: 10
    property int contentRightMargin: 10
    property int contentTopMargin: 10
    property int contentBottomMargin: 10
    property int activeId: -1
    property string searchQuery: ""
    property int fontSize: 14 + appFonts.fontSizeDelta
    property color textColor: "#FFFFFF"
    property color faintColor: th.faint
    property color scrollColor: th.faint
    property int markerWidth: 28
    property int basePad: 2
    property int indentStep: 20
    property int maxIndent: 8
    // 有序/无序列表最多三级（0/1/2），Tab 只在这三级内切换符号样式
    property int maxListLevel: 2
    property int imageMaxWidth: Math.max(180, Math.min(520, flick.width - 20))
    property int selectedImagePos: -1
    property rect selectedImageRect: Qt.rect(0, 0, 0, 0)
    property var resizeState: null
    readonly property bool focused: edit.activeFocus

    property bool loading: false
    property bool mutating: false
    property bool applyingSnapshot: false
    // 本视图在 NoteSession 中的编号；同一便签只有一个激活视图可写，其余为实时只读投影
    property int viewId: -1
    property bool isActive: false
    property var undoStack: []
    property var redoStack: []
    property var lastTextLines: []
    property string lastText: ""
    property string lastSeenText: ""
    property var lastKinds: []
    property var spans: []
    property var lastSpans: []
    property var lastImages: []
    property int lastPos: 0
    property int lastCommitTime: 0
    property bool lastCommitStructural: false

    Theme { id: th }

    // 工具栏四键快捷键（主窗口与贴片窗口各自按所在窗口生效）
    // 1 = Aa 样式面板，2 = 复选框，3 = 无序列表，4 = 有序列表
    signal toolShortcut(int index)
    Shortcut { sequence: "Alt+1"; context: Qt.WindowShortcut; onActivated: root.toolShortcut(1) }
    Shortcut { sequence: "Alt+2"; context: Qt.WindowShortcut; onActivated: root.toolShortcut(2) }
    Shortcut { sequence: "Alt+3"; context: Qt.WindowShortcut; onActivated: root.toolShortcut(3) }
    Shortcut { sequence: "Alt+4"; context: Qt.WindowShortcut; onActivated: root.toolShortcut(4) }

    // 派生视图：每行一个条目，记录 kind / done / heading / textColor / bgColor / 位置，不持有正文
    ListModel { id: lineModel }

    NoteLineHighlighter { id: highlighter }
    NoteImageHelper {
        id: imageHelper
        textDocument: edit.textDocument
    }
    MarkdownPaste { id: mdPaste }

    function defaultLineStyle() {
        return { kind: "text", done: false, heading: 0, indent: 0,
                 textColor: "", bgColor: "" }
    }

    function maxIndentOf(k) {
        const isList = k && (k.kind === "bullet" || k.kind === "ordered")
        return isList ? root.maxListLevel : root.maxIndent
    }

    function clampIndent(k) {
        return Math.min(root.maxIndentOf(k), Math.max(0, Number(k && k.indent) || 0))
    }

    // 有序列表各层级用不同编号样式：1. / a. / i.，并按层级独立计数
    function orderedLabel(n, level) {
        if (level <= 0) {
            return String(n) + "."
        }
        if (level === 1) {
            let s = "", v = n
            while (v > 0) {
                v -= 1
                s = String.fromCharCode(97 + (v % 26)) + s
                v = Math.floor(v / 26)
            }
            return s + "."
        }
        const roman = [[1000, "m"], [900, "cm"], [500, "d"], [400, "cd"],
                       [100, "c"], [90, "xc"], [50, "l"], [40, "xl"],
                       [10, "x"], [9, "ix"], [5, "v"], [4, "iv"], [1, "i"]]
        let s = "", v = Math.min(n, 3999)
        for (const pair of roman) {
            while (v >= pair[0]) {
                s += pair[1]
                v -= pair[0]
            }
        }
        return s + "."
    }

    function orderLabelsOf(kinds) {
        const out = []
        const counters = []
        for (let lv = 0; lv <= root.maxListLevel; ++lv) {
            counters.push(0)
        }
        for (let i = 0; i < kinds.length; ++i) {
            const k = kinds[i] || root.defaultLineStyle()
            const lv = Math.min(root.maxListLevel, Math.max(0, Number(k.indent) || 0))
            if (k.kind === "ordered" && !k.heading) {
                counters[lv] += 1
                for (let j = lv + 1; j < counters.length; ++j) {
                    counters[j] = 0
                }
                out.push(orderedLabel(counters[lv], lv))
            } else {
                for (let j = lv; j < counters.length; ++j) {
                    counters[j] = 0
                }
                out.push("")
            }
        }
        return out
    }

    Connections {
        target: noteModel
        function onSearchChanged() {
            root.searchQuery = noteModel.searchText.trim()
        }
    }

    Connections {
        target: appFonts
        function onFontFamilyChanged() {
            highlighter.refreshFont(edit.font)
        }
    }

    // 唯一权威源 NoteSession 推送：激活权或只读内容在本事件内同步到位，无数据库往返
    Connections {
        target: noteSession
        function onSyncView(vid, content, styles, active, applyContent) {
            if (vid !== root.viewId) {
                return
            }
            root.isActive = active
            if (applyContent) {
                root.applyRemoteSnapshot(content, styles)
            }
        }
    }

    Component.onDestruction: {
        if (root.viewId >= 0) {
            noteSession.unregisterView(root.viewId)
        }
    }

    onFontSizeChanged: {
        Qt.callLater(refreshHighlight)
        Qt.callLater(refreshMarkerPositions)
    }
    onTextColorChanged: Qt.callLater(refreshHighlight)
    onBasePadChanged: Qt.callLater(refreshHighlight)
    onMarkerWidthChanged: Qt.callLater(refreshHighlight)
    onIndentStepChanged: Qt.callLater(refreshHighlight)
    onSearchQueryChanged: Qt.callLater(refreshHighlight)

    Component.onCompleted: {
        root.searchQuery = noteModel.searchText.trim()
        highlighter.textDocument = edit.textDocument
        refreshHighlight()
    }

    function becomeActive() {
        if (root.viewId >= 0 && !root.isActive) {
            noteSession.activateView(root.viewId)
        }
    }

    // 每次改动立即同步到 NoteSession（其他视图同事件内刷新）；落盘由 NoteSession 单独延迟执行
    function scheduleSave() {
        if (loading || root.activeId <= 0 || root.viewId < 0) {
            return
        }
        becomeActive()
        noteSession.publish(root.viewId, serialize(), serializeStyles())
    }

    function flushSave() {
        noteSession.flushNote(root.activeId)
    }

    function focusEditor() {
        edit.forceActiveFocus()
    }

    function loadNote(id) {
        noteSession.flushNote(root.activeId)
        root.activeId = id
        if (root.viewId >= 0) {
            noteSession.attachView(root.viewId, id)
        } else {
            root.viewId = noteSession.registerView(root, id)
        }
        flick.contentY = 0
        const snap = noteSession.viewSnapshot(root.viewId)
        root.isActive = Boolean(snap.active)
        root.applyRemoteSnapshot(snap.content ? snap.content : "", snap.styles ? snap.styles : "")
    }

    function applyRemoteSnapshot(src, stylesJson) {
        loading = true
        const caret = Math.min(edit.cursorPosition, String(src).length)
        deserialize(src, stylesJson)
        root.lastSeenText = edit.text
        edit.cursorPosition = Math.min(caret, edit.text.length)
        loading = false
        resetHistory()
        flick.contentY = Math.min(flick.contentY, Math.max(0, flick.contentHeight - flick.height))
    }

    // ---------- 序列化：正文只存纯富文本，行类型/颜色/字符样式存 styles JSON ----------
    function deserialize(src, stylesJson) {
        const lines = String(src).split("\n")
        let savedLines = []
        let savedSpans = []
        try {
            const parsed = JSON.parse(stylesJson || "")
            savedLines = Array.isArray(parsed.lines) ? parsed.lines : []
            savedSpans = Array.isArray(parsed.spans) ? parsed.spans : []
        } catch (e) {
            savedLines = []
            savedSpans = []
        }
        const kinds = []
        for (let i = 0; i < lines.length; ++i) {
            const c = savedLines[i] || {}
            kinds.push({
                kind: c.k || "text", done: !!c.d, heading: Number(c.h) || 0,
                indent: Math.min(root.maxIndent, Math.max(0, Number(c.i) || 0)),
                textColor: c.c || "", bgColor: c.b || ""
            })
        }
        root.selectedImagePos = -1
        edit.text = imageHelper.decodeText(lines.join("\n"))
        applyKinds(kinds)
        root.spans = normalizeSpans(savedSpans, edit.text.length)
        imageHelper.applyPendingImages(root.imageMaxWidth)
        refreshHighlight()
    }

    function serialize() {
        return imageHelper.encodeText(edit.text)
    }

    function serializeStyles() {
        const arr = []
        for (let i = 0; i < lineModel.count; ++i) {
            const ln = lineModel.get(i)
            arr.push({ c: ln.textColor || "", b: ln.bgColor || "",
                       i: ln.indent || 0,
                       k: ln.kind || "text",
                       d: ln.kind === "todo" && !!ln.done,
                       h: ln.heading || 0 })
        }
        const spans = normalizeSpans(root.spans, edit.text.length)
        root.spans = spans
        return JSON.stringify({ lines: arr, spans: spans })
    }

    // ---------- 字符级样式区间（绝对纯文本坐标，[s, e)；c=字色 b=底色 w=加粗 x=删除线） ----------
    function copySpans(list) {
        const out = []
        for (const sp of (list || [])) {
            out.push({ s: sp.s, e: sp.e, c: sp.c || "", b: sp.b || "",
                       w: !!sp.w, x: !!sp.x })
        }
        return out
    }

    function sameSpans(a, b) {
        if (a.length !== b.length) {
            return false
        }
        for (let i = 0; i < a.length; ++i) {
            if (a[i].s !== b[i].s || a[i].e !== b[i].e
                    || (a[i].c || "") !== (b[i].c || "")
                    || (a[i].b || "") !== (b[i].b || "")
                    || !!a[i].w !== !!b[i].w || !!a[i].x !== !!b[i].x) {
                return false
            }
        }
        return true
    }

    // 合并相邻/重叠且样式完全一致的区间，裁掉空区间与越界部分
    function mergeSpans(list, maxLen) {
        const clean = []
        for (const sp of (list || [])) {
            const s = Math.max(0, Number(sp.s) || 0)
            const e = Math.min(maxLen, Number(sp.e) || 0)
            const c = sp.c || "", b = sp.b || "", w = !!sp.w, x = !!sp.x
            if (e > s && (c !== "" || b !== "" || w || x)) {
                clean.push({ s: s, e: e, c: c, b: b, w: w, x: x })
            }
        }
        clean.sort(function(x, y) { return x.s - y.s || x.e - y.e })
        const out = []
        for (const sp of clean) {
            const last = out.length > 0 ? out[out.length - 1] : null
            if (last && sp.s <= last.e && last.c === sp.c && last.b === sp.b
                    && last.w === sp.w && last.x === sp.x) {
                last.e = Math.max(last.e, sp.e)
            } else {
                out.push(sp)
            }
        }
        return out
    }

    function normalizeSpans(list, maxLen) {
        return mergeSpans(list, maxLen)
    }

    function splitSpansAt(list, cuts) {
        let out = copySpans(list)
        for (const cut of cuts) {
            const next = []
            for (const sp of out) {
                if (cut > sp.s && cut < sp.e) {
                    next.push({ s: sp.s, e: cut, c: sp.c, b: sp.b, w: sp.w, x: sp.x })
                    next.push({ s: cut, e: sp.e, c: sp.c, b: sp.b, w: sp.w, x: sp.x })
                } else {
                    next.push(sp)
                }
            }
            out = next
        }
        return out
    }

    // 文本编辑（oldText -> newText）后按公共前后缀平移/裁剪字符颜色区间
    function transformSpans(list, oldText, newText) {
        if (!list || list.length === 0) {
            return []
        }
        if (oldText === newText) {
            return copySpans(list)
        }
        let p = 0
        const minLen = Math.min(oldText.length, newText.length)
        while (p < minLen && oldText.charAt(p) === newText.charAt(p)) {
            ++p
        }
        let s = 0
        while (s < minLen - p
               && oldText.charAt(oldText.length - 1 - s) === newText.charAt(newText.length - 1 - s)) {
            ++s
        }
        const oldEnd = oldText.length - s
        const delLen = oldEnd - p
        const insLen = newText.length - p - s
        const delta = newText.length - oldText.length
        const out = []
        for (const sp of list) {
            const a = sp.s, b = sp.e
            const style = { c: sp.c || "", b: sp.b || "", w: !!sp.w, x: !!sp.x }
            if (b <= p) {
                // 完全在编辑点左侧，不动
                out.push(Object.assign({ s: a, e: b }, style))
            } else if (a >= oldEnd && (delLen > 0 || a > p)) {
                // 完全在编辑点右侧，整体平移
                out.push(Object.assign({ s: a + delta, e: b + delta }, style))
            } else if ((a < p && b > oldEnd) || (delLen === 0 && a <= p && b >= p)) {
                // 编辑落在区间内部或紧贴起点：区间随之扩张/收缩
                out.push(Object.assign({ s: a, e: b + delta }, style))
            } else {
                // 部分被删除：保留未删一侧
                const na = a < p ? a : p
                const nb = b > oldEnd ? b + delta : p
                out.push(Object.assign({ s: na, e: nb }, style))
            }
        }
        return mergeSpans(out, newText.length)
    }

    function kindsOf(model) {
        const out = []
        for (let i = 0; i < model.count; ++i) {
            const ln = model.get(i)
            out.push({
                kind: ln.kind, done: ln.done, heading: ln.heading || 0,
                indent: ln.indent || 0,
                textColor: ln.textColor || "", bgColor: ln.bgColor || ""
            })
        }
        return out
    }

    function applyKinds(kinds) {
        lineModel.clear()
        const lines = edit.text.split("\n")
        const labels = orderLabelsOf(kinds)
        let pos = 0
        for (let i = 0; i < lines.length; ++i) {
            const k = kinds.length > i ? kinds[i] : root.defaultLineStyle()
            // 分割线是空行标记：一旦在分割线上输入文字就恢复为普通正文行
            const kind = (k.kind === "divider" && lines[i].length > 0)
                         ? "text" : (k.kind || "text")
            const indent = root.clampIndent({ kind: kind, indent: k.indent })
            lineModel.append({
                kind: kind,
                done: Boolean(k.done),
                heading: k.heading || 0,
                indent: indent,
                textColor: k.textColor || "",
                bgColor: k.bgColor || "",
                startPos: pos,
                lineLength: lines[i].length,
                orderLabel: labels[i] || "",
                lineY: 0,
                lineHeight: 0
            })
            if (i < lines.length - 1) {
                pos += lines[i].length + 1
            }
        }
        lastTextLines = lines
        // 先同步刷新块缩进与高亮，再按新布局定位行标记，避免粘贴瞬间复选框压在正文上
        refreshHighlight()
    }

    function refreshHighlight() {
        const list = []
        for (let i = 0; i < lineModel.count; ++i) {
            const ln = lineModel.get(i)
            list.push({
                heading: ln.heading || 0,
                textColor: ln.textColor || "",
                bgColor: ln.bgColor || "",
                done: ln.kind === "todo" && ln.done,
                indent: ln.indent || 0,
                hasMarker: !ln.heading && ln.kind !== "text" && ln.kind !== "divider"
            })
        }
        const tokens = root.searchQuery === "" ? []
                     : root.searchQuery.split(/\s+/).filter(function(t) { return t.length > 0 })
        highlighter.setLineStyles(list, root.fontSize, root.textColor,
                                  root.basePad, root.markerWidth, root.indentStep,
                                  normalizeSpans(root.spans, edit.text.length), tokens)
        Qt.callLater(refreshMarkerPositions)
    }

    // 原生文本变更（含跨行退格/Delete/Ctrl+A）后，按差异段对齐行类型
    function syncLinesAfterTextChange() {
        const lines = edit.text.split("\n")
        // 全选清空（例如一堆空复选框行）后不保留任何行标记
        if (lines.length === 1 && lines[0] === "") {
            applyKinds([root.defaultLineStyle()])
            return
        }
        const oldLines = lastTextLines
        const oldKinds = kindsOf(lineModel)
        if (oldLines.length === lines.length) {
            applyKinds(oldKinds)
            return
        }
        let p = 0
        while (p < oldLines.length && p < lines.length && oldLines[p] === lines[p]) {
            ++p
        }
        let s = 0
        while (s < oldLines.length - p && s < lines.length - p
               && oldLines[oldLines.length - 1 - s] === lines[lines.length - 1 - s]) {
            ++s
        }
        const newSeg = lines.length - p - s
        const merged = oldKinds.slice(0, p)
        for (let i = 0; i < newSeg; ++i) {
            if (i === 0 && p < oldKinds.length) {
                merged.push(Object.assign({}, oldKinds[p]))
            } else {
                merged.push(root.defaultLineStyle())
            }
        }
        for (let i = oldKinds.length - s; i < oldKinds.length; ++i) {
            merged.push(Object.assign({}, oldKinds[i]))
        }
        applyKinds(merged)
    }

    property int selFrom: -1
    property int selTo: -1
    // Ctrl+A 全选时的完整正文，用于识别全选后的整体替换，避免沿用旧首行复选框
    property string fullSelectedText: ""
    // Ctrl+A 状态下按下 Ctrl+V：只由粘贴引发的正文变更消费，不受中间选区信号影响
    property bool fullReplacePending: false

    function noteFullSelection() {
        if (root.fullReplacePending) {
            return
        }
        if (edit.text.length > 0
                && edit.selectionStart === 0 && edit.selectionEnd === edit.text.length) {
            root.fullSelectedText = edit.text
        } else if (root.fullSelectedText.length > 0 && edit.text === root.fullSelectedText) {
            // 取消全选且正文未变：清除标记，后续局部编辑不会被误判为整体替换
            root.fullSelectedText = ""
        }
    }

    // 选区命中的行区间（闭区间）：与鼠标拖动方向一致，包含拖动起点行；
    // 选区触达文档末尾时包含最后一行，使最后一个复选框也能被选中并删除
    function selectionRowRange() {
        const a = Math.min(edit.selectionStart, edit.selectionEnd)
        const b = Math.max(edit.selectionStart, edit.selectionEnd)
        if (a === b || lineModel.count === 0) {
            return { from: -1, to: -1 }
        }
        const from = lineIndexAtPos(a)
        // QTextCursor::position() 是拖动的移动端：等于 selectionStart 表示自下而上拖动
        const bottomUp = (edit.cursorPosition === a)
        const atDocEnd = (b >= edit.text.length)
        let to = lineIndexAtPos(Math.max(a, b - 1))
        if (bottomUp) {
            to = Math.max(to, lineIndexAtPos(Math.min(b, edit.text.length)))
        }
        if (atDocEnd) {
            to = Math.max(to, lineModel.count - 1)
        }
        return { from: from, to: Math.min(to, lineModel.count - 1) }
    }

    function updateSelectionBands() {
        const r = root.selectionRowRange()
        root.selFrom = r.from
        root.selTo = r.to
    }

    function refreshMarkerPositions() {
        for (let i = 0; i < lineModel.count; ++i) {
            const ln = lineModel.get(i)
            const pos = Math.min(ln.startPos, edit.text.length)
            const r = edit.positionToRectangle(pos)
            lineModel.setProperty(i, "lineY", r.y)
            lineModel.setProperty(i, "lineHeight", r.height)
            const item = markerRepeater.itemAt(i)
            if (item) {
                item.y = Math.round(r.y + r.height / 2 - item.markerHeight / 2)
                // 以正文真实起点反推标记位置：块缩进尚未同步时标记只会左移，不会压到文字
                const hasMarker = ln.kind !== "text" && !ln.heading && ln.kind !== "divider"
                if (hasMarker) {
                    item.markerX = Math.max(0, Math.round(r.x - root.markerWidth))
                }
            }
        }
        root.updateSelectionBands()
    }

    function lineIndexAtPos(p) {
        for (let i = 0; i < lineModel.count; ++i) {
            const ln = lineModel.get(i)
            if (p >= ln.startPos && p <= ln.startPos + ln.lineLength) {
                return i
            }
        }
        return lineModel.count > 0 ? lineModel.count - 1 : -1
    }

    function sameKinds(a, b) {
        if (a.length !== b.length) {
            return false
        }
        for (let i = 0; i < a.length; ++i) {
            if (a[i].kind !== b[i].kind || a[i].done !== b[i].done
                    || a[i].heading !== b[i].heading
                    || (a[i].indent || 0) !== (b[i].indent || 0)
                    || a[i].textColor !== b[i].textColor
                    || a[i].bgColor !== b[i].bgColor) {
                return false
            }
        }
        return true
    }

    // ---------- 编辑器级撤销/重做 ----------
    function resetHistory() {
        undoStack = []
        redoStack = []
        lastText = edit.text
        lastKinds = kindsOf(lineModel)
        lastSpans = copySpans(root.spans)
        lastImages = imageHelper.imageNames()
        lastPos = edit.cursorPosition
        lastCommitTime = 0
        lastCommitStructural = false
    }

    function commitSnapshot(structural) {
        if (applyingSnapshot || loading || mutating) {
            return
        }
        const nowText = edit.text
        const nowKinds = kindsOf(lineModel)
        const nowSpans = copySpans(root.spans)
        if (nowText === lastText && sameKinds(nowKinds, lastKinds)
                && sameSpans(nowSpans, lastSpans)) {
            return
        }
        const t = Date.now()
        const mergeable = !structural && !lastCommitStructural
                && undoStack.length > 0 && (t - lastCommitTime) < 700
        if (!mergeable) {
            undoStack.push({ text: lastText, kinds: lastKinds,
                             spans: lastSpans, images: lastImages, pos: lastPos })
            if (undoStack.length > 100) {
                undoStack.shift()
            }
        }
        redoStack = []
        lastText = nowText
        lastKinds = nowKinds
        lastSpans = nowSpans
        lastImages = imageHelper.imageNames()
        lastPos = edit.cursorPosition
        lastCommitTime = t
        lastCommitStructural = Boolean(structural)
    }

    function clearImageResize() {
        resizeState = null
        flick.interactive = true
    }

    function applySnapshot(snap) {
        applyingSnapshot = true
        clearImageResize()
        root.selectedImagePos = -1
        edit.text = snap.text
        applyKinds(snap.kinds)
        root.spans = normalizeSpans(snap.spans || [], edit.text.length)
        imageHelper.restoreImages(snap.images || [], root.imageMaxWidth)
        edit.cursorPosition = Math.min(Math.max(0, snap.pos), edit.text.length)
        applyingSnapshot = false
        refreshHighlight()
        lastText = snap.text
        lastKinds = kindsOf(lineModel)
        lastSpans = copySpans(root.spans)
        lastImages = imageHelper.imageNames()
        lastPos = edit.cursorPosition
        lastCommitTime = 0
        lastCommitStructural = false
        scheduleSave()
        edit.forceActiveFocus()
    }

    function undo() {
        if (noteModel.showTrash || root.activeId <= 0 || undoStack.length === 0) {
            return
        }
        const snap = undoStack.pop()
        redoStack.push({ text: lastText, kinds: lastKinds,
                         spans: lastSpans, images: lastImages, pos: lastPos })
        applySnapshot(snap)
    }

    function redo() {
        if (noteModel.showTrash || root.activeId <= 0 || redoStack.length === 0) {
            return
        }
        const snap = redoStack.pop()
        undoStack.push({ text: lastText, kinds: lastKinds,
                         spans: lastSpans, images: lastImages, pos: lastPos })
        applySnapshot(snap)
    }

    function mutate(fn, caret) {
        clearImageResize()
        root.selectedImagePos = -1
        const beforeText = edit.text
        mutating = true
        fn()
        mutating = false
        if (edit.text !== beforeText) {
            root.spans = transformSpans(root.spans, beforeText, edit.text)
        }
        refreshHighlight()
        if (caret !== undefined) {
            edit.cursorPosition = Math.min(Math.max(0, caret), edit.text.length)
        }
        commitSnapshot(true)
        scheduleSave()
    }

    // 剪贴板图片：在光标处行内插入 \uFFFC，宽度够时多张图片可并排同一行，超出则自动换行
    function pasteClipboardImage() {
        if (noteModel.showTrash || root.activeId <= 0 || !imageHelper.clipboardHasImage()) {
            return false
        }
        const filename = imageHelper.saveClipboardImage(root.imageMaxWidth)
        if (!filename) {
            return false
        }
        const a = Math.min(edit.selectionStart, edit.selectionEnd)
        const b = Math.max(edit.selectionStart, edit.selectionEnd)
        const raw = edit.text
        const prefix = raw.substring(0, a)
        const suffix = raw.substring(b)
        const newText = prefix + "\uFFFC" + suffix
        const caret = a + 1
        const oldNames = imageHelper.imageNames()
        let oldCount = 0
        for (let i = 0; i < prefix.length; ++i) {
            if (prefix.charAt(i) === "\uFFFC") {
                ++oldCount
            }
        }
        const allNames = oldNames.slice(0, oldCount)
                                  .concat([filename], oldNames.slice(oldCount))
        mutate(function() {
            edit.text = newText
            syncLinesAfterTextChange()
            imageHelper.restoreImages(allNames, root.imageMaxWidth)
        }, caret)
        edit.forceActiveFocus()
        return true
    }

    // 粘贴 Markdown：只在粘贴入口转成原生行/字符样式，持久化仍是纯文本 + styles
    function pasteMarkdown(md) {
        if (noteModel.showTrash || root.activeId <= 0) {
            return
        }
        root.fullSelectedText = ""
        root.fullReplacePending = false
        const a = Math.min(edit.selectionStart, edit.selectionEnd)
        const b = Math.max(edit.selectionStart, edit.selectionEnd)
        const oldText = edit.text
        const oldKinds = kindsOf(lineModel)
        const mdText = md.text
        const mdLines = md.lines
        const mdSpans = normalizeSpans(md.spans, mdText.length)
        const newText = oldText.substring(0, a) + mdText + oldText.substring(b)

        // 行样式：按替换区间前后拼接，半行处与相邻行合并并沿用该行原样式
        const fa = lineIndexAtPos(a)
        const aAtStart = (a === lineModel.get(fa).startPos)
        let newKinds = oldKinds.slice(0, aAtStart ? fa : fa + 1)
        for (let i = (aAtStart ? 0 : 1); i < mdLines.length; ++i) {
            newKinds.push(Object.assign({}, mdLines[i]))
        }
        let suffixFirst = oldKinds.length
        if (b < oldText.length) {
            const lb = lineIndexAtPos(b)
            suffixFirst = (b === lineModel.get(lb).startPos) ? lb : lb + 1
        }
        for (let i = suffixFirst; i < oldKinds.length; ++i) {
            newKinds.push(Object.assign({}, oldKinds[i]))
        }
        const expectedLines = newText.split("\n").length
        while (newKinds.length < expectedLines) {
            newKinds.push(root.defaultLineStyle())
        }
        if (newKinds.length > expectedLines) {
            newKinds = newKinds.slice(0, expectedLines)
        }

        // 字符样式：旧区间按替换点平移/裁剪，再叠加 Markdown 解析出的加粗/删除线
        const delta = mdText.length - (b - a)
        let shifted = []
        for (let i = 0; i < root.spans.length; ++i) {
            const sp = root.spans[i]
            if (sp.e <= a) {
                shifted.push(Object.assign({}, sp))
            } else if (sp.s >= b) {
                shifted.push({ s: sp.s + delta, e: sp.e + delta,
                               c: sp.c, b: sp.b, w: sp.w, x: sp.x })
            } else {
                if (sp.s < a) {
                    shifted.push({ s: sp.s, e: a, c: sp.c, b: sp.b, w: sp.w, x: sp.x })
                }
                if (sp.e > b) {
                    shifted.push({ s: a + mdText.length, e: sp.e + delta,
                                   c: sp.c, b: sp.b, w: sp.w, x: sp.x })
                }
            }
        }
        for (let i = 0; i < mdSpans.length; ++i) {
            const sp = mdSpans[i]
            shifted.push({ s: a + sp.s, e: a + sp.e, c: sp.c || "", b: sp.b || "",
                           w: Boolean(sp.w), x: Boolean(sp.x) })
        }

        clearImageResize()
        root.selectedImagePos = -1
        mutating = true
        edit.text = newText
        applyKinds(newKinds)
        root.spans = normalizeSpans(shifted, newText.length)
        mutating = false
        refreshHighlight()
        edit.cursorPosition = a + mdText.length
        commitSnapshot(true)
        scheduleSave()
        refreshMarkerPositions()
    }

    // ---------- 图片选中与四角拖拽缩放 ----------
    function selectImageAt(x, y) {
        clearImageResize()
        const pos = imageHelper.imagePosAt(x, y)
        if (pos >= 0) {
            root.selectedImagePos = pos
            root.selectedImageRect = imageHelper.imageRectAt(pos)
            edit.forceActiveFocus()
            return true
        }
        root.selectedImagePos = -1
        return false
    }

    function beginImageResize(corner, globalPos) {
        const r = root.selectedImageRect
        // 拖拽期间锁住 Flickable，否则手柄随图片移动、鼠标脱离手柄后会被 Flickable 接管成滚动
        flick.interactive = false
        resizeState = {
            corner: corner,
            startX: globalPos.x,
            startY: globalPos.y,
            w: r.width,
            h: r.height,
            pos: root.selectedImagePos
        }
    }

    function updateImageResize(globalPos) {
        if (!resizeState || resizeState.pos < 0) {
            return
        }
        const sx = (resizeState.corner === "tl" || resizeState.corner === "bl") ? -1 : 1
        const sy = (resizeState.corner === "tl" || resizeState.corner === "tr") ? -1 : 1
        const dx = (globalPos.x - resizeState.startX) * sx
        const dy = (globalPos.y - resizeState.startY) * sy
        const aspect = resizeState.w / Math.max(1, resizeState.h)
        let w = resizeState.w + dx
        let h = resizeState.h + dy
        if (Math.abs(dx) >= Math.abs(dy)) {
            h = w / aspect
        } else {
            w = h * aspect
        }
        w = Math.max(48, Math.min(1000, w))
        h = Math.max(32, Math.min(1000, w / aspect))
        const cy = flick.contentY
        imageHelper.setImageSizeAt(resizeState.pos, w, h)
        root.selectedImageRect = imageHelper.imageRectAt(resizeState.pos)
        if (flick.contentY !== cy) {
            flick.contentY = cy
        }
    }

    function endImageResize() {
        if (!resizeState) {
            return
        }
        clearImageResize()
        commitSnapshot(true)
        scheduleSave()
    }

    // ---------- 行标记与行样式操作（纯改 lineModel，正文与光标不动） ----------
    function toggleTodoAtFocused() {
        toggleLineKind("todo")
    }

    function toggleListAtFocused(kind) {
        toggleLineKind(kind)
    }

    function toggleLineKind(kind) {
        if (noteModel.showTrash || root.activeId <= 0) {
            return
        }
        const li = lineIndexAtPos(edit.cursorPosition)
        if (li < 0) {
            return
        }
        const kinds = kindsOf(lineModel)
        const next = kinds[li].kind === kind ? "text" : kind
        kinds[li] = Object.assign({}, kinds[li], { kind: next, done: false, heading: 0 })
        mutate(function() { applyKinds(kinds) })
        edit.forceActiveFocus()
    }

    function toggleTodoAtLine(li) {
        if (noteModel.showTrash || root.activeId <= 0
                || li < 0 || li >= lineModel.count) {
            return
        }
        const kinds = kindsOf(lineModel)
        if (kinds[li].kind !== "todo") {
            return
        }
        kinds[li] = Object.assign({}, kinds[li], { done: !kinds[li].done })
        mutate(function() { applyKinds(kinds) })
        edit.forceActiveFocus()
    }

    function clearLineMark(li) {
        if (li < 0 || li >= lineModel.count) {
            return
        }
        const kinds = kindsOf(lineModel)
        if (kinds[li].kind === "text" && !kinds[li].heading) {
            return
        }
        kinds[li] = Object.assign({}, kinds[li], { kind: "text", done: false, heading: 0 })
        mutate(function() { applyKinds(kinds) }, edit.cursorPosition)
    }

    function clearNextLineMark(li) {
        if (li < 0 || li + 1 >= lineModel.count) {
            return
        }
        const kinds = kindsOf(lineModel)
        if (kinds[li + 1].kind === "text" && !kinds[li + 1].heading) {
            return
        }
        kinds[li + 1] = Object.assign({}, kinds[li + 1], { kind: "text", done: false, heading: 0 })
        mutate(function() { applyKinds(kinds) }, edit.cursorPosition)
    }

    // 删除当前空行及其换行符，保留下一行行标记，光标落到下一行行首
    function deleteEmptyLine(li) {
        if (li < 0 || li + 1 >= lineModel.count) {
            return
        }
        const ln = lineModel.get(li)
        if (ln.lineLength !== 0) {
            return
        }
        const cut = ln.startPos
        const kinds = kindsOf(lineModel)
        kinds.splice(li, 1)
        mutate(function() {
            edit.text = edit.text.substring(0, cut) + edit.text.substring(cut + 1)
            edit.cursorPosition = cut
            // 增量移除该行，避免 lineModel.clear() 重建全部标记 delegate 造成闪烁
            lineModel.remove(li)
            const lines = edit.text.split("\n")
            const labels = orderLabelsOf(kinds)
            let pos = 0
            for (let i = 0; i < lineModel.count; ++i) {
                lineModel.setProperty(i, "startPos", pos)
                lineModel.setProperty(i, "lineLength", lines[i].length)
                lineModel.setProperty(i, "orderLabel", labels[i] || "")
                if (i < lines.length - 1) {
                    pos += lines[i].length + 1
                }
            }
            lastTextLines = lines
            refreshHighlight()
        }, cut)
        refreshMarkerPositions()
    }

    // 选区删除：整行边界选区按行删除（含拖动起点行与文末最后一行），
    // 部分行选区按真实删除区间保留首行前缀/末行后缀并精确对齐行标记
    function deleteSelection(a, b) {
        if (a >= b || noteModel.showTrash || root.activeId <= 0) {
            return
        }
        const oldText = edit.text
        const N = lineModel.count
        const r = root.selectionRowRange()
        const from = r.from, to = r.to
        if (from < 0 || to < from) {
            return
        }
        const oldKinds = kindsOf(lineModel)
        const fromLn = lineModel.get(from)
        const bLi = b < oldText.length ? lineIndexAtPos(b) : N
        const bAtBoundary = (bLi >= N) || (b === lineModel.get(bLi).startPos)
        let newText, newKinds, caret
        if (a === fromLn.startPos && bAtBoundary) {
            // 整行选区：删除 [from, to] 全部行（连同行分隔符），不留起点行/末行的复选框
            const delStart = from > 0 ? fromLn.startPos - 1 : 0
            const delEnd = to + 1 < N ? lineModel.get(to + 1).startPos - 1 : oldText.length
            newText = oldText.substring(0, delStart) + oldText.substring(delEnd)
            newKinds = oldKinds.filter(function(_, i) { return i < from || i > to })
            caret = delStart
        } else {
            newText = oldText.substring(0, a) + oldText.substring(b)
            const firstKind = (a > fromLn.startPos) ? oldKinds[from]
                            : (bLi < N ? oldKinds[bLi] : root.defaultLineStyle())
            newKinds = oldKinds.slice(0, from)
                    .concat([firstKind], oldKinds.slice(Math.min(N, bLi + 1)))
            caret = a
        }
        if (newKinds.length === 0) {
            newKinds = [root.defaultLineStyle()]
        }
        const finalCaret = Math.min(caret, newText.length)
        mutate(function() {
            edit.text = newText
            applyKinds(newKinds)
            edit.cursorPosition = finalCaret
        }, finalCaret)
        refreshMarkerPositions()
    }

    // 退格在空标记行行首：连同前一行换行一起删掉，一次退格消去一个空复选框
    function deleteEmptyLineBefore(li) {
        if (li <= 0 || li >= lineModel.count) {
            return
        }
        const ln = lineModel.get(li)
        if (ln.lineLength !== 0) {
            return
        }
        const cut = ln.startPos - 1
        const kinds = kindsOf(lineModel)
        kinds.splice(li, 1)
        mutate(function() {
            edit.text = edit.text.substring(0, cut) + edit.text.substring(cut + 1)
            edit.cursorPosition = cut
            lineModel.remove(li)
            const lines = edit.text.split("\n")
            const labels = orderLabelsOf(kinds)
            let pos = 0
            for (let i = 0; i < lineModel.count; ++i) {
                lineModel.setProperty(i, "startPos", pos)
                lineModel.setProperty(i, "lineLength", lines[i].length)
                lineModel.setProperty(i, "orderLabel", labels[i] || "")
                if (i < lines.length - 1) {
                    pos += lines[i].length + 1
                }
            }
            lastTextLines = lines
            refreshHighlight()
        }, cut)
        refreshMarkerPositions()
    }

    // Tab / Shift+Tab：列表行在有限三级内增减层级并切换符号样式，普通行照常增减缩进
    function indentSelection(delta) {
        if (noteModel.showTrash || root.activeId <= 0) {
            return
        }
        const a = Math.min(edit.selectionStart, edit.selectionEnd)
        const b = Math.max(edit.selectionStart, edit.selectionEnd)
        const first = lineIndexAtPos(a)
        const last = b > a ? lineIndexAtPos(Math.max(a, b - 1)) : first
        if (first < 0) {
            return
        }
        const kinds = kindsOf(lineModel)
        let changed = false
        for (let i = first; i <= Math.min(last, kinds.length - 1); ++i) {
            const cur = root.clampIndent(kinds[i])
            const next = Math.min(root.maxIndentOf(kinds[i]), Math.max(0, cur + delta))
            if (next !== cur) {
                kinds[i] = Object.assign({}, kinds[i], { indent: next })
                changed = true
            }
        }
        if (!changed) {
            return
        }
        mutate(function() { applyKinds(kinds) })
        edit.forceActiveFocus()
    }

    function applyStyleToSelection(patch) {
        if (noteModel.showTrash || root.activeId <= 0) {
            return
        }
        const a = Math.min(edit.selectionStart, edit.selectionEnd)
        const b = Math.max(edit.selectionStart, edit.selectionEnd)
        const first = lineIndexAtPos(a)
        const last = b > a ? lineIndexAtPos(Math.max(a, b - 1)) : first
        if (first < 0) {
            return
        }
        const kinds = kindsOf(lineModel)
        for (let i = first; i <= Math.min(last, kinds.length - 1); ++i) {
            kinds[i] = Object.assign({}, kinds[i], patch)
        }
        mutate(function() { applyKinds(kinds) })
        edit.forceActiveFocus()
    }

    function setHeadingAtFocused(level) {
        const li = lineIndexAtPos(Math.min(edit.selectionStart, edit.selectionEnd))
        const next = li >= 0 && lineModel.get(li).heading === level ? 0 : level
        const patch = next > 0 ? { heading: next, kind: "text", done: false } : { heading: 0 }
        applyStyleToSelection(patch)
    }

    // 字符级字色/背景色：只作用于选中的文字片段（可跨行），无选区时不上色
    function applyCharStyleToSelection(patch) {
        if (noteModel.showTrash || root.activeId <= 0) {
            return
        }
        const a = Math.min(edit.selectionStart, edit.selectionEnd)
        const b = Math.max(edit.selectionStart, edit.selectionEnd)
        if (a === b) {
            return
        }
        const isFg = patch.textColor !== undefined
        const val = isFg ? (patch.textColor || "") : (patch.bgColor || "")
        let spans = splitSpansAt(root.spans, [a, b])
        // 保证选区自身成为一个片段；已存在同区间则直接复用，避免重复叠加
        if (!spans.some(function(sp) { return sp.s === a && sp.e === b })) {
            spans.push({ s: a, e: b, c: "", b: "", w: false, x: false })
        }
        spans = spans.map(function(sp) {
            let c = sp.c || "", bg = sp.b || ""
            if (sp.s >= a && sp.e <= b) {
                if (isFg) c = val
                else bg = val
            }
            return { s: sp.s, e: sp.e, c: c, b: bg, w: !!sp.w, x: !!sp.x }
        })
        let kinds = null
        if (val === "") {
            // 选「默认 / 无」时同时清掉被完整覆盖行的行级颜色
            kinds = kindsOf(lineModel)
            for (let i = 0; i < kinds.length; ++i) {
                const ln = lineModel.get(i)
                if (ln.startPos >= a && ln.startPos + ln.lineLength <= b) {
                    if (isFg) kinds[i] = Object.assign({}, kinds[i], { textColor: "" })
                    else kinds[i] = Object.assign({}, kinds[i], { bgColor: "" })
                }
            }
        }
        mutate(function() {
            if (kinds) applyKinds(kinds)
            root.spans = mergeSpans(spans, edit.text.length)
            refreshHighlight()
        })
        edit.forceActiveFocus()
    }

    function setTextColorAtFocused(color) {
        applyCharStyleToSelection({ textColor: color })
    }

    function setBgColorAtFocused(color) {
        applyCharStyleToSelection({ bgColor: color })
    }

    function spanFlagAllSet(spans, a, b, key) {
        let covered = 0
        for (const sp of spans) {
            if (sp.e <= a || sp.s >= b) {
                continue
            }
            if (sp[key]) {
                covered += Math.min(b, sp.e) - Math.max(a, sp.s)
            }
        }
        return covered >= b - a
    }

    // 字符级加粗 / 删除线：有选区则作用于选区，无选区则作用于当前整行文字
    function applyCharStyleToggle(key) {
        if (noteModel.showTrash || root.activeId <= 0 || edit.text.length === 0) {
            return
        }
        let a = Math.min(edit.selectionStart, edit.selectionEnd)
        let b = Math.max(edit.selectionStart, edit.selectionEnd)
        const li = lineIndexAtPos(a)
        if (li < 0) {
            return
        }
        if (a === b) {
            const ln = lineModel.get(li)
            a = ln.startPos
            b = ln.startPos + ln.lineLength
            if (b <= a) {
                return
            }
        }
        const base = normalizeSpans(root.spans, edit.text.length)
        const turnOn = !spanFlagAllSet(base, a, b, key)
        let spans = splitSpansAt(base, [a, b])
        if (!spans.some(function(sp) { return sp.s === a && sp.e === b })) {
            spans.push({ s: a, e: b, c: "", b: "", w: false, x: false })
        }
        spans = spans.map(function(sp) {
            if (sp.s >= a && sp.e <= b) {
                const next = Object.assign({}, sp)
                next[key] = turnOn
                return next
            }
            return sp
        })
        mutate(function() {
            root.spans = mergeSpans(spans, edit.text.length)
        })
        edit.forceActiveFocus()
    }

    function toggleBoldAtFocused() { applyCharStyleToggle("w") }
    function toggleStrikeAtFocused() { applyCharStyleToggle("x") }

    // 在当前行下方插入一条分割线（空行 + divider 行标记），并另起一行供继续输入
    function insertDividerAtFocused() {
        if (noteModel.showTrash || root.activeId <= 0) {
            return
        }
        const li = lineIndexAtPos(Math.min(edit.selectionStart, edit.selectionEnd))
        if (li < 0) {
            return
        }
        const ln = lineModel.get(li)
        const cut = ln.startPos + ln.lineLength
        const kinds = kindsOf(lineModel)
        kinds.splice(li + 1, 0,
                     Object.assign(root.defaultLineStyle(), { kind: "divider" }),
                     root.defaultLineStyle())
        mutate(function() {
            edit.text = edit.text.substring(0, cut) + "\n\n" + edit.text.substring(cut)
            applyKinds(kinds)
        }, cut + 2)
        edit.forceActiveFocus()
    }

    function currentCharStyle() {
        let a = Math.min(edit.selectionStart, edit.selectionEnd)
        let b = Math.max(edit.selectionStart, edit.selectionEnd)
        if (a === b) {
            const li = lineIndexAtPos(a)
            if (li < 0) {
                return { bold: false, strike: false }
            }
            const ln = lineModel.get(li)
            a = ln.startPos
            b = ln.startPos + ln.lineLength
            if (b <= a) {
                return { bold: false, strike: false }
            }
        }
        const spans = normalizeSpans(root.spans, edit.text.length)
        return { bold: spanFlagAllSet(spans, a, b, "w"),
                 strike: spanFlagAllSet(spans, a, b, "x") }
    }

    function currentLineStyle() {
        const li = lineIndexAtPos(Math.min(edit.selectionStart, edit.selectionEnd))
        if (li < 0) {
            return { heading: 0, textColor: "", bgColor: "", bold: false, strike: false }
        }
        const ln = lineModel.get(li)
        const cur = currentCharStyle()
        return {
            heading: ln.heading || 0,
            textColor: ln.textColor || "",
            bgColor: ln.bgColor || "",
            bold: cur.bold,
            strike: cur.strike
        }
    }

    // 回车：非空的标记行延续同类型，空标记行退出列表；标题行回车回正文
    function breakLine() {
        const caret = edit.cursorPosition
        const li = lineIndexAtPos(caret)
        if (li < 0) {
            return
        }
        const ln = lineModel.get(li)
        const lineEnd = ln.startPos + ln.lineLength
        const kinds = kindsOf(lineModel)
        let nextKind = Object.assign(root.defaultLineStyle(), { indent: ln.indent || 0 })
        if (ln.kind !== "text") {
            if (caret === lineEnd && caret === ln.startPos) {
                kinds[li] = Object.assign({}, kinds[li], { kind: "text", done: false })
            } else {
                nextKind = Object.assign(root.defaultLineStyle(),
                                         { kind: ln.kind, indent: ln.indent || 0 })
            }
        }
        kinds.splice(li + 1, 0, nextKind)
        mutate(function() {
            edit.text = edit.text.substring(0, caret) + "\n" + edit.text.substring(caret)
            applyKinds(kinds)
        }, caret + 1)
    }

    Item {
        id: contentArea
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.leftMargin: root.contentLeftMargin
        anchors.rightMargin: root.contentRightMargin
        anchors.topMargin: root.contentTopMargin
        anchors.bottomMargin: root.contentBottomMargin
        visible: root.activeId > 0

        Flickable {
            id: flick
            anchors.fill: parent
            contentWidth: width
            contentHeight: editorColumn.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 1800

            Item {
                id: editorColumn
                width: flick.width
                height: Math.max(flick.height, edit.contentHeight + 12)

                // 仅空行/空复选框行没有可见字符，用行背景显式标出鼠标或全选命中的行；
                // 含文字的行交给 TextEdit 原生 selectionColor，避免未选中的段前文字也变蓝
                Repeater {
                    model: lineModel
                    Rectangle {
                        x: 0
                        y: model.lineY || 0
                        width: parent.width
                        height: model.lineHeight || 0
                        radius: 3
                        color: "#3A4C6A"
                        opacity: 0.55
                        visible: model.lineLength === 0
                                 && edit.selectionStart !== edit.selectionEnd
                                 && root.selFrom >= 0
                                 && index >= root.selFrom && index <= root.selTo
                    }
                }

                TextEdit {
                    id: edit
                    anchors.fill: parent
                    leftPadding: 0
                    rightPadding: 0
                    topPadding: 0
                    bottomPadding: 3
                    color: root.textColor
                    selectionColor: "#3A4C6A"
                    selectedTextColor: "#FFFFFF"
                    font.family: th.mainFont.family
                    font.weight: th.mainFont.weight
                    font.pixelSize: root.fontSize
                    font.hintingPreference: th.mainFont.hintingPreference
                    renderType: TextEdit.NativeRendering
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true
                    readOnly: noteModel.showTrash || !root.isActive

                    onActiveFocusChanged: {
                        if (activeFocus) {
                            root.becomeActive()
                        }
                    }
                    onTextChanged: {
                        // 段格式/高亮刷新也会触发 textChanged，只有正文真变了才处理
                        if (edit.text === root.lastSeenText) {
                            return
                        }
                        const prevText = root.lastSeenText
                        root.lastSeenText = edit.text
                        if (root.loading || root.mutating || root.applyingSnapshot) {
                            root.fullSelectedText = ""
                            root.fullReplacePending = false
                            return
                        }
                        const fullReplace = root.fullReplacePending
                                            || (root.fullSelectedText.length > 0
                                                && prevText === root.fullSelectedText)
                        root.fullSelectedText = ""
                        root.fullReplacePending = false
                        if (fullReplace) {
                            // 全选后整体替换：粘贴的纯文本不继承旧首行的复选框/标题/缩进与字符样式
                            root.spans = []
                            applyKinds(edit.text.split("\n").map(function() {
                                return root.defaultLineStyle()
                            }))
                        } else {
                            root.spans = root.transformSpans(root.spans, prevText, edit.text)
                            root.syncLinesAfterTextChange()
                        }
                        root.commitSnapshot(false)
                        root.scheduleSave()
                    }
                    onContentHeightChanged: root.refreshMarkerPositions()
                    onWidthChanged: Qt.callLater(root.refreshMarkerPositions)
                    onSelectionStartChanged: { root.updateSelectionBands(); root.noteFullSelection() }
                    onSelectionEndChanged: { root.updateSelectionBands(); root.noteFullSelection() }

                    Keys.onPressed: function(event) {
                        // 有选区时的 Delete / Backspace：按删除区间精确对齐行标记，方向无关
                        // 允许小键盘 KeypadModifier，仅排除 Ctrl/Alt/Shift 组合键
                        if ((event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)) === 0
                                && (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace)
                                && edit.selectionStart !== edit.selectionEnd) {
                            event.accepted = true
                            root.deleteSelection(Math.min(edit.selectionStart, edit.selectionEnd),
                                                 Math.max(edit.selectionStart, edit.selectionEnd))
                            return
                        }
                        if (event.modifiers & Qt.ControlModifier) {
                            if (event.key === Qt.Key_A) {
                                root.fullSelectedText = edit.text
                                root.fullReplacePending = false
                            }
                            if (event.key === Qt.Key_V) {
                                if (root.pasteClipboardImage()) {
                                    event.accepted = true
                                    return
                                }
                                const md = mdPaste.clipboardMarkdown()
                                if (md.ok) {
                                    event.accepted = true
                                    root.pasteMarkdown(md)
                                    return
                                }
                                // 全选后粘贴纯文本：整篇替换，不继承旧首行复选框
                                root.fullReplacePending = (edit.text.length > 0
                                                           && edit.selectionStart === 0
                                                           && edit.selectionEnd === edit.text.length)
                            }
                            if (event.key === Qt.Key_Z) {
                                event.accepted = true
                                if (event.modifiers & Qt.ShiftModifier) {
                                    root.redo()
                                } else {
                                    root.undo()
                                }
                                return
                            }
                            if (event.key === Qt.Key_Y) {
                                event.accepted = true
                                root.redo()
                                return
                            }
                            if (event.key === Qt.Key_B) {
                                event.accepted = true
                                root.toggleBoldAtFocused()
                                return
                            }
                        }
                        if (event.key === Qt.Key_X && (event.modifiers & Qt.ControlModifier)
                                && (event.modifiers & Qt.ShiftModifier)) {
                            event.accepted = true
                            root.toggleStrikeAtFocused()
                            return
                        }
                        if ((event.key === Qt.Key_Minus || event.key === Qt.Key_Underscore)
                                && (event.modifiers & Qt.ControlModifier)
                                && (event.modifiers & Qt.ShiftModifier)) {
                            event.accepted = true
                            root.insertDividerAtFocused()
                            return
                        }
                        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                            event.accepted = true
                            root.indentSelection(event.key === Qt.Key_Backtab ? -1 : 1)
                            return
                        }
                        if (event.key === Qt.Key_Backspace
                                && edit.selectionStart === edit.selectionEnd) {
                            const li = root.lineIndexAtPos(edit.cursorPosition)
                            if (li >= 0 && edit.cursorPosition === lineModel.get(li).startPos) {
                                const ln = lineModel.get(li)
                                // 空标记行整行删除（含复选框），从上往下、从下往上都能一次消去
                                if (ln.lineLength === 0
                                        && (ln.kind !== "text" || ln.heading > 0)) {
                                    event.accepted = true
                                    if (li > 0) {
                                        root.deleteEmptyLineBefore(li)
                                    } else if (lineModel.count > 1) {
                                        root.deleteEmptyLine(0)
                                    } else {
                                        root.clearLineMark(0)
                                    }
                                    return
                                }
                                if ((ln.indent || 0) > 0) {
                                    event.accepted = true
                                    root.indentSelection(-1)
                                    return
                                }
                                if (ln.kind !== "text" || ln.heading > 0) {
                                    event.accepted = true
                                    root.clearLineMark(li)
                                    return
                                }
                            }
                        }
                        if (event.key === Qt.Key_Delete
                                && edit.selectionStart === edit.selectionEnd) {
                            const li = root.lineIndexAtPos(edit.cursorPosition)
                            if (li >= 0) {
                                const ln = lineModel.get(li)
                                if (edit.cursorPosition === ln.startPos + ln.lineLength) {
                                    // 光标在标记行（含复选框）：脱掉本行标记；空行顺带删行
                                    if (ln.kind !== "text" || ln.heading > 0) {
                                        event.accepted = true
                                        if (ln.lineLength === 0 && li + 1 < lineModel.count) {
                                            root.deleteEmptyLine(li)
                                        } else {
                                            root.clearLineMark(li)
                                        }
                                        return
                                    }
                                    // 普通行行尾 Delete：脱掉下一行标记/标题（保留原有行为）
                                    if (li + 1 < lineModel.count
                                            && (lineModel.get(li + 1).kind !== "text"
                                                || lineModel.get(li + 1).heading > 0)) {
                                        event.accepted = true
                                        root.clearNextLineMark(li)
                                        return
                                    }
                                }
                            }
                        }
                        event.accepted = false
                    }
                    Keys.onReturnPressed: function(event) {
                        event.accepted = true
                        root.breakLine()
                    }
                    Keys.onEnterPressed: function(event) {
                        event.accepted = true
                        root.breakLine()
                    }
                    Component.onCompleted: {
                        root.refreshMarkerPositions()
                        Qt.callLater(root.refreshMarkerPositions)
                    }
                }

                Item {
                    id: markerLayer
                    anchors.fill: parent

                    Repeater {
                        id: markerRepeater
                        model: lineModel
                        delegate: FsLineMarker {}
                    }

                    Repeater {
                        model: lineModel
                        Item {
                            x: 2
                            y: (model.lineY || 0) + (model.lineHeight || 0) / 2
                            width: parent.width - 4
                            height: 1
                            visible: model.kind === "divider"
                            Rectangle {
                                anchors.fill: parent
                                color: "#55555C"
                                opacity: 0.75
                            }
                        }
                    }
                }

                MouseArea {
                    id: imageHitArea
                    anchors.fill: edit
                    z: 1
                    propagateComposedEvents: true
                    onPressed: function(mouse) {
                        root.becomeActive()
                        edit.forceActiveFocus()
                        mouse.accepted = root.selectImageAt(mouse.x, mouse.y)
                    }
                    onWheel: function(wheel) { wheel.accepted = false }
                }

                Rectangle {
                    id: imageFrame
                    visible: root.selectedImagePos >= 0
                    x: root.selectedImageRect.x
                    y: root.selectedImageRect.y
                    width: root.selectedImageRect.width
                    height: root.selectedImageRect.height
                    color: "transparent"
                    border.color: th.primary
                    border.width: 1
                    z: 2

                    component FsCornerHandle: MouseArea {
                        id: hnd
                        property string corner: "br"
                        width: 14
                        height: 14
                        x: (hnd.corner === "tl" || hnd.corner === "bl") ? -7 : parent.width - 7
                        y: (hnd.corner === "tl" || hnd.corner === "tr") ? -7 : parent.height - 7
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: (hnd.corner === "tl" || hnd.corner === "br")
                                     ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
                        Rectangle {
                            anchors.centerIn: parent
                            width: 9
                            height: 9
                            radius: 2
                            color: "#F2F2F5"
                            border.color: th.primary
                            border.width: 1
                        }
                        onPressed: function(mouse) {
                            if (mouse.button !== Qt.LeftButton) {
                                return
                            }
                            mouse.accepted = true
                            root.beginImageResize(hnd.corner, hnd.mapToGlobal(mouse.x, mouse.y))
                        }
                        onPositionChanged: function(mouse) {
                            // 只有按住左键且确实从本角手柄起拖才改尺寸；悬停移动绝不触发
                            if (hnd.pressed && root.resizeState
                                    && root.resizeState.corner === hnd.corner) {
                                root.updateImageResize(hnd.mapToGlobal(mouse.x, mouse.y))
                            }
                        }
                        onReleased: {
                            if (root.resizeState && root.resizeState.corner === hnd.corner) {
                                root.endImageResize()
                            }
                        }
                        onCanceled: root.clearImageResize()
                    }
                    FsCornerHandle { corner: "tl" }
                    FsCornerHandle { corner: "tr" }
                    FsCornerHandle { corner: "bl" }
                    FsCornerHandle { corner: "br" }
                }
            }
        }
    }

    // 贴编辑区最右边缘的滚动条：仅内容超过一页时出现，颜色随主题走
    readonly property bool needsScroll: flick.contentHeight > flick.height + 1

    ScrollBar {
        id: vbar
        anchors.top: parent.top
        anchors.topMargin: 6
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 6
        anchors.right: parent.right
        orientation: Qt.Vertical
        width: 5
        padding: 0
        policy: ScrollBar.AsNeeded
        visible: root.needsScroll
        enabled: root.needsScroll
        size: flick.visibleArea.heightRatio
        minimumSize: 0.08

        Binding {
            target: vbar
            property: "position"
            value: flick.visibleArea.yPosition
            when: !vbar.pressed
        }
        onPositionChanged: {
            if (pressed) {
                flick.contentY = position * Math.max(0, flick.contentHeight - flick.height)
            }
        }
        contentItem: Rectangle {
            implicitWidth: 3
            implicitHeight: 24
            radius: 1.5
            color: root.scrollColor
            opacity: root.needsScroll ? 0.65 : 0.0
        }
        background: Rectangle {
            implicitWidth: 5
            color: "transparent"
        }
    }

    Label {
        anchors.centerIn: parent
        visible: root.activeId <= 0
        text: "选择或新建一个便签"
        color: th.faint
        font.family: th.mainFont.family
        font.pixelSize: 15
    }

    component FsLineMarker: Item {
        id: marker
        property int markerHeight: 18
        property int markerX: root.basePad + (model.indent || 0) * root.indentStep
        property int level: Math.min(root.maxListLevel, Math.max(0, model.indent || 0))
        width: 22
        height: markerHeight
        x: marker.markerX
        y: 0

        Rectangle {
            visible: model.kind === "todo"
            anchors.centerIn: parent
            width: 18
            height: 18
            radius: 4
            color: model.done ? th.primary : "transparent"
            border.color: model.done ? th.primary : root.faintColor
            border.width: 1.4
            Image {
                anchors.centerIn: parent
                width: 12
                height: 12
                source: "qrc:/icons/check.svg"
                visible: model.done
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.becomeActive()
                    root.toggleTodoAtLine(index)
                }
            }
        }

        // 无序列表三级符号：实心圆 / 空心圆 / 方块
        Rectangle {
            visible: model.kind === "bullet" && marker.level === 0
            anchors.centerIn: parent
            width: 6
            height: 6
            radius: 3
            color: root.textColor
        }

        Rectangle {
            visible: model.kind === "bullet" && marker.level === 1
            anchors.centerIn: parent
            width: 7
            height: 7
            radius: 3.5
            color: "transparent"
            border.color: root.textColor
            border.width: 1.3
        }

        Rectangle {
            visible: model.kind === "bullet" && marker.level >= 2
            anchors.centerIn: parent
            width: 6
            height: 6
            radius: 1
            color: root.textColor
        }

        // 有序列表三级编号：1. / a. / i.
        Text {
            visible: model.kind === "ordered"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            text: model.orderLabel
            color: root.textColor
            font.family: th.mainFont.family
            font.weight: th.mainFont.weight
            font.pixelSize: root.fontSize - (marker.level >= 2 ? 1 : 0)
        }
    }
}
