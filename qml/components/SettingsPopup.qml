import QtQuick
import QtQuick.Controls
import "."

// 绿色便携版设置：开机启动 + 界面字体（仅选择系统已安装字体）+ 数据目录入口
// 根 Item 在下拉展开时扩大命中区域，避免下拉浮层超出面板几何后点不到
Item {
    id: popup
    width: 286
    height: fontMenuOpen ? 520 : 266

    property bool fontMenuOpen: false
    // 字体列表只在弹窗创建时枚举一次，打开与滚动不再查询系统字体表
    property var allFonts: [""].concat(appFonts.chineseFamilies())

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
        width: 286
        height: 266
        radius: 9
        color: "#292A2D"
        border.color: "#4A4946"
        border.width: 1

        Column {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 9

            Item {
                width: parent.width
                height: 18
                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "设置"
                    color: th.text
                    font.family: th.mainFont.family
                    font.pixelSize: 13
                    font.bold: true
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 58
                    height: 17
                    radius: 4
                    color: "#35363A"
                    Text {
                        anchors.centerIn: parent
                        text: "绿色便携版"
                        color: th.subtext
                        font.family: th.mainFont.family
                        font.pixelSize: 9
                    }
                }
            }

            Item {
                width: parent.width
                height: 36
                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "开机启动"
                    color: th.text
                    font.family: th.mainFont.family
                    font.pixelSize: 12
                }
                Rectangle {
                    id: toggle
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

            Text {
                width: parent.width
                text: "随 Windows 登录自动运行（使用启动快捷方式，不写注册表）"
                color: th.faint
                font.family: th.mainFont.family
                font.pixelSize: 10
                wrapMode: Text.Wrap
            }

            Rectangle {
                width: parent.width
                height: 1
                color: th.divider
            }

            Item {
                id: fontRow
                width: parent.width
                height: 34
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

            Text {
                width: parent.width
                text: !appFonts.installed
                      ? "本机未安装「" + appFonts.fontFamily + "」，暂用 " + appFonts.effectiveFamily
                      : "需先在系统中安装字体，此处仅选择；切换立即生效"
                color: appFonts.installed ? th.faint : "#E5A93C"
                font.family: th.mainFont.family
                font.pixelSize: 10
                wrapMode: Text.Wrap
            }

            Rectangle {
                width: parent.width
                height: 1
                color: th.divider
            }

            Item {
                width: parent.width
                height: 34
                Text {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    text: "数据目录"
                    color: th.text
                    font.family: th.mainFont.family
                    font.pixelSize: 12
                }
                Text {
                    anchors.right: parent.right
                    anchors.top: parent.top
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
                Text {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    text: appPaths.dataDir()
                    color: th.faint
                    font.family: th.mainFont.family
                    font.pixelSize: 10
                    elide: Text.ElideMiddle
                }
            }
        }
    }

    // 字体下拉浮层：作为根 Item 直接子项，不超出根几何，鼠标可正常命中所有项
    Rectangle {
        id: fontDropdown
        visible: fontMenuOpen
        z: 2
        width: 258
        height: 232
        x: 14
        y: 14 + fontRow.y + fontBtn.y + fontBtn.height + 4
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
