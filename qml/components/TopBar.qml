import QtQuick
import QtQuick.Controls
import QtQuick.Window

Rectangle {
    id: root
    color: th.toolbarBg
    property bool editorEnabled: !noteModel.showTrash
    signal formatMenuRequested(var pos)
    signal settingsRequested(var pos)
    signal addTodoBlock()
    signal addBulletBlock()
    signal addOrderedBlock()

    Theme { id: th }

    function focusSearch() {
        searchField.forceActiveFocus()
        searchField.selectAll()
    }

    // 仅主窗口激活时生效，不影响贴片窗口
    Shortcut {
        sequence: "Ctrl+F"
        context: Qt.WindowShortcut
        onActivated: root.focusSearch()
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: th.divider
    }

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
        anchors.leftMargin: 14
        spacing: 4

        FsToolButton {
            id: formatBtn
            textLabel: "Aa"
            tip: "字体与段落样式 (Alt+1)"
            isEnabled: root.editorEnabled
            onClicked: root.formatMenuRequested(Qt.point(formatBtn.x, formatBtn.y + formatBtn.height))
        }
        FsToolButton {
            icon: "qrc:/icons/checklist.svg"
            tip: "待办复选框 (Alt+2)"
            isEnabled: root.editorEnabled
            onClicked: root.addTodoBlock()
        }
        FsToolButton {
            icon: "qrc:/icons/list.svg"
            tip: "无序列表 (Alt+3)"
            isEnabled: root.editorEnabled
            onClicked: root.addBulletBlock()
        }
        FsToolButton {
            icon: "qrc:/icons/ordered.svg"
            tip: "有序列表 (Alt+4)"
            isEnabled: root.editorEnabled
            onClicked: root.addOrderedBlock()
        }
    }

    Row {
        anchors.right: winButtons.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6

        Rectangle {
            width: 196
            height: 32
            radius: 7
            color: "#26262A"
            Image {
                anchors.left: parent.left
                anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 15
                height: 15
                source: "qrc:/icons/search.svg"
                opacity: 0.7
            }
            TextField {
                id: searchField
                anchors.left: parent.left
                anchors.leftMargin: 32
                anchors.right: parent.right
                anchors.rightMargin: 28
                anchors.verticalCenter: parent.verticalCenter
                height: 30
                padding: 0
                color: th.text
                placeholderText: "搜索"
                placeholderTextColor: th.faint
                font.family: th.mainFont.family
                font.pixelSize: 13
                background: Item {}
                onTextChanged: noteModel.searchText = text
                Keys.onEscapePressed: {
                    if (text !== "") {
                        text = ""
                    } else {
                        focus = false
                    }
                }
            }
            Image {
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: 14
                height: 14
                source: "qrc:/icons/close.svg"
                visible: searchField.text !== ""
                opacity: clearMa.containsMouse ? 0.9 : 0.55
                MouseArea {
                    id: clearMa
                    anchors.fill: parent
                    anchors.margins: -3
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        searchField.text = ""
                        searchField.forceActiveFocus()
                    }
                }
            }
        }

        FsToolButton {
            id: settingsBtn
            icon: "qrc:/icons/settings.svg"
            tip: "设置 · 开机启动 / 数据目录"
            onClicked: root.settingsRequested(Qt.point(settingsBtn.x, settingsBtn.y + settingsBtn.height))
        }
    }

    Row {
        id: winButtons
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        FsWinButton {
            icon: "qrc:/icons/minimize.svg"
            onClicked: Window.window.showMinimized()
        }
        FsWinButton {
            icon: Window.window.maximized ? "qrc:/icons/restore.svg" : "qrc:/icons/maximize.svg"
            onClicked: Window.window.toggleMaximize()
        }
        FsWinButton {
            icon: "qrc:/icons/close.svg"
            danger: true
            onClicked: Window.window.close()
        }
    }

    component FsToolButton: Item {
        id: btn
        property string icon: ""
        property string textLabel: ""
        property string tip: ""
        property bool highlighted: false
        property bool isEnabled: true
        signal clicked()
        width: textLabel !== "" ? 36 : 32
        height: 32

        Rectangle {
            anchors.fill: parent
            radius: 7
            color: btn.highlighted ? th.primary : (ma.containsMouse ? th.card : "transparent")
            Behavior on color { ColorAnimation { duration: 110 } }
            opacity: btn.isEnabled ? 1 : 0.35
        }
        Image {
            anchors.centerIn: parent
            width: 18
            height: 18
            source: btn.icon
            visible: btn.icon !== ""
            opacity: btn.isEnabled ? 1 : 0.35
        }
        Label {
            anchors.centerIn: parent
            text: btn.textLabel
            color: th.text
            font.family: th.mainFont.family
            font.pixelSize: 13
            font.bold: true
            visible: btn.textLabel !== ""
            opacity: btn.isEnabled ? 1 : 0.35
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            enabled: btn.isEnabled
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
        ToolTip {
            visible: btn.isEnabled && ma.containsMouse && btn.tip !== ""
            text: btn.tip
            delay: 450
        }
    }

    component FsWinButton: Item {
        id: wbtn
        property string icon: ""
        property bool danger: false
        signal clicked()
        width: 32
        height: 32

        Rectangle {
            anchors.fill: parent
            radius: 7
            color: ma.containsMouse ? (wbtn.danger ? th.danger : th.card) : "transparent"
            Behavior on color { ColorAnimation { duration: 110 } }
        }
        Image {
            anchors.centerIn: parent
            width: 14
            height: 14
            source: wbtn.icon
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: wbtn.clicked()
        }
    }
}
