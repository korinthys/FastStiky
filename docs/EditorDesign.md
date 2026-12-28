# FastStiky 编辑器设计契约

> 目标：对标钉钉便签的编辑体验。核心决策：**单个连续 TextArea 承载纯正文 + 行首标记覆盖层 + 逐行样式高亮**。退格、全选、光标、选区、输入法全部交回 Qt 原生；样式走 `QSyntaxHighlighter`，不污染纯文本。后续改动先对照本文。

## 1. 架构与真相源

- **单一编辑控件**：一个 `TextArea` 只承载**纯正文**（不含行前缀）。退格跨行、Delete 跨行、Ctrl+A、方向键/Shift 跨行选区、鼠标拖选、中文输入法、光标移动，全部由 Qt 原生处理。
- **行模型**：`lineModel` 与 `edit.text.split("\n")` 一一对应，每项 `{ kind, done, heading, indent, textColor, bgColor, startPos, lineLength, orderNo }`；不持有正文。`orderNo` 由连续 `ordered` 行派生。
  - `kind`：`text` / `todo` / `bullet` / `ordered`
  - `heading`：`0` 正文、`1/2/3` 一/二/三级标题（与 `kind` 互斥）
  - `indent`：缩进级别 `0..8`，每级 `indentStep = 20px`
  - `textColor` / `bgColor`：空串表示继承默认色 / 无背景
- **行首标记层**：`Repeater` 覆盖层，用 `edit.positionToRectangle(startPos)` 取该逻辑行首个视觉行矩形定 y；标记 x = `basePad + indent * indentStep`，与纯文本行左边缘严格对齐。三类符号同一水平中轴、字号同正文，自动换行与切换字号均跟随。
- **行样式层 + 字符级颜色**：`NoteLineHighlighter`（C++，`QSyntaxHighlighter`）挂到 `edit.textDocument`（底层 `QTextDocument`），按行号施加 `FontPixelSize`、字重、行级前景色/背景色，待办完成后该行变灰并加删除线；随后按 `spans` 的字符边界把该块切成片段，在行级格式基础上覆盖字符级前景/背景色，逐段调用 `setFormat`。同时用 `QTextCursor::setBlockFormat` 设置逐行 `QTextBlockFormat.leftMargin` 控制文字起点。样式只进文档格式，**不进纯文本**。
- **文本缩进**：每行文字起点 `basePad + indent * indentStep + (hasMarker ? markerWidth : 0)`，即**纯文本行与符号顶格对齐、符号行正文跟在符号后**（与钉钉一致）；换行续行同该起点。`edit.leftPadding = 0`。
- **持久化双列**（唯一产生前缀的地方）：
  | 类型 | `content` 写库前缀 | 行首标记 |
  |---|---|---|
  | `text` | 无 | 无 |
  | `heading=1/2/3` | `# ` / `## ` / `### ` | 无（由高亮器放大字号/加粗） |
  | `todo` | `- [ ] ` / `- [x] ` | 16×16 方框 + 勾选 |
  | `bullet` | `- ` | 圆点 |
  | `ordered` | `N. `（连续行自增） | 序号 |
  - `notes.styles` 列存样式 JSON：无字符级颜色时仍为旧数组 `[{"c":"#RRGGBB","b":"","i":0}, ...]`（`i` 为缩进级别，与 `content` 行数一一对应）；存在选区着色时为对象 `{"lines":[...],"spans":[{"s":1,"e":8,"c":"#FF9B9B","b":""},...]}`，`spans` 为绝对纯文本坐标的字符级颜色区间 `[s, e)`，覆盖行级颜色。标题级别由 `content` 前缀派生，避免双真相源。
  - `deserialize(content, styles)`：加载时剥离前缀 → 纯正文进 `edit.text`，行类型与标题进 `lineModel`，行颜色进各行，字符级区间进 `root.spans`；旧库 `styles=''` 或旧数组格式自动兼容。
  - `transformSpans(list, oldText, newText)` 按公共前后缀把区间随编辑平移/扩张/裁剪，`mergeSpans` 合并相邻同色区间；所有正文修改（原生输入、`mutate`、快照恢复）统一经过它，保证编辑后着色不漂移。
  - `serialize()` / `serializeStyles()`：写库时分别生成带前缀正文与颜色 JSON。`TitleOf` / `PreviewOf` 已能剥除标题前缀，列表显示不受影响。
