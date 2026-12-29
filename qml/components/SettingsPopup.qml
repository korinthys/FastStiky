import QtQuick
import QtQuick.Controls
import "."

// 紧凑设置面板：开机启动、界面字体、数据目录与快捷键一览
// 根 Item 在下拉展开时覆盖浮层几何，避免下拉超出面板后点不到
Item {
    id: popup
    width: 272
    height: Math.max(panel.height, fontDropdown.y + fontDropdown.height + 8)

    property bool fontMenuOpen: false
    // 字体列表只在弹窗创建时枚举一次，打开与滚动不再查询系统字体表
    property var allFonts: [""].concat(appFonts.chineseFamilies())

    readonly property var shortcutSections: [
        { title: "全局", items: [
            ["Ctrl+Space", "鼠标位置新建贴片"]
        ]},
        { title: "编辑", items: [
            ["Alt+1", "Aa 样式面板"],
            ["Alt+2 / 3 / 4", "复选框 / 无序 / 有序"],
            ["Ctrl+B", "加粗"],
            ["Ctrl+Shift+X", "删除线"],
            ["Ctrl+Shift+-", "分割线"],
            ["Ctrl+V", "粘贴图片或富文本"],
            ["Ctrl+Z / Y", "撤销 / 重做"],
            ["Tab / Shift+Tab", "列表换级 / 增减缩进"]
        ]},
        { title: "主界面", items: [
            ["Ctrl+F", "聚焦搜索"],
            ["Esc", "清空搜索"],
            ["Ctrl+D", "删除当前便签"],
            ["Ctrl+W", "关闭主界面 / 贴片"]
        ]},
        { title: "贴片", items: [
            ["Alt+5", "便签颜色"],
            ["Alt+M", "回到主界面"]
        ]}
    ]

    Theme { id: th }

    onVisibleChanged: {
        if (visible) {
            appPaths.refreshAutoStart()
        } else {
            fontMenuOpen = false
        }
    }

    Rectangle {
        id: panel
        width: 272
        height: contentCol.implicitHeight + 24
        radius: 9
        color: "#292A2D"
        border.color: "#4A4946"
        border.width: 1

        Column {
            id: contentCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 7

            Text {
                width: parent.width
                height: 20
                text: "设置"
                color: th.text
                font.family: th.mainFont.family
                font.pixelSize: 13
                font.bold: true
            }

            Item {
                width: parent.width
                height: 28
                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "开机启动"
                    color: th.text
                    font.family: th.mainFont.family
                    font.pixelSize: 12
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34
                    height: 18
                    radius: 9
                    color: appPaths.autoStart ? th.primary : "#45454B"
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Rectangle {
                        x: appPaths.autoStart ? 18 : 2
                        y: 2
                        width: 14
                        height: 14
                        radius: 7
                        color: "#FFFFFF"
                        Behavior on x { NumberAnimation { duration: 120 } }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: appPaths.autoStart = !appPaths.autoStart
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 1
                color: th.divider
            }

            Item {
                id: fontRow
                width: parent.width
                height: 28
                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "界面字体"
                    color: th.text
                    font.family: th.mainFont.family
                    font.pixelSize: 12
                }
                Rectangle {
                    id: fontBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 156
                    height: 26
                    radius: 5
                    color: fontMenuOpen ? th.hover : "#35363A"
                    border.color: th.divider
                    border.width: 1
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.right: parent.right
                        anchors.rightMargin: 18
                        anchors.verticalCenter: parent.verticalCenter
                        text: appFonts.fontFamily ? appFonts.fontFamily : "自动（推荐）"
                        color: appFonts.installed ? th.text : "#E5A93C"
                        font.family: th.mainFont.family
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        text: fontMenuOpen ? "▴" : "▾"
                        color: th.subtext
                        font.family: th.mainFont.family
                        font.pixelSize: 10
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: fontMenuOpen = !fontMenuOpen
                    }
                }
            }

            // 仅在所选字体缺失时提示；正常状态不占空间
            Text {
                width: parent.width
                visible: !appFonts.installed
                height: visible ? 16 : 0
                text: "未安装「" + appFonts.fontFamily + "」，暂用 " + appFonts.effectiveFamily
                color: "#E5A93C"
                font.family: th.mainFont.family
                font.pixelSize: 10
                elide: Text.ElideRight
            }

            Rectangle {
                width: parent.width
                height: 1
                color: th.divider
            }

            Item {
                width: parent.width
                height: 28
                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "数据目录"
                    color: th.text
                    font.family: th.mainFont.family
                    font.pixelSize: 12
                }
                Text {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: "打开文件夹"
                    color: th.primary
                    font.family: th.mainFont.family
                    font.pixelSize: 11
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -4
                        cursorShape: Qt.PointingHandCursor
                        onClicked: appPaths.openDataFolder()
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 1
                color: th.divider
            }

            Text {
                width: parent.width
                height: 18
                text: "快捷键"
                color: th.faint
                font.family: th.mainFont.family
                font.pixelSize: 11
                font.bold: true
            }

            Flickable {
                width: parent.width
                height: 268
                contentWidth: width
                contentHeight: shortcutsCol.implicitHeight
                clip: true
                flickableDirection: Flickable.VerticalFlick
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {
                    width: 5
                    policy: ScrollBar.AsNeeded
                }

                Column {
                    id: shortcutsCol
                    width: parent.width
                    spacing: 6

                    Repeater {
                        model: popup.shortcutSections
                        Column {
                            width: parent.width
                            spacing: 1
                            Text {
                                text: modelData.title
                                color: th.faint
                                font.family: th.mainFont.family
                                font.pixelSize: 10
                                font.bold: true
                            }
                            Repeater {
                                model: modelData.items
                                Row {
                                    width: parent.width
                                    height: 22
                                    spacing: 8
                                    Rectangle {
                                        width: 100
                                        height: 19
                                        anchors.verticalCenter: parent.verticalCenter
                                        radius: 4
                                        color: "#35363A"
                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData[0]
                                            color: "#F2F2F5"
                                            font.family: th.mainFont.family
                                            font.pixelSize: 10
                                        }
                                    }
                                    Text {
                                        width: parent.width - 108
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData[1]
                                        color: th.subtext
                                        font.family: th.mainFont.family
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // 字体下拉浮层：作为根 Item 直接子项，不超出根几何，鼠标可正常命中所有项
    Rectangle {
        id: fontDropdown
        visible: fontMenuOpen
        z: 2
        width: 248
        height: 232
        x: 12
        y: 12 + fontRow.y + fontBtn.y + fontBtn.height + 4
        radius: 8
        color: "#29292D"
        border.color: th.divider
        border.width: 1

        ListView {
            anchors.fill: parent
            anchors.margins: 4
            clip: true
            cacheBuffer: 60
            model: allFonts
            ScrollBar.vertical: ScrollBar {
                width: 6
                policy: ScrollBar.AsNeeded
            }
            delegate: Item {
                width: ListView.view.width
                height: 30
                Rectangle {
                    anchors.fill: parent
                    radius: 5
                    color: fma.containsMouse ? th.hover : "transparent"
                }
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData === "" ? "自动（推荐）" : modelData
                    color: (modelData === "" || appFonts.fontFamily === modelData)
                           ? th.primary : th.text
                    font.family: th.mainFont.family
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                MouseArea {
                    id: fma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        appFonts.setFontFamily(modelData)
                        fontMenuOpen = false
                    }
                }
            }
        }
    }
}
