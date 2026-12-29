import QtQuick
import QtQuick.Controls
import QtQuick.Window

Rectangle {
    id: root
    color: th.listBg
    property int currentId: -1
    property bool menuOpen: false
    property int menuNoteId: -1
    property bool menuPinned: false
    property int menuX: 0
    property int menuY: 0
    property string searchQuery: ""
    property int sortMode: noteModel.sortMode
    property bool sortMenuOpen: false
    property int sortMenuX: 12
    property int sortMenuY: 60
    readonly property color matchColor: "#FFD479"
    readonly property bool listNeedsScroll: listView.contentHeight > listView.height + 1
    // 最小宽度以单个「月-日 时:分」完整可见为准（含缩略图右侧预留）
    readonly property int minWidth: Math.ceil(16 + timeMeasure.implicitWidth + 78) + 4

    Text {
        id: timeMeasure
        visible: false
        text: "12-28 16:58"
        font.family: th.mainFont.family
        font.pixelSize: 11
        font.weight: th.mainFont.weight
    }
    signal noteSelected(int id)
    signal viewChanged()
    signal createNoteRequested()
    signal emptyTrashRequested()
    signal togglePinRequested(int id)
    signal deleteRequested(int id)
    signal restoreRequested(int id)
    signal deleteForeverRequested(int id)
    signal stickRequested(int id, var pos)

    Theme { id: th }

    Connections {
        target: noteModel
        function onSearchChanged() {
            root.searchQuery = noteModel.searchText.trim()
        }
        function onSortModeChanged() {
            root.sortMode = noteModel.sortMode
        }
    }
    Component.onCompleted: {
        root.searchQuery = noteModel.searchText.trim()
        root.sortMode = noteModel.sortMode
    }

    function openSortMenu(localX, localY) {
        root.menuOpen = false
        sortMenuX = Math.max(4, Math.min(localX, root.width - 120 - 6))
        sortMenuY = Math.max(4, Math.min(localY, root.height - 76 - 6))
        sortMenuOpen = true
    }

    function showMenu(id, pinned, localX, localY) {
        root.sortMenuOpen = false
        menuNoteId = id
        menuPinned = pinned
        menuX = Math.max(4, Math.min(localX, root.width - contextMenu.width - 6))
        menuY = Math.max(4, Math.min(localY, root.height - contextMenu.height - 6))
        menuOpen = true
    }

    function escapeHtml(s) {
        return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }

    function escapeRe(s) {
        return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
    }

    // 把查询词按空格拆成多个关键字，全部命中处用暖黄加粗标出（大小写不敏感）
    function highlighted(text) {
        const src = text || ""
        const query = root.searchQuery
        if (query === "" || src === "") {
            return escapeHtml(src)
        }
        const tokens = query.split(/\s+/).filter(function(t) { return t.length > 0 })
        if (tokens.length === 0) {
            return escapeHtml(src)
        }
        const re = new RegExp(tokens.map(escapeRe).join("|"), "gi")
        let out = ""
        let last = 0
        let m
        while ((m = re.exec(src)) !== null) {
            if (m[0].length === 0) {
                re.lastIndex++
                continue
            }
            out += escapeHtml(src.slice(last, m.index))
            out += '<b><font color="' + root.matchColor + '">' + escapeHtml(m[0]) + '</font></b>'
            last = m.index + m[0].length
        }
        out += escapeHtml(src.slice(last))
        return out
    }

    Rectangle {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 1
        color: th.divider
    }

    Item {
        id: header
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 50

        MouseArea {
            anchors.fill: parent
            onPressed: function(mouse) {
                if (mouse.button === Qt.LeftButton) {
                    Window.window.startSystemMove()
                }
            }
            onDoubleClicked: Window.window.toggleMaximize()
        }

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 12
            spacing: 4

            FsViewTab {
                icon: "qrc:/icons/notes.svg"
                label: "全部"
                count: noteModel.activeCount
                active: !noteModel.showTrash
                onClicked: {
                    noteModel.showTrash = false
                    root.viewChanged()
                }
            }
            FsViewTab {
                icon: "qrc:/icons/trash.svg"
                label: "废纸篓"
                count: noteModel.trashCount
                active: noteModel.showTrash
                onClicked: {
                    noteModel.showTrash = true
                    root.viewChanged()
                }
            }
        }

        Text {
            anchors.right: addBtn.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            visible: root.searchQuery !== "" && root.width >= root.minWidth + 40
            text: listView.count + " 条结果"
            color: th.faint
            font.family: th.mainFont.family
            font.pixelSize: 11
        }

        FsAddButton {
            id: addBtn
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.rightMargin: 14
            onClicked: root.createNoteRequested()
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: th.divider
        }
    }

    ListView {
        id: listView
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24
        model: noteModel
        clip: true
        spacing: 0
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 1800
        section.property: "section"
        section.criteria: ViewSection.FullString
        section.delegate: Item {
            width: listView.width
            height: section === "" ? 0 : 30

            Text {
                visible: section === "置顶"
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                text: section
                color: th.subtext
                font.family: th.mainFont.family
                font.pixelSize: 12
                font.bold: true
            }

            // 原「其他」分组标题改为「最近创建 / 最近编辑」排序选择框
            Item {
                id: sortBox
                visible: section !== "" && section !== "置顶"
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 92
                height: 26

                Rectangle {
                    anchors.fill: parent
                    radius: 5
                    color: sortMa.containsMouse || root.sortMenuOpen ? th.hover : "transparent"
                }
                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Text {
                        text: root.sortMode === 1 ? "最近编辑" : "最近创建"
                        color: th.subtext
                        font.family: th.mainFont.family
                        font.pixelSize: 12
                    }
                    Text {
                        text: "▾"
                        color: th.faint
                        font.family: th.mainFont.family
                        font.pixelSize: 10
                    }
                }
                MouseArea {
                    id: sortMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const p = sortBox.mapToItem(root, 0, sortBox.height + 2)
                        if (root.sortMenuOpen) {
                            root.sortMenuOpen = false
                        } else {
                            root.openSortMenu(p.x, p.y)
                        }
                    }
                }
            }
        }
        delegate: Item {
            width: listView.width
            height: 78

            Rectangle {
                id: rowCard
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                radius: 6
                color: selected ? th.card : (ma.containsMouse ? th.hover : "transparent")
                Behavior on color { ColorAnimation { duration: 120 } }

                property bool selected: root.currentId === model.noteId
                property bool hasThumb: model.thumbnail !== ""

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: 8
                    anchors.leftMargin: 8
                    anchors.rightMargin: parent.hasThumb ? 70 : 8
                    spacing: 4

                    Text {
                        width: parent.width
                        text: root.highlighted(model.title !== "" ? model.title : "空便签")
                        textFormat: Text.StyledText
                        color: th.text
                        font.family: th.mainFont.family
                        font.pixelSize: 15
                        font.bold: true
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                    Text {
                        width: parent.width
                        text: root.highlighted(model.preview)
                        textFormat: Text.StyledText
                        visible: model.preview !== ""
                        height: visible ? implicitHeight : 0
                        color: th.subtext
                        font.family: th.mainFont.family
                        font.pixelSize: 13
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                }

                Text {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    anchors.leftMargin: 8
                    anchors.rightMargin: parent.hasThumb ? 70 : 8
                    text: model.shortTime
                    color: th.faint
                    font.family: th.mainFont.family
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }

                Rectangle {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 54
                    height: 54
                    visible: parent.hasThumb
                    border.color: th.divider
                    border.width: 1
                    Image {
                        anchors.fill: parent
                        source: model.thumbnail
                        fillMode: Image.PreserveAspectCrop
                        cache: false
                    }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 16
                anchors.rightMargin: rowCard.hasThumb ? 78 : 16
                height: 1
                color: th.divider
                visible: root.currentId !== model.noteId
            }

            MouseArea {
                id: ma
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: function(mouse) {
                    if (mouse.button === Qt.RightButton) {
                        const p = mapToItem(root, mouse.x, mouse.y)
                        root.showMenu(model.noteId, model.pinned, p.x, p.y)
                    } else {
                        root.noteSelected(model.noteId)
                    }
                }
                onDoubleClicked: function(mouse) {
                    if (mouse.button === Qt.LeftButton) {
                        root.stickRequested(model.noteId, ma.mapToGlobal(mouse.x, mouse.y))
                    }
                }
            }

            // 悬停时间行查看完整创建/编辑时间（含年份），不拦截点击
            MouseArea {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 16
                anchors.rightMargin: rowCard.hasThumb ? 78 : 16
                anchors.bottomMargin: 4
                height: 20
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                ToolTip.text: "创建 " + model.createdAt + "\n编辑 " + model.updatedAt
                ToolTip.visible: containsMouse
                ToolTip.delay: 600
            }
        }
    }

    ScrollBar {
        id: listBar
        anchors.top: listView.top
        anchors.topMargin: 6
        anchors.bottom: listView.bottom
        anchors.bottomMargin: 6
        anchors.right: listView.right
        orientation: Qt.Vertical
        width: 5
        padding: 0
        policy: ScrollBar.AsNeeded
        visible: root.listNeedsScroll
        enabled: root.listNeedsScroll
        size: listView.visibleArea.heightRatio
        minimumSize: 0.08

        Binding {
            target: listBar
            property: "position"
            value: listView.visibleArea.yPosition
            when: !listBar.pressed
        }
        onPositionChanged: {
            if (pressed) {
                listView.contentY = position * Math.max(0, listView.contentHeight - listView.height)
            }
        }
        contentItem: Rectangle {
            implicitWidth: 3
            implicitHeight: 24
            radius: 1.5
            color: th.faint
            opacity: root.listNeedsScroll ? 0.65 : 0.0
        }
        background: Rectangle {
            implicitWidth: 5
            color: "transparent"
        }
    }

    Label {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -10
        visible: listView.count === 0
        text: {
            if (root.searchQuery !== "") {
                return noteModel.showTrash ? "废纸篓中没有匹配的便签" : "没有匹配的便签"
            }
            return noteModel.showTrash ? "废纸篓是空的" : "还没有便签，点击 + 新建"
        }
        color: th.faint
        font.family: th.mainFont.family
        font.pixelSize: 12
    }

    Item {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 10
        width: 24
        height: 24
        visible: noteModel.showTrash && noteModel.trashCount > 0

        Rectangle {
            anchors.fill: parent
            radius: 6
            color: clearMa.containsMouse ? th.hover : "transparent"
        }
        Image {
            anchors.centerIn: parent
            width: 18
            height: 18
            source: "qrc:/icons/broom.svg"
        }
        Rectangle {
            anchors.bottom: parent.top
            anchors.bottomMargin: 6
            anchors.right: parent.right
            width: clearHintText.implicitWidth + 16
            height: 24
            radius: 5
            color: "#292A2D"
            border.color: "#4A4946"
            border.width: 1
            visible: clearMa.containsMouse
            z: 5
            Text {
                id: clearHintText
                anchors.centerIn: parent
                text: "清空废纸篓"
                color: "#E8E8EC"
                font.family: th.mainFont.family
                font.pixelSize: 12
            }
        }
        MouseArea {
            id: clearMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.emptyTrashRequested()
        }
    }

    MouseArea {
        anchors.fill: parent
        visible: root.menuOpen || root.sortMenuOpen
        z: 40
        onClicked: {
            root.menuOpen = false
            root.sortMenuOpen = false
        }
    }

    Rectangle {
        id: sortMenu
        x: root.sortMenuX
        y: root.sortMenuY
        width: 120
        height: 76
        radius: 9
        color: "#29292D"
        border.color: th.divider
        border.width: 1
        visible: root.sortMenuOpen
        z: 42

        Column {
            anchors.fill: parent
            anchors.margins: 4
            spacing: 2

            FsSortRow {
                width: parent.width
                label: "最近创建"
                selected: root.sortMode === 0
                onClicked: {
                    root.sortMenuOpen = false
                    noteModel.sortMode = 0
                }
            }
            FsSortRow {
                width: parent.width
                label: "最近编辑"
                selected: root.sortMode === 1
                onClicked: {
                    root.sortMenuOpen = false
                    noteModel.sortMode = 1
                }
            }
        }
    }

    component FsSortRow: Item {
        id: srow
        property string label: ""
        property bool selected: false
        signal clicked()
        height: 32

        Rectangle {
            anchors.fill: parent
            radius: 6
            color: sma.containsMouse ? th.hover : "transparent"
        }
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: srow.label
            color: srow.selected ? th.primaryHover : th.text
            font.family: th.mainFont.family
            font.pixelSize: 13
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            visible: srow.selected
            text: "✓"
            color: th.primaryHover
            font.family: th.mainFont.family
            font.pixelSize: 13
        }
        MouseArea {
            id: sma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: srow.clicked()
        }
    }

    Rectangle {
        id: contextMenu
        x: root.menuX
        y: root.menuY
        width: 140
        height: 76
        radius: 9
        color: "#29292D"
        border.color: th.divider
        border.width: 1
        visible: root.menuOpen
        z: 41

        Column {
            anchors.fill: parent
            anchors.margins: 4
            spacing: 2

            FsMenuRow {
                width: parent.width
                label: noteModel.showTrash ? "还原" : (root.menuPinned ? "取消置顶" : "置顶")
                onClicked: {
                    root.menuOpen = false
                    if (noteModel.showTrash) {
                        root.restoreRequested(root.menuNoteId)
                    } else {
                        root.togglePinRequested(root.menuNoteId)
                    }
                }
            }
            FsMenuRow {
                width: parent.width
                label: noteModel.showTrash ? "彻底删除" : "删除"
                danger: noteModel.showTrash
                onClicked: {
                    root.menuOpen = false
                    if (noteModel.showTrash) {
                        root.deleteForeverRequested(root.menuNoteId)
                    } else {
                        root.deleteRequested(root.menuNoteId)
                    }
                }
            }
        }
    }

    component FsMenuRow: Item {
        id: row
        property string label: ""
        property bool danger: false
        signal clicked()
        height: 32

        Rectangle {
            anchors.fill: parent
            radius: 6
            color: ma.containsMouse ? th.hover : "transparent"
        }
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: row.label
            color: row.danger ? th.danger : th.text
            font.family: th.mainFont.family
            font.pixelSize: 13
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.clicked()
        }
    }

    component FsViewTab: Item {
        id: tab
        property string icon: ""
        property string label: ""
        property int count: 0
        property bool active: false
        signal clicked()
        width: 90
        height: 32

        Rectangle {
            anchors.fill: parent
            radius: 7
            color: tab.active ? th.card : (ma.containsMouse ? th.hover : "transparent")
            Behavior on color { ColorAnimation { duration: 120 } }
        }
        Row {
            anchors.centerIn: parent
            spacing: 5
            Image {
                anchors.verticalCenter: parent.verticalCenter
                width: 15
                height: 15
                source: tab.icon
                opacity: tab.active ? 1 : 0.7
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: tab.label
                color: tab.active ? th.text : th.subtext
                font.family: th.mainFont.family
                font.pixelSize: 13
                font.bold: tab.active
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: tab.count > 0 ? String(tab.count) : ""
                color: th.faint
                font.family: th.mainFont.family
                font.pixelSize: 11
            }
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tab.clicked()
        }
    }

    component FsAddButton: Item {
        id: addBtn
        property bool isEnabled: !noteModel.showTrash
        signal clicked()
        width: 32
        height: 32

        Rectangle {
            anchors.fill: parent
            radius: 7
            color: ma.containsMouse ? th.hover : "transparent"
            Behavior on color { ColorAnimation { duration: 110 } }
            opacity: addBtn.isEnabled ? 1 : 0.3
        }
        Image {
            anchors.centerIn: parent
            width: 18
            height: 18
            source: "qrc:/icons/plus.svg"
            opacity: addBtn.isEnabled ? (ma.containsMouse ? 1 : 0.7) : 0.3
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            enabled: addBtn.isEnabled
            cursorShape: Qt.PointingHandCursor
            onClicked: addBtn.clicked()
        }
    }
}