- **防抖写库**：450ms 防抖；切换便签 / 删除 / 贴片关闭 / 主窗口关闭前 `flushSave()` 立即落盘。

## 2. 撤销 / 重做（编辑器级快照栈）

程序改写 `lineModel` 或 `edit.text` 会影响控件内置 undo，因此统一由编辑器级快照栈接管：

- 快照 = `{ text, kinds, spans, pos }`，`kinds` 为变更前每行完整行样式（含 `heading / indent / textColor / bgColor`），`spans` 为变更前字符级颜色区间，`pos` 为变更前光标位置。
- **唯一提交点**：`commitSnapshot(structural)`，由 `onTextChanged`（原生输入，非结构）或 `mutate()`（结构操作）触发。`onTextChanged` 先比对 `lastSeenText` 过滤高亮/段格式刷新引起的伪 `textChanged`，防止重高亮空转导致防抖保存失效。
  - 连续打字合并：非结构、距上次提交 < 700ms、上次亦为输入 → 不压新快照，整段一次撤销。
  - 结构变更（切换标记、勾选、标题、缩进、字色、背景色、回车、退格脱标记、Delete 脱下一行标记）→ 强制切分。
  - `redoStack` 在新提交时清空；栈上限 100；`loadNote()` 清空两栈。
- 快捷键：`Ctrl+Z` 撤销，`Ctrl+Y` / `Ctrl+Shift+Z` 重做；在 `TextArea.Keys.onPressed` 拦截，阻止控件内置栈介入。
- 恢复：`applyingSnapshot` 保护下赋值 `edit.text` 与 `lineModel` 与光标，不产生新历史，直接按 `serialize()` + `serializeStyles()` 落盘。
- `syncLinesAfterTextChange()` 按新旧正文差异段保留原行完整样式；合并行保留前行样式，拆分行由 `breakLine()` 显式指定。

## 3. 编辑操作契约

原则：**标记边界优先于行合并**——先脱本行/下一行标记（含标题），光标留在原行；再按一次才由 Qt 原生跨行合并。

| 场景 | 行为 |
|---|---|
| 行首退格，本行 `indent > 0` | 缩进减一级，符号与正文整体左移，符号不消失；减到 0 后再按进入下行规则 |
| 行首退格，本行 `indent = 0` 且有标记或标题 | 清掉本行标记/标题，光标留在本行文本开头；再按由原生合并上一行 |
| 行首退格，本行无标记 | 原生退格，跨行合并，光标落合并点 |
| Tab / Shift+Tab | 光标行或选区覆盖各行缩进 +1 / -1（0..8），符号与正文整体移动，符号不消失，焦点不跳 |
| 行尾 Delete，下一行有标记或标题 | 清掉下一行标记/标题，光标不动；再按由原生合并下一行 |
| 其他 Delete | 原生删除，含跨行合并与选区删除 |
| Ctrl+A | 原生全选整篇正文 |
| 回车 | 按光标拆行；新行继承本行缩进；非空标记行延续同类型（有序编号递增），空标记行与标题行回正文，光标落新行开头 |
| 工具栏复选框 / 无序 / 有序 | 针对光标所在行，点一次加、再点一次去，三类互斥且清除标题；正文与光标不动 |
| `Aa` 格式菜单（正文 / 一、二、三级标题） | 光标行切换对应标题级别，再点同级别取消；清除列表标记；选区跨行时逐行应用；当前级别右侧勾号 |
| 样式面板字体颜色 / 背景颜色 | 只给选中的文字片段上色（可跨行、可半行），无选区时不上色；选「默认 / 无」清除该片段的对应颜色；当前项仅白框标识 |
| 行首复选框点击 | 切换 `done`，焦点与光标还回编辑区；已完成行文字变灰加删除线 |
| Ctrl+Z / Ctrl+Y / Ctrl+Shift+Z | 按第 2 节统一撤销 / 重做 |

