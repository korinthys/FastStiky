# FastStiky

> A lightweight Windows sticky-note app built with Qt 6 / QML — green, portable, and single-instance-synced.

FastStiky 是一款面向 Windows 的绿色便携便签软件，基于 Qt 6 + QML 开发，交互体验对标钉钉便签。主界面与桌面贴片共享同一份权威内容，**零延时同步**；所有数据保存在 exe 同级的 `Data/` 目录，整目录拷贝即可使用，不写注册表、不依赖安装。

## 功能特性

- **主界面 + 桌面贴片，单一数据源**：C++ `NoteSession` 持有唯一权威 `{正文, 样式}` 与唯一保存计时器；任一窗口聚焦即成为可写视图，改动当帧同步给其余视图，无 450 ms 等待、无双写覆盖、无反复重载。
- **纯文本正文 + 独立行/字符样式**：正文只存纯文本，行类型（复选框、无序、有序、三级标题）、缩进、行级字色/背景色、待办完成删除线与选区字符级样式以结构化 JSON 存于 `notes.styles`；退格、全选、拖选、中文输入法全部由 Qt 原生处理。
- **粘贴格式自适应**：仅在粘贴入口把带结构的内容转为上述原生样式，存储仍为纯文本 + JSON。优先读取剪贴板 HTML 富文本（WPS 笔记 / 网页 / 钉钉等），支持标题、有序/无序列表、待办复选框、分割线、引用、代码块及加粗/删除线/颜色/链接；无 HTML 时解析 Markdown 语法（含 `•`、`[ ]`、`1、` 等常见纯文本符号）。不兼容或持久化 Markdown/HTML 源码，普通纯文本粘贴保持原样。
- **图片便签**：光标处粘贴/插入图片，支持与文字同行、四角拖拽缩放，列表中显示缩略图。
- **深色贴片**：6 款取自钉钉色板并按深色模式压暗的配色，左上折角、按钮居中（关闭保留右上角）；工具栏平时隐藏，鼠标进入显示，光标在贴片内时持续显示。
- **便签列表**：搜索高亮、最近创建/编辑排序、置顶、废纸篓与还原；底部只显示当前排序对应的时间（最近创建显示创建时间，最近编辑显示编辑时间），不显示年份但排序仍按完整时间，悬停时间行可查看两者的完整时间；可拖动分隔条调整宽度。
- **界面字体可选**：软件不打包字体，在「设置」中选择本机已安装的中文字体并写入 `Data/settings.ini`，切换即时生效；拷贝到未安装该字体的电脑时自动回退，不会乱码。
- **托盘常驻与开机启动**：关闭主窗口静默隐藏到托盘，托盘可显示主界面、新建贴片或退出；开机启动采用启动目录 `.url` 快捷方式并随便携目录搬移自动修正，不写注册表。

## 目录结构

```
.
├── CMakeLists.txt          # 构建配置，QML 与图标以 Qt 资源内嵌进 exe
├── app.ico / app.svg       # 应用图标（多尺寸 ICO 经 Win32 RC 嵌入 exe）
├── src/                    # C++ 核心
│   ├── main.cpp            # 入口、字体与渲染策略、托盘、全局热键装配
│   ├── AppFonts.*          # 系统字体枚举、偏好持久化与回退
│   ├── NoteSession.*       # 唯一权威文档、视图激活权与统一保存计时器
│   ├── NoteStore.*         # SQLite 读写
│   ├── NoteListModel.*     # 列表模型、排序与预览
│   ├── NoteLineHighlighter.* # QSyntaxHighlighter 行/字符级样式
│   ├── NoteImageHelper.*   # 图片插入与缩放辅助
│   ├── PortablePaths.*     # 便携 Data 目录与开机启动管理
│   ├── AppTray.* / GlobalHotkey.*
│   └── FastStiky.rc.in
├── qml/                    # QML 界面（Main、StickyNoteWindow、components、icons）
├── tools/make_icon.py      # 由 SVG 生成多尺寸 ICO 的辅助脚本
└── FastStiky_Portable/     # 构建与部署产物目录（已由 .gitignore 排除）
```

## 构建

环境要求：Windows 10/11、CMake 3.16+、Qt 6.5+（需 `Core Gui Widgets Quick QuickControls2 Qml Sql Svg` 模块）、支持 C++17 的 MSVC 2022 或更高版本。

```bash
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH="C:/Qt/6.x.x/msvc2022_64"
cmake --build build --config Release
```

打包绿色便携版：

```bash
windeployqt --release --qmldir qml build/FastStiky.exe
```

将 exe 与 `windeployqt` 生成的运行库、`sqldrivers/qsqlite.dll` 及 VC++ 运行库放在同一目录，并在同级建立 `Data/`（存放 `faststiky.sqlite`、`images/`、`settings.ini`、`faststiky.log`）。QML 与 `app.svg`/`app.ico` 已内嵌到 exe，无需额外携带 qml 源文件。

## 快捷键

完整快捷键一览见主界面右上角「设置」面板，常用键如下：

| 按键 | 作用 |
|---|---|
| `Ctrl+Space` | 全局新建桌面贴片 |
| `Ctrl+F` | 主界面聚焦搜索框 |
| `Ctrl+D` | 删除当前便签（废纸篓内为彻底删除） |
| `Ctrl+W` | 关闭当前窗口（主界面隐藏到托盘，贴片直接关闭） |
| `Alt+1` | 打开 Aa 样式面板 |
| `Alt+2` / `Alt+3` / `Alt+4` | 插入复选框 / 无序列表 / 有序列表 |
| `Ctrl+B` / `Ctrl+Shift+X` / `Ctrl+Shift+-` | 加粗 / 删除线 / 分割线（选中文字或当前行） |
| `Tab` / `Shift+Tab` | 列表增减层级（三级：`•/◦/▪` 或 `1./a./i.`），普通行增减缩进 |
| `Alt+5` | 贴片调色板 |
| `Alt+M` | 贴片打开主界面定位该便签 |

## 数据存储

全部数据位于 exe 同级 `Data/`，可通过环境变量 `FASTSTIKY_DATA_DIR` 覆盖。便携目录整体搬移后数据与开机启动路径会自动保持有效。

## 许可证

本项目采用 [MIT](LICENSE) 许可证。
