import QtQuick
import QtQuick.Controls
import "components"

ApplicationWindow {
    id: win
    width: 940
    height: 660
    minimumWidth: 880
    minimumHeight: 460
    visible: true
    flags: Qt.Window | Qt.FramelessWindowHint
    color: "transparent"
    title: "FastStiky"

    onClosing: function(close) {
        editor.flushSave()
        if (!win.quitting) {
            win.hide()
            close.accepted = false
        }
    }

    Connections {
        target: noteModel
        function onSearchChanged() {
            if (win.currentId < 0 || noteModel.RowOfId(win.currentId) < 0) {
                win.selectFirstVisible()
            }
        }
    }

    // 系统级 Ctrl+Space：在鼠标位置新建贴片，无需先激活 FastStiky
    Connections {
        target: globalHotkey
        function onTriggered() {
            const nid = win.createNote()
            if (nid > 0) {
                win.stickNote(nid, globalHotkey.cursorPos())
            }
        }
    }

    property int currentId: -1
    property int listWidth: 300
    property bool maximized: win.visibility === Window.Maximized
    property bool quitting: false
    property var stickyWindows: ({})
    // 贴片 QML 组件只编译一次，反复打开/关闭不再重复创建组件对象
    property var stickyComponent: null

    Theme { id: th }

    // 点 × 仅隐藏到托盘，进程与托盘图标常驻；退出须走托盘菜单
    function quitApp() {
        noteSession.flushAll()
        editor.flushSave()
        win.quitting = true
        const keys = Object.keys(stickyWindows)
        for (const key of keys) {
            const w = stickyWindows[key]
            if (w) {
                w.destroy()
            }
        }
        stickyWindows = ({})
        win.close()
    }

    function toggleMaximize() {
        if (win.visibility === Window.Maximized) {
            win.showNormal()
        } else {
            win.showMaximized()
        }
    }

    function showFormatMenu(pos) {
        const cur = editor.currentLineStyle()
        stylePopup.currentHeading = cur.heading
        stylePopup.currentTextColor = cur.textColor
        stylePopup.currentBgColor = cur.bgColor
        stylePopup.currentBold = !!cur.bold
        stylePopup.currentStrike = !!cur.strike
        stylePopup.x = Math.max(4, Math.min(noteList.width + pos.x - 4,
                                           frame.width - stylePopup.width - 4))
        stylePopup.y = Math.min(topBar.height + pos.y + 4,
                                frame.height - stylePopup.height - 4)
        stylePopup.visible = true
    }

    function addBlock(kind) {
        if (win.currentId < 0 || noteModel.showTrash) {
            win.createNote()
        }
        if (kind === "todo") {
            editor.toggleTodoAtFocused()
        } else {
            editor.toggleListAtFocused(kind)
        }
    }

    function selectNote(id) {
        if (win.currentId === id) {
            return
        }
        editor.flushSave()
        win.currentId = id
        editor.loadNote(id)
        editor.focusEditor()
    }

    function selectFirstVisible() {
        editor.flushSave()
        const total = noteModel.showTrash ? noteModel.trashCount : noteModel.activeCount
        const id = total > 0 ? noteModel.IdAt(0) : -1
        win.currentId = id
        editor.loadNote(id)
    }

    function deleteNote(id) {
        if (id <= 0) {
            return
        }
        editor.flushSave()
        if (noteModel.showTrash) {
            noteModel.DeleteForever(id)
        } else {
            noteModel.SetDeleted(id, true)
        }
        win.selectFirstVisible()
    }

    function createNote() {
        editor.flushSave()
        if (noteModel.showTrash) {
            noteModel.showTrash = false
        }
        noteModel.searchText = ""
        const id = noteModel.CreateNote()
        if (id > 0) {
            win.currentId = id
            editor.loadNote(id)
            editor.focusEditor()
        }
        return id
    }

    function stickNote(id, pos) {
        if (id <= 0) {
            return
        }
        editor.flushSave()
        let w = stickyWindows[id]
        if (w === undefined || w === null) {
            if (!stickyComponent) {
                stickyComponent = Qt.createComponent("qrc:/StickyNoteWindow.qml")
            }
            if (stickyComponent.status !== Component.Ready) {
                console.warn("FastStiky: cannot load StickyNoteWindow: " + stickyComponent.errorString())
                return
            }
            w = stickyComponent.createObject()
            w.openMainRequested.connect(function(noteId) {
                win.show()
                win.raise()
                win.requestActivate()
                // 贴片内可能改过当前便签：即使 ID 相同也要从库里重新载入
                win.currentId = noteId
                editor.loadNote(noteId)
                editor.focusEditor()
            })
            // 关闭贴片时销毁窗口对象，释放 QML 树、渲染表面与文档缓存
            w.closed.connect(function(noteId) {
                if (stickyWindows[noteId] === w) {
                    delete stickyWindows[noteId]
                }
                Qt.callLater(function() { w.destroy() })
            })
            stickyWindows[id] = w
        }
        w.load(id, pos)
        w.show()
        w.raise()
        w.requestActivate()
    }

    // 主界面 Ctrl+D：直接删除当前便签，无确认框；废纸篓内则彻底删除
    Shortcut {
        sequence: "Ctrl+D"
        context: Qt.WindowShortcut
        onActivated: win.deleteNote(win.currentId)
    }

    // 主界面 Ctrl+W：与主界面 × 一致，隐藏到托盘（仅主窗口激活时生效，不影响贴片）
    Shortcut {
        sequence: "Ctrl+W"
        context: Qt.WindowShortcut
        onActivated: win.close()
    }

    Component.onCompleted: {
        selectFirstVisible()
    }

    Item {
        id: frame
        anchors.fill: parent
        anchors.margins: win.maximized ? 0 : 8

        // 两层圆角矩形模拟柔和投影：不让 MultiEffect 把整窗 UI 二次渲染到离屏纹理，避免文字发虚与滚动条重影
        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 2
            anchors.bottomMargin: -2
            radius: win.maximized ? 0 : 12
            color: "#000000"
            opacity: win.maximized ? 0 : 0.26
        }
        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 4
            anchors.bottomMargin: -4
            radius: win.maximized ? 0 : 14
            color: "#000000"
            opacity: win.maximized ? 0 : 0.14
        }

        Rectangle {
            id: card
            anchors.fill: parent
            radius: win.maximized ? 0 : 12
            color: th.listBg
            clip: true

            NoteListView {
                id: noteList
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.max(noteList.minWidth,
                                Math.min(win.listWidth, frame.width - 360))
                currentId: win.currentId
                onNoteSelected: function(id) { win.selectNote(id) }
                onViewChanged: win.selectFirstVisible()
                onCreateNoteRequested: win.createNote()
                onEmptyTrashRequested: {
                    noteModel.EmptyTrash()
                    win.selectFirstVisible()
                }
                onTogglePinRequested: function(id) {
                    editor.flushSave()
                    const note = noteModel.NoteById(id)
                    noteModel.SetPinned(id, !note.pinned)
                }
                onDeleteRequested: function(id) { win.deleteNote(id) }
                onRestoreRequested: function(id) {
                    editor.flushSave()
                    noteModel.SetDeleted(id, false)
                    win.selectFirstVisible()
                }
                onDeleteForeverRequested: function(id) { win.deleteNote(id) }
                onStickRequested: function(id, pos) { win.stickNote(id, pos) }
            }

            TopBar {
                id: topBar
                anchors.left: noteList.right
                anchors.right: parent.right
                anchors.top: parent.top
                height: 50
                onFormatMenuRequested: function(pos) { win.showFormatMenu(pos) }
                onSettingsRequested: function(pos) {
                    stylePopup.visible = false
                    settingsPopup.x = Math.max(4, frame.width - settingsPopup.width - 12)
                    settingsPopup.y = topBar.height + 4
                    settingsPopup.visible = true
                }
                onAddTodoBlock: win.addBlock("todo")
                onAddBulletBlock: win.addBlock("bullet")
                onAddOrderedBlock: win.addBlock("ordered")
            }

            NoteEditor {
                id: editor
                anchors.left: noteList.right
                anchors.right: parent.right
                anchors.top: topBar.bottom
                anchors.bottom: parent.bottom
                onToolShortcut: function(index) {
                    if (index === 1) {
                        win.showFormatMenu(Qt.point(0, 41))
                    } else if (index === 2) {
                        win.addBlock("todo")
                    } else if (index === 3) {
                        win.addBlock("bullet")
                    } else if (index === 4) {
                        win.addBlock("ordered")
                    }
                }
            }

            // 列表与编辑区之间的可拖动分隔条
            Rectangle {
                x: noteList.width - 1
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 2
                color: th.primary
                opacity: splitterMa.containsMouse || splitterMa.pressed ? 0.55 : 0.0
                z: 30
                Behavior on opacity { NumberAnimation { duration: 120 } }
            }

            MouseArea {
                id: splitterMa
                x: noteList.width
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 6
                z: 31
                hoverEnabled: true
                cursorShape: Qt.SplitHCursor
                property real pressOffset: 0
                onPressed: function(mouse) {
                    if (mouse.button === Qt.LeftButton) {
                        pressOffset = mapToItem(frame, mouse.x, mouse.y).x - noteList.width
                        mouse.accepted = true
                    }
                }
                onPositionChanged: function(mouse) {
                    if (pressed) {
                        const maxW = Math.max(noteList.minWidth, frame.width - 360)
                        const desired = mapToItem(frame, mouse.x, mouse.y).x - pressOffset
                        win.listWidth = Math.max(noteList.minWidth,
                                                 Math.min(maxW, Math.round(desired)))
                    }
                }
            }
        }

        MouseArea {
            id: styleMask
            anchors.fill: parent
            z: 55
            visible: stylePopup.visible
            onClicked: stylePopup.visible = false
        }

        StylePopup {
            id: stylePopup
            z: 60
            visible: false
            onHeadingPicked: function(level) {
                editor.setHeadingAtFocused(level)
                stylePopup.visible = false
            }
            onTextColorPicked: function(color) {
                editor.setTextColorAtFocused(color)
                stylePopup.visible = false
            }
            onBgColorPicked: function(color) {
                editor.setBgColorAtFocused(color)
                stylePopup.visible = false
            }
            onBoldPicked: {
                editor.toggleBoldAtFocused()
                stylePopup.visible = false
            }
            onStrikePicked: {
                editor.toggleStrikeAtFocused()
                stylePopup.visible = false
            }
            onDividerPicked: {
                editor.insertDividerAtFocused()
                stylePopup.visible = false
            }
        }

        MouseArea {
            id: settingsMask
            anchors.fill: parent
            z: 56
            visible: settingsPopup.visible
            onClicked: settingsPopup.visible = false
        }

        SettingsPopup {
            id: settingsPopup
            z: 61
            visible: false
        }
    }

    // 四个角的缩放热区，贴窗口外边缘，不遮挡顶部按钮
    component FsResizeCorner: MouseArea {
        property int edges: 0
        width: 16
        height: 16
        z: 40
        enabled: !win.maximized
        hoverEnabled: true
        cursorShape: {
            if ((edges & Qt.LeftEdge) && (edges & Qt.TopEdge)) return Qt.SizeFDiagCursor
            if ((edges & Qt.RightEdge) && (edges & Qt.BottomEdge)) return Qt.SizeFDiagCursor
            return Qt.SizeBDiagCursor
        }
        onPressed: function(mouse) {
            if (mouse.button === Qt.LeftButton && !win.maximized)
                win.startSystemResize(edges)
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
