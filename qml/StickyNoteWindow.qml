import QtQuick
import QtQuick.Controls
import QtQuick.Window
import "components"

Window {
    id: stickyWin
    width: 400
    height: 400
    minimumWidth: 240
    minimumHeight: 240
    flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: "transparent"
    title: "便签"

    onClosing: function(close) {
        editor.flushSave()
    }

    // 仅在该贴片窗口激活时生效：不影响主窗口或其他贴片
    Shortcut {
        sequence: "Ctrl+W"
        context: Qt.WindowShortcut
        onActivated: stickyWin.close()
    }
    Shortcut {
        sequence: "Alt+5"
        context: Qt.WindowShortcut
        onActivated: stickyWin.toggleColorMenu()
    }
    Shortcut {
        sequence: "Alt+M"
        context: Qt.WindowShortcut
        onActivated: stickyWin.openMain()
    }

    property int noteId: -1
    property bool colorMenuOpen: false
    property bool styleMenuOpen: false
    // 工具栏：鼠标在贴片内、贴片窗口激活/编辑器有光标、或菜单展开时常显，其余时间隐藏
    property bool mouseInside: false
    readonly property bool toolbarShown: mouseInside || stickyWin.active || editor.focused
                                         || colorMenuOpen || styleMenuOpen
    // 颜色只作用于当前这个贴片窗口，不写数据库、不影响主窗口和其他贴片
    property int colorIndex: 5
    // swatch 为钉钉原色板；bg/hover 为同色相的深色模式渲染，夜间不刺眼；back/crease 用于左上角折纸
    readonly property var colorThemes: [
        { name: "玄色", swatch: "#755351", bg: "#392D2F", hover: "#4B3B3D", subtext: "#A89390", faint: "#7E6966", back: "#4E3E40", crease: "#241C1E" },
        { name: "黎黄", swatch: "#6A655C", bg: "#353432", hover: "#474644", subtext: "#A8A49B", faint: "#807C73", back: "#494844", crease: "#232221" },
        { name: "黛绿", swatch: "#597274", bg: "#30383B", hover: "#424A4D", subtext: "#93A6A8", faint: "#6E8284", back: "#434D50", crease: "#1E2426" },
        { name: "绀青", swatch: "#485E79", bg: "#2A313C", hover: "#3C434E", subtext: "#8FA2BA", faint: "#6A7D96", back: "#3C4552", crease: "#1A1F27" },
        { name: "黛紫", swatch: "#6B5873", bg: "#362F3A", hover: "#48414C", subtext: "#A394AC", faint: "#7B6D84", back: "#4A4150", crease: "#221D25" },
        { name: "墨影", swatch: "#212124", bg: "#1C1C1F", hover: "#2E2E32", subtext: "#8E8E96", faint: "#686872", back: "#303035", crease: "#111114" }
    ]
    readonly property color activeBg: colorIndex >= 0 && colorIndex < colorThemes.length
                                      ? colorThemes[colorIndex].bg : "#1C1C1F"
    readonly property color activeHover: colorIndex >= 0 && colorIndex < colorThemes.length
                                         ? colorThemes[colorIndex].hover : "#2E2E32"
    readonly property color activeSubtext: colorIndex >= 0 && colorIndex < colorThemes.length
                                           ? colorThemes[colorIndex].subtext : "#8E8E96"
    readonly property color activeFaint: colorIndex >= 0 && colorIndex < colorThemes.length
                                         ? colorThemes[colorIndex].faint : "#686872"
    readonly property color activeBack: colorIndex >= 0 && colorIndex < colorThemes.length
                                        ? colorThemes[colorIndex].back : "#303035"
    readonly property color activeCrease: colorIndex >= 0 && colorIndex < colorThemes.length
                                          ? colorThemes[colorIndex].crease : "#111114"
    signal openMainRequested(int id)

    Theme { id: th }

    function toggleStyleMenu() {
        const cur = editor.currentLineStyle()
        stylePopup.currentHeading = cur.heading
        stylePopup.currentTextColor = cur.textColor
        stylePopup.currentBgColor = cur.bgColor
        stylePopup.currentBold = !!cur.bold
        stylePopup.currentStrike = !!cur.strike
        stickyWin.styleMenuOpen = !stickyWin.styleMenuOpen
        stickyWin.colorMenuOpen = false
    }

    function toggleColorMenu() {
        stickyWin.colorMenuOpen = !stickyWin.colorMenuOpen
        stickyWin.styleMenuOpen = false
    }

    function openMain() {
        editor.flushSave()
        stickyWin.openMainRequested(stickyWin.noteId)
    }

    function load(id, pos) {
        noteId = id
        colorMenuOpen = false
        styleMenuOpen = false
        editor.loadNote(id)
        editor.focusEditor()
        if (pos) {
            // 让顶部工具栏的上边缘中心落在鼠标位置
            x = Math.max(0, Math.min(pos.x - width / 2, Screen.desktopAvailableWidth - width))
            y = Math.max(0, Math.min(pos.y - (card.y + header.y),
                                     Screen.desktopAvailableHeight - height))
        } else {
            x = Screen.desktopAvailableWidth - width - 24
            y = Screen.desktopAvailableHeight - height - 60
        }
    }

    Item {
        anchors.fill: parent

        // 仅监听悬停，不拦截编辑器的点击与拖选
        HoverHandler {
            id: stickyHover
            onHoveredChanged: stickyWin.mouseInside = hovered
        }

        // 两层柔和投影与卡片主体共享左上折角轮廓，避免投影填满折角镂空区
        FoldShape {
            anchors.fill: card
            anchors.topMargin: 2
            anchors.bottomMargin: -2
            fillColor: Qt.rgba(0, 0, 0, 0.26)
            showFoldDetails: false
            cornerRadius: 12
        }
        FoldShape {
            anchors.fill: card
            anchors.topMargin: 4
            anchors.bottomMargin: -4
            fillColor: Qt.rgba(0, 0, 0, 0.14)
            showFoldDetails: false
            cornerRadius: 14
        }

        Item {
            id: card
            anchors.fill: parent
            anchors.margins: 7

            FoldShape {
                anchors.fill: parent
                fillColor: stickyWin.activeBg
                backColor: stickyWin.activeBack
                creaseColor: stickyWin.activeCrease
            }

            Item {
                id: header
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 48
                opacity: stickyWin.toolbarShown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 140 } }

                MouseArea {
                    anchors.fill: parent
                    onPressed: function(mouse) {
                        if (mouse.button === Qt.LeftButton) {
                            stickyWin.startSystemMove()
                        }
                    }
                }

                Row {
                    enabled: stickyWin.toolbarShown
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    FsHeadBtn {
                        textLabel: "Aa"
                        tip: "字体与段落样式 (Alt+1)"
                        onClicked: function(pos) { stickyWin.toggleStyleMenu() }
                    }
                    FsHeadBtn {
                        icon: "qrc:/icons/checklist.svg"
                        tip: "待办复选框 (Alt+2)"
                        onClicked: editor.toggleTodoAtFocused()
                    }
                    FsHeadBtn {
                        icon: "qrc:/icons/list.svg"
                        tip: "无序列表 (Alt+3)"
                        onClicked: editor.toggleListAtFocused("bullet")
                    }
                    FsHeadBtn {
                        icon: "qrc:/icons/ordered.svg"
                        tip: "有序列表 (Alt+4)"
                        onClicked: editor.toggleListAtFocused("ordered")
                    }
                    FsHeadBtn {
                        icon: "qrc:/icons/palette.svg"
                        tip: "便签颜色 (Alt+5)"
                        onClicked: stickyWin.toggleColorMenu()
                    }
                }

                FsHeadBtn {
                    enabled: stickyWin.toolbarShown
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.rightMargin: 10
                    icon: "qrc:/icons/close.svg"
                    onClicked: stickyWin.close()
                }
            }

            NoteEditor {
                id: editor
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: header.bottom
                // 底边避开 card 圆角，否则直角背景会把下方两角填方
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
                background: stickyWin.activeBg
                faintColor: stickyWin.activeFaint
                scrollColor: stickyWin.activeSubtext
                contentLeftMargin: 10
                contentRightMargin: 10
                contentTopMargin: 0
                contentBottomMargin: 10
                markerWidth: 24
                fontSize: 14
                onToolShortcut: function(index) {
                    if (index === 1) {
                        stickyWin.toggleStyleMenu()
                    } else if (index === 2) {
                        editor.toggleTodoAtFocused()
                    } else if (index === 3) {
                        editor.toggleListAtFocused("bullet")
                    } else if (index === 4) {
                        editor.toggleListAtFocused("ordered")
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                visible: stickyWin.colorMenuOpen || stickyWin.styleMenuOpen
                z: 19
                onClicked: {
                    stickyWin.colorMenuOpen = false
                    stickyWin.styleMenuOpen = false
                }
            }

            StylePopup {
                id: stylePopup
                x: 10
                y: Math.min(header.height + 4, parent.height - height - 6)
                z: 20
                visible: stickyWin.styleMenuOpen
                onHeadingPicked: function(level) {
                    editor.setHeadingAtFocused(level)
                    stickyWin.styleMenuOpen = false
                }
                onTextColorPicked: function(color) {
                    editor.setTextColorAtFocused(color)
                    stickyWin.styleMenuOpen = false
                }
                onBgColorPicked: function(color) {
                    editor.setBgColorAtFocused(color)
                    stickyWin.styleMenuOpen = false
                }
                onBoldPicked: {
                    editor.toggleBoldAtFocused()
                    stickyWin.styleMenuOpen = false
                }
                onStrikePicked: {
                    editor.toggleStrikeAtFocused()
                    stickyWin.styleMenuOpen = false
                }
                onDividerPicked: {
                    editor.insertDividerAtFocused()
                    stickyWin.styleMenuOpen = false
                }
            }

            Rectangle {
                id: colorMenu
                property string hoverName: ""
                x: Math.max(8, Math.min(132, parent.width - width - 8))
                y: Math.min(header.height + 4, parent.height - height - 30)
                width: 6 * 21 + 5 * 4 + 14
                height: 36
                radius: 8
                color: "#292A2D"
                border.color: "#4A4946"
                border.width: 1
                visible: stickyWin.colorMenuOpen && !stickyWin.styleMenuOpen
                z: 20
                onVisibleChanged: {
                    if (!visible) {
                        hoverName = ""
                    }
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 4

                    Repeater {
                        model: stickyWin.colorThemes
                        FsColorSwatch {
                            swatch: modelData.swatch
                            themeName: modelData.name
                            selected: stickyWin.colorIndex === index
                            onHoverName: function(name) { colorMenu.hoverName = name }
                            onClicked: {
                                stickyWin.colorIndex = index
                                stickyWin.colorMenuOpen = false
                                editor.forceActiveFocus()
                            }
                        }
                    }
                }

                Rectangle {
                    anchors.top: parent.bottom
                    anchors.topMargin: 4
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(48, colorNameText.implicitWidth + 16)
                    height: 24
                    radius: 5
                    color: "#292A2D"
                    border.color: "#4A4946"
                    border.width: 1
                    visible: colorMenu.hoverName !== ""
                    Text {
                        id: colorNameText
                        anchors.centerIn: parent
                        text: colorMenu.hoverName
                        color: "#E8E8EC"
                        font.family: th.mainFont.family
                        font.pixelSize: 12
                    }
                }
            }
        }

        // 贴窗口外边缘的缩放热区：右边缘、下边缘、四角
        MouseArea {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 12
            z: 30
            hoverEnabled: true
            cursorShape: Qt.SizeHorCursor
            onPressed: function(mouse) {
                if (mouse.button === Qt.LeftButton)
                    stickyWin.startSystemResize(Qt.RightEdge)
            }
        }
        MouseArea {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 12
            z: 31
            hoverEnabled: true
            cursorShape: Qt.SizeVerCursor
            onPressed: function(mouse) {
                if (mouse.button === Qt.LeftButton)
                    stickyWin.startSystemResize(Qt.BottomEdge)
            }
        }

        component FsResizeCorner: MouseArea {
            property int edges: 0
            width: 18
            height: 18
            z: 34
            hoverEnabled: true
            cursorShape: {
                if ((edges & Qt.LeftEdge) && (edges & Qt.TopEdge)) return Qt.SizeFDiagCursor
                if ((edges & Qt.RightEdge) && (edges & Qt.BottomEdge)) return Qt.SizeFDiagCursor
                return Qt.SizeBDiagCursor
            }
            onPressed: function(mouse) {
                if (mouse.button === Qt.LeftButton)
                    stickyWin.startSystemResize(edges)
            }
        }

        FsResizeCorner {
            anchors.left: parent.left
            anchors.top: parent.top
            edges: Qt.LeftEdge | Qt.TopEdge
        }
        FsResizeCorner {
            anchors.right: parent.right
            anchors.top: parent.top
            edges: Qt.RightEdge | Qt.TopEdge
        }
        FsResizeCorner {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            edges: Qt.LeftEdge | Qt.BottomEdge
        }
        FsResizeCorner {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            edges: Qt.RightEdge | Qt.BottomEdge
        }
    }

    ShortcutHelp {
        id: shortcutHelp
        anchors.fill: parent
        visible: false
    }

    component FsHeadBtn: Item {
        id: hbtn
        property string icon: ""
        property string textLabel: ""
        property string tip: ""
        property bool isEnabled: true
        signal clicked(var pos)
        width: 28
        height: 28

        Rectangle {
            anchors.fill: parent
            radius: 6
            color: ma.containsMouse ? stickyWin.activeHover : "transparent"
        }
        Image {
            anchors.centerIn: parent
            width: 16
            height: 16
            source: hbtn.icon
            visible: hbtn.icon !== ""
            opacity: hbtn.isEnabled ? 0.95 : 0.35
        }
        Text {
            anchors.centerIn: parent
            text: hbtn.textLabel
            color: "#E8E8EC"
            font.family: th.mainFont.family
            font.pixelSize: 14
            font.bold: true
            visible: hbtn.textLabel !== ""
            opacity: hbtn.isEnabled ? 1 : 0.35
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            enabled: hbtn.isEnabled
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) {
                hbtn.clicked(ma.mapToGlobal(mouse.x, mouse.y))
            }
        }
        ToolTip {
            visible: hbtn.isEnabled && ma.containsMouse && hbtn.tip !== ""
            text: hbtn.tip
            delay: 450
        }
    }

    // 左上折角纸张轮廓：Canvas 之外保持透明，折角三角真正透出桌面
    component FoldShape: Canvas {
        property color fillColor: "#1C1C1F"
        property color backColor: "#303035"
        property color creaseColor: "#111114"
        property bool showFoldDetails: true
        property real cornerRadius: 10
        property real foldSize: 24

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onFillColorChanged: requestPaint()
        onBackColorChanged: requestPaint()
        onCreaseColorChanged: requestPaint()
        onShowFoldDetailsChanged: requestPaint()
        onCornerRadiusChanged: requestPaint()
        onFoldSizeChanged: requestPaint()

        function traceCard(ctx, w, h, r, f) {
            ctx.beginPath()
            ctx.moveTo(f, 0)
            ctx.lineTo(w - r, 0)
            ctx.quadraticCurveTo(w, 0, w, r)
            ctx.lineTo(w, h - r)
            ctx.quadraticCurveTo(w, h, w - r, h)
            ctx.lineTo(r, h)
            ctx.quadraticCurveTo(0, h, 0, h - r)
            ctx.lineTo(0, f)
            ctx.closePath()
        }

        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const w = width, h = height
            const r = Math.min(cornerRadius, Math.min(w, h) / 2)
            const f = Math.min(foldSize, Math.min(w, h) / 3)
            traceCard(ctx, w, h, r, f)
            ctx.fillStyle = fillColor
            ctx.fill()
            if (!showFoldDetails) {
                return
            }
            ctx.beginPath()
            ctx.moveTo(f, f)
            ctx.lineTo(f + 10, f)
            ctx.lineTo(f, f + 10)
            ctx.closePath()
            ctx.fillStyle = Qt.rgba(0, 0, 0, 0.18)
            ctx.fill()
            ctx.beginPath()
            ctx.moveTo(f, 0)
            ctx.lineTo(f, f)
            ctx.lineTo(0, f)
            ctx.closePath()
            ctx.fillStyle = backColor
            ctx.fill()
            ctx.beginPath()
            ctx.moveTo(f, 0)
            ctx.lineTo(0, f)
            ctx.strokeStyle = creaseColor
            ctx.lineWidth = 1.2
            ctx.stroke()
        }
    }

    component FsColorSwatch: Item {
        id: csw
        property string themeName: ""
        property color swatch: "#212124"
        property bool selected: false
        signal clicked()
        signal hoverName(string name)
        // 与 StylePopup 的字体色/背景色方块统一：21×21 命中区、19×19 色块、radius 4
        width: 21
        height: 21

        Rectangle {
            anchors.centerIn: parent
            width: 19
            height: 19
            radius: 4
            color: csw.swatch
            border.color: csw.selected || ma.containsMouse ? "#F2F2F5" : "#55555A"
            border.width: csw.selected ? 1.5 : 1
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: csw.hoverName(csw.themeName)
            onExited: csw.hoverName("")
            onClicked: csw.clicked()
        }
    }
}