所有结构操作统一走 `mutate(fn)`：期间抑制中间提交，完成后只做一次结构提交，保证「一次结构变更 = 一个撤销单元」。

## 4. 焦点与双端同步

- 工具栏点击不抢焦点；结构变更后把焦点和光标还回 `TextArea`。
- `onNoteUpdated(id)`：`id === activeId && !selfSaving && !loading && !dirty` 时重载另一端保存的内容（并清空本地撤销历史）。
- 同步模型：last-write-wins，两端同时编辑同一便签时以后保存者为准。

## 5. 视图与搜索

- 主窗口顶栏仅保留一个 `Aa` 入口，与颜色按钮合并；点击打开 `StylePopup.qml`：第一行横排文本符号 `T / H₁ / H₂ / H₃`（无文字说明，当前生效项白框 + 微亮底），下两行字色/背景色（当前项白框）。三行同网格：左侧 15×15 图标位 + `leftMargin 20` + 21×21 格 + `spacing 4`。贴片顶栏顺序与主界面一致：`Aa` / 复选框 / 无序列表 / 有序列表 / 颜色按钮（`palette.svg`）/ 打开主界面，`Aa` 打开同一个面板，原 `+` 按钮已删。贴片颜色弹窗为单行 6 个 22×22 色块（不常显文字），悬停时在下方浮出颜色名。原独立 `HeadingMenu`、H1/H2/H3 按钮与字号循环已移除。
- 系统级全局热键 `Ctrl+Space`（`src/GlobalHotkey.h/.cpp`，Windows `RegisterHotKey` + `MOD_NOREPEAT` + `QAbstractNativeEventFilter`）：任意应用前台下触发，在 `QCursor::pos()` 处新建便签并弹出贴片，无需先激活 FastStiky；替代原贴片 `+` 按钮。
- 「全部 / 废纸篓」切换 → `viewChanged` → 选中第一条可见便签。
- 列表日期显示 `yyyy-MM-dd HH:mm`，预留 96px 宽度。
- 搜索框输入 → `searchChanged` → 仅刷新列表，**不切换当前正在编辑的便签**；仅当当前便签不在结果中才退回第一条或空。搜索按空格拆多个关键字做 AND 匹配（`NoteStore::SearchTokens` + Qt `CaseInsensitive`，支持中文/Unicode，避免 SQL LIKE 通配符误伤），标题与预览中所有命中片段用 `Text.StyledText` 以暖黄 `#FFD479` + 加粗标出（`NoteListView.highlighted`，注意 QML 字符串用 `.trim()` 而非 C++ 的 `.trimmed()`）；正文命中在前 48 字之外时 `NoteStore::PreviewOf` 截取命中附近上下文并把首个命中尽量靠前，避免被单行 elide 截掉；顶栏显示「N 条结果」、搜索框右侧提供一键清除与 Esc 清空，无结果时提示「没有匹配的便签」。
- 主窗口 `Ctrl+F`（`TopBar.qml` 的 `Qt.WindowShortcut`）聚焦搜索框并全选旧词，焦点在编辑器内也生效，不影响贴片窗口。
- 工具栏四按钮快捷键 `Alt+1 / Alt+2 / Alt+3 / Alt+4`（依次对应 `Aa` 样式面板 / 复选框 / 无序列表 / 有序列表）：在共用 `NoteEditor.qml` 内以 `Shortcut { context: Qt.WindowShortcut }` 声明并发 `toolShortcut(index)`，由主窗口 `Main.qml` 与贴片 `StickyNoteWindow.qml` 各自按所在窗口接管（走与按钮完全一致的 `showFormatMenu` / `addBlock` / `toggleStyleMenu` / `toggleLineKind` 路径），因此主窗口与任意贴片窗口均可触发、且互不串扰；四个按钮 hover 提示同时标出对应快捷键。
- 贴片专属快捷键：`Alt+5` 切换便签颜色弹窗（`toggleColorMenu()`，palette 按钮保留并标出提示），`Alt+M` 保存并打开主界面定位当前便签（`openMain()`），贴片原 `notes.svg`「打开主界面」按钮已移除，只保留快捷键；两者与 `Ctrl+W` 一样只在当前贴片窗口激活时生效。
- 编辑器内搜索高亮：`NoteEditor.qml` 跟随 `noteModel.searchText` 维护 `searchQuery` 并把空格分词传给 `NoteLineHighlighter::setLineStyles` 的 `searchTokens`；`BlockHighlighter` 用 `QRegularExpression::escape` 拼接长词优先的 `CaseInsensitive` 交替正则，与列表同样从左到右不重叠匹配，命中处临时叠加暖黄 `#FFD479` + 加粗 + 半透明暖底（优先级高于用户字符/行颜色，不写入正文、不影响光标/撤销栈），清除关键字即自动恢复。
- `StylePopup` 字体色/背景色各只保留 4 项：默认（无格式，斜杠标识）、红、黄、绿；字色 `#FF9B9B / #FFD479 / #8FE0A8`，底色 `#6E3A3A / #615A30 / #305441`（沿用旧值以兼容已有样式），面板宽 136。贴片顶栏 `palette.svg` 的 6 色弹窗是便签自身背景主题，与文字样式面板独立。

