import QtQuick
import QtQuick.Controls

// 快捷键一览：F1 在主界面或任意贴片中呼出，Esc / 点击遮罩 / × 关闭
Item {
    id: root
    visible: false
    z: 100

    Theme { id: th }

    readonly property var sections: [
        { title: "全局（任意窗口）", items: [
            ["Ctrl+Space", "在鼠标位置新建贴片"]
        ]},
        { title: "编辑（主界面 / 贴片）", items: [
            ["Alt+1", "字体与段落样式 Aa"],
            ["Alt+2", "待办复选框"],
            ["Alt+3", "无序列表"],
            ["Alt+4", "有序列表"],
            ["Ctrl+B", "加粗选中文字 / 当前行"],
            ["Ctrl+Shift+X", "删除线"],
            ["Ctrl+V", "粘贴图片"],
            ["Ctrl+Z / Ctrl+Y", "撤销 / 重做"],
            ["Tab / Shift+Tab", "增减缩进"]
        ]},
        { title: "主界面", items: [
            ["Ctrl+F", "聚焦搜索"],
            ["Esc", "清空搜索"],
            ["Ctrl+D", "删除当前便签（无确认框）"],
            ["拖动分隔条", "调整列表宽度"],
            ["右上角 ×", "隐藏到托盘（程序常驻）"]
        ]},
        { title: "贴片", items: [
            ["Alt+5", "便签颜色"],
            ["Alt+M", "回到主界面"],
            ["Ctrl+W", "关闭贴片"]
        ]},
        { title: "帮助", items: [
            ["F1", "显示 / 隐藏快捷键一览"],
            ["Esc", "关闭本面板"]
        ]}
    ]

    function toggle() { root.visible = !root.visible }
    function close() { root.visible = false }

    Shortcut {
        sequence: "F1"
        context: Qt.WindowShortcut
        onActivated: root.toggle()
    }
    Shortcut {
        sequence: "Esc"
        context: Qt.WindowShortcut
        enabled: root.visible
        onActivated: root.close()
    }

    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: 0.42
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.ArrowCursor
            onClicked: root.close()
        }
    }

    Rectangle {
        id: panel
        anchors.centerIn: parent
        width: Math.min(456, Math.max(240, root.width - 24))
        height: Math.min(620, Math.max(200, root.height - 24))
        radius: 12
        color: "#232327"
        border.color: "#3A3A42"
        border.width: 1

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 44
            radius: 12
            color: "#29292E"

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                text: "快捷键一览"
                color: th.text
                font.family: th.mainFont.family
                font.pixelSize: 15
                font.bold: true
            }

            Item {
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26

                Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: closeMa.containsMouse ? th.hover : "transparent"
                }
                Text {
                    anchors.centerIn: parent
                    text: "×"
                    color: th.subtext
                    font.family: th.mainFont.family
                    font.pixelSize: 18
                }
                MouseArea {
                    id: closeMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.close()
                }
            }
        }

        Flickable {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 44
            anchors.bottom: parent.bottom
            contentWidth: width
            contentHeight: contentCol.implicitHeight + 24
            clip: true
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: contentCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 14
                spacing: 4

                Repeater {
                    model: root.sections
                    Column {
                        id: sec
                        width: parent.width
                        property string titleText: modelData.title
                        spacing: 2

                        Text {
                            text: sec.titleText
                            color: th.faint
                            font.family: th.mainFont.family
                            font.pixelSize: 11
                            font.bold: true
                        }
                        Repeater {
                            model: modelData.items
                            Row {
                                width: parent.width
                                height: 24
                                spacing: 10

                                Rectangle {
                                    width: 140
                                    height: 21
                                    anchors.verticalCenter: parent.verticalCenter
                                    radius: 5
                                    color: "#2F2F35"
                                    border.color: "#3E3E47"
                                    border.width: 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData[0]
                                        color: "#F2F2F5"
                                        font.family: th.mainFont.family
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }
                                Text {
                                    width: parent.width - 150
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData[1]
                                    color: th.subtext
                                    font.family: th.mainFont.family
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        Item { width: 1; height: 6 }
                    }
                }
            }
        }
    }
}