## 6. 已知简化

- 行级颜色（旧库兼容）与字符级颜色区间并存：`NoteLineHighlighter` 按字符颜色边界切段后一次 `setFormat`，片段内完整继承行级字号/字重/删除线，再由 span 覆盖前景/背景色；不支持富文本字体族/下划线等更细粒度属性。
- 剪贴板图片 `Ctrl+V`（或主界面图片按钮）：`src/NoteImageHelper.h/.cpp` 把剪贴板 QImage 缩放到编辑区宽度内存为 `%APPDATA%/FastStiky/FastStiky/images/<uuid>.png`，在光标处行内插入 `U+FFFC` + `QTextImageFormat`（`image://faststiky/<name>`），宽度足够时多张图片可并排同一行、超出自动换行，前后文字顺延；`imageRectAt` 用 `line.cursorToX` 定位当前图片而非整行起点；落盘序列化为 `![图片](<name>.png|<宽>x<高>)`（尺寸随四角缩放更新，重载按该尺寸渲染），读取时反向解码并恢复图片资源，撤销/重做随快照一起保存。点击图片显示选中框与四角手柄（14×14 命中区 / 9×9 视觉块），**仅按住左键从某个角实际拖动**才等比缩放（`hnd.pressed` + `resizeState.corner` 双门禁，`onReleased`/`onCanceled`/重新选图/`mutate`/`applySnapshot` 均经 `clearImageResize()` 清 `resizeState` 并恢复 `flick.interactive`），悬停移动绝不改尺寸；四角拖拽方向按角位取符号，左上角向左上拖是放大。手柄是 `imageFrame` 的子项，会随图片一起移动，鼠标脱离手柄后 `Flickable` 会接管拖拽把编辑区滚起来——因此 `beginImageResize` 必须 `flick.interactive = false` 且手柄设 `preventStealing: true`，`updateImageResize` 同时守住 `flick.contentY` 不变。列表标题/预览沿用 `NoteStore::IsImageLine`（「图片」/「[图片]」）。
- 编辑器滚动条 `NoteEditor.qml::vbar` 必须显式 `orientation: Qt.Vertical` 且 `padding: 0`（Basic 样式默认 `padding: 2` 会把 5px 宽的 `contentItem` 挤成 1px 细线）。
- 贴片 `StickyNoteWindow.qml` 与主窗口 `Main.qml` 都不用 `MultiEffect(source: card, shadowEnabled/maskEnabled)` 做圆角遮罩和投影：Qt 6.11 下它会把整个 UI 二次渲染到离屏纹理再采样合成，导致 12~16px 文字发虚、滚动条句柄重影成第二条竖线；统一改为 `card` 自绘圆角 + `clip: true`，背后叠两层圆角黑色矩形模拟柔和投影，文字直接由原生渲染上屏。编辑区与贴片字号统一 14px（对齐钉钉便签），`TextEdit` 显式 `font.hintingPreference: Font.PreferFullHinting` + `renderType: TextEdit.NativeRendering`，默认正文色 `#FFFFFF`。
- **深色界面文字发虚的根因（2026-12-28 与钉钉对比）**：Qt 6 Windows 默认 DirectWrite + ClearType 子像素抗锯齿，在深色背景上产生红蓝彩边（实测彩边均值 7.7~24，而钉钉纯灰阶为 0），视觉上比实际字号更模糊。`src/main.cpp` 仅对本进程设 `QT_QPA_PLATFORM=windows:nodirectwrite`（未显式指定平台时）与 `QFont::NoSubpixelAntialias`，切到 GDI 字体引擎的灰度平滑；不改动用户系统 ClearType 设置，圆角分层窗口也保持原样。实测彩边降至 2.60、边缘梯度 38.17 不降反升，与钉钉观感一致。配套 `TextEdit.NativeRendering` + `PreferFullHinting` + 纯白 `#FFFFFF` 正文色。
- **字体笔画偏细的最终修正（2026-12-28）**：用户进一步反馈「不是红蓝彩边的问题，就是感觉字体太细」。候选实测（16px、#F2F2F5 on #232327、灰度墨量积分）：`Microsoft YaHei UI` 常规 400 ≈ 446k、`Noto Sans SC` 常规 400 ≈ 425k、`Noto Sans SC` Medium 500 ≈ 478k、`Microsoft YaHei` Bold 700 ≈ 620k、`Noto Sans SC` Bold 700 ≈ 665k；系统 `Noto Sans SC` 自带独立的 Regular / Medium / Bold OTF 字重，正好补上微软雅黑缺失的 Medium 档，且字形更接近钉钉便签。最终：`src/main.cpp` 按 `Noto Sans SC → Microsoft YaHei UI → Segoe UI` 选取本机已有字体并设 `QFont::Medium`；`Theme.mainFont` 去掉硬编码 `family`（改为继承全局字体）、设 `weight: Font.Medium`；`NoteEditor.qml` 的 `TextEdit` 与有序列表序号 `Text` 显式 `font.weight: th.mainFont.weight`；`NoteLineHighlighter.cpp` 普通行 `base.setFontWeight` 从 `QFont::Normal` 改为 `QFont::Medium`（标题与搜索命中仍 `QFont::Bold`）。若目标机器无 Noto Sans SC，则回退微软雅黑常规（无 Medium face）。
- **字号与行距对齐钉钉（2026-12-28）**：对钉钉/FastStiky 同屏截图做灰度行投影测量，钉钉正文墨迹高 14px、连续行距 25px、段距 50px；旧版 FastStiky 为 16px / 29~35px / 66px —— 字虽大但行疏，视觉上更散更虚。改为 `NoteEditor.qml` 与 `StickyNoteWindow.qml` 的 `fontSize: 16→14`、`FsLineMarker.markerHeight: 20→18`（复选框 18×18 不变），`NoteLineHighlighter::setLineStyles` 的行高 `135%→118%`、段后 `5px→3px`。改后实测连续行距 25~27px、段距 51~53px、字高 12~15px、纯白正文行平均墨量/亮像素 183~213（钉钉 162~179），字号/节奏/笔画实度三项均与钉钉相当。
- **便签列表滚动条（2026-12-28）**：`NoteListView.qml` 的 `ListView` 原先只有 `clip: true` 无滚动条。新增与 `NoteEditor.qml::vbar` 同规格的 `ScrollBar { id: listBar }`（5px 命中区 / 3px thumb / radius 1.5 / `th.faint` 0.65 透明度 / `orientation: Qt.Vertical` / `padding: 0` / `policy: ScrollBar.AsNeeded`），由 `listNeedsScroll` 控制显隐，`Binding` 同步 `listView.visibleArea.yPosition`，拖动时回写 `listView.contentY`。缩小窗口实测：滚动条出现在列表右缘（RGB 90,90,98），滚轮与拖动 thumb 均能使列表内容变化。
- **列表时间显示（2026-12-28）**：`NoteListModel::ShortTimeOf` 改为接收 `(createdIso, updatedIso)`，分别经 `ShortStamp` 去掉年份的 `20` 前缀（如 `2026-12-28 16:58 → 26-12-28 16:58`），以 `"创建 · 修改"` 顺序拼接；`ShortTimeRole` 传 `rec.createdAt, rec.updatedAt`，`dataChanged` 已含 `ShortTimeRole` 故编辑后自动刷新。列表底部 `model.shortTime` 绑定不变。
- **快捷键一览（2026-12-28）**：新增 `qml/components/ShortcutHelp.qml`，由 `F1` 在主界面与任意贴片窗口呼出/隐藏，`Esc`、点击半透明遮罩或右上角 `×` 关闭；分「全局 / 编辑 / 主界面 / 贴片 / 帮助」五组列出 `Ctrl+Space`、`Alt+1~4`、`Ctrl+V`、`Ctrl+Z/Y`、`Tab/Shift+Tab`、`Ctrl+F`、`Esc`、`Ctrl+D`、`Alt+5`、`Alt+M`、`Ctrl+W`、`F1` 等全部快捷键。面板尺寸随窗口自适应（最大 456×620，小贴片内可滚动），`Esc` 关闭 Shortcut 仅在面板可见时启用，避免影响搜索框的 Esc 清空。
- **列表排序选择框（2026-12-28）**：`NoteListView.qml` 中 ListView 的 `section.delegate` 保留「置顶」分组标题，把原「其他」标题替换为「最近创建 ▾ / 最近编辑 ▾」下拉选择框（弹出菜单两项带 `✓` 标记当前项，风格与右键菜单一致）；`NoteListModel` 新增 `sortMode`（0=最近创建、1=最近编辑）属性并以 `QSettings`（便携版为 `<exe目录>/Data/settings.ini`）持久化，默认 0；`NoteStore::LoadNotes` 新增 `SortMode` 参数，SQL 从固定字面量选择 `ORDER BY pinned DESC, created_at DESC, id DESC` 或 `... updated_at DESC, id DESC`，置顶便签仍排在最前。
- **可拖动列表分隔条与主界面 Ctrl+D（2026-12-28）**：`Main.qml` 新增 `listWidth`（默认 300），`noteList.width` 绑定 `Math.max(noteList.minWidth, Math.min(win.listWidth, frame.width - 360))`；`NoteListView.qml` 用隐藏 `Text`（内容 `"26-12-28 16:58 · 26-12-28 16:58"`，11px `th.mainFont`）的 `implicitWidth` 动态算 `minWidth = 16 + 文字宽 + 78 + 4`（实测 258px，右侧 78 已含缩略图预留），保证缩至最窄时创建/修改时间仍完整不省略；搜索结果计数在窄宽下自动隐藏避免与页签重叠。分隔条命中区放在 `noteList.width` 右侧 6px（避开 5px 列表滚动条），hover/拖动时显示 2px `th.primary` 0.55 竖线，`pressOffset` 抵消按下偏移，拖动无跳变。`Main.qml` 抽出 `deleteNote(id)`（正常视图移入废纸篓、废纸篓内彻底删除，随后 `selectFirstVisible()`）并由列表菜单与 `Shortcut { sequence: "Ctrl+D"; context: Qt.WindowShortcut }` 共用，无确认框。验证坑：PrintWindow 抓不到 hover 态与实时拖动帧（返回缓存画面），验证交互须用前台窗口的屏幕 `BitBlt`。
- **Windows 绿色便携版（2026-12-28）**：新增 `src/PortablePaths.h/.cpp`，所有数据统一写入 `<exe目录>/Data/`（`faststiky.sqlite`、`images/`、`settings.ini`、`faststiky.log`），支持 `FASTSTIKY_DATA_DIR` 覆盖；首次启动自动把旧 `%APPDATA%/FastStiky/FastStiky` 的 sqlite、images 与注册表 `sortMode` 迁移到 `Data`，之后不再写 AppData 与注册表。`NoteStore`、`NoteImageHelper`、`NoteListModel`、`main.cpp` 日志全部改走 `PortablePaths::DataDir()`，`QSettings` 用 `IniFormat`。开机启动用启动文件夹中的纯文本 `FastStiky.url`（`[InternetShortcut] URL=file:///...`），不依赖 COM/`.lnk` 且不写注册表；整包移动目录时 `EnsureLayout()` 自动修正快捷方式目标；关闭时优先删除，受保护环境下改写空 `URL=` 禁用。UI 在 `TopBar.qml` 加齿轮按钮与 `SettingsPopup.qml`（开机启动开关、数据目录与「打开文件夹」），CMake 链接 `shell32`。交付目录 `FastStiky_Portable/` 由 `windeployqt --qmldir qml` 补齐 Qt 运行库、QML 模块、SQL 驱动与 VC 运行库，可脱离 Qt 安装独立运行。
- 全局热键 `src/GlobalHotkey.cpp` 对 `WM_HOTKEY` 做 120ms 去重：Windows 可能把同一条热键分别以 `windows_generic_MSG` / `windows_dispatcher_MSG` 投递两次，不去重会一次 `Ctrl+Space` 建两条空便签。
- 视觉统一（2026-12-28）：`main.cpp` 启动时 `QQuickWindow::setTextRenderType(NativeTextRendering)`，编辑器由 `TextArea` 改 `TextEdit` 并设 `renderType: TextEdit.NativeRendering`，配 `Theme.mainFont` 的 `PreferFullHinting`，解决 12~15px 字号发虚；`NoteLineHighlighter::setLineStyles` 统一 `QTextBlockFormat` 行高 118% / 段后 3px；全部 20 个 SVG 图标重画为 20×20 viewBox、1.6~2.2px 圆头线稿、统一 `#A8A8B3`（窗口按钮 `#C2C2CA`）；复选框 18×18 radius 4 / 边框 1.4、勾选图标 12×12；贴片背景色块与 `StylePopup` 字色/背景色方块统一为 21×21 命中区 / 19×19 视觉块 / radius 4。

## 7. 验收清单

- [x] 逐字输入、跨行退格、Delete、Ctrl+A、Shift+方向键均原生流畅
- [x] Ctrl+Z / Ctrl+Y 能撤销、重做包括跨行合并、全选清空、标记/标题/颜色切换在内的任意操作
- [x] 行首退格先减缩进，减到 0 后再脱本行标记或标题，光标留本行；再按才合并上一行
- [x] Tab / Shift+Tab 对光标行或选区整体增减缩进，符号保留；自动落盘且可撤销
- [x] 行尾 Delete 先脱下一行标记或标题，再按才合并
- [x] 工具栏三类标记、`Aa` 格式菜单、字色、背景色针对光标行（或选区），点一次加、再点一次去；有序编号连续
- [x] 纯文本行与符号顶格对齐，符号行正文跟在符号后；标记中心对齐该行首行文字（自动换行、切换字号、缩进均不错位）
- [x] 光标在文本中间回车，后半段文字正确移到新行
- [x] 序列化往返无损（`deserialize` ↔ `serialize` + `serializeStyles`），旧便签 `styles=''` 自动兼容
- [x] 搜索时正在编辑的便签不被切换；关闭窗口前内容落盘
