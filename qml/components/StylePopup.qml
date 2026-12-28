import QtQuick
import "."

// 极简行样式面板：标题级别 + 加粗/删除线/分割线 + 字体颜色 + 背景颜色
Rectangle {
    id: popup
    property int currentHeading: 0
    property string currentTextColor: ""
    property string currentBgColor: ""
    property bool currentBold: false
    property bool currentStrike: false
    signal headingPicked(int level)
    signal textColorPicked(string color)
    signal bgColorPicked(string color)
    signal boldPicked()
    signal strikePicked()
    signal dividerPicked()

    // 默认（无格式）/ 红 / 黄 / 绿
    readonly property var textColors: [
        { value: "" }, { value: "#FF9B9B" }, { value: "#FFD479" }, { value: "#8FE0A8" }
    ]
    readonly property var bgColors: [
        { value: "" }, { value: "#6E3A3A" }, { value: "#615A30" }, { value: "#305441" }
    ]

    width: 136
    height: 28 * 4 + 3 * 2 + 10
    radius: 9
    color: "#292A2D"
    border.color: "#4A4946"
    border.width: 1

    Theme { id: th }

    Column {
        anchors.fill: parent
        anchors.margins: 6
        spacing: 3

        Item {
            width: parent.width
            height: 28

            Image {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 15
                height: 15
                source: "qrc:/icons/text.svg"
                opacity: 0.7
            }
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater {
                    model: [
                        { mark: "T", size: 13, level: 0 },
                        { mark: "H₁", size: 12, level: 1 },
                        { mark: "H₂", size: 12, level: 2 },
                        { mark: "H₃", size: 11, level: 3 }
                    ]
                    FsHeadingBtn {
                        mark: modelData.mark
                        markSize: modelData.size
                        selected: popup.currentHeading === modelData.level
                        onClicked: popup.headingPicked(modelData.level)
                    }
                }
            }
        }

        FsColorRow {
            iconSource: "qrc:/icons/color.svg"
            colors: popup.textColors
            current: popup.currentTextColor
            onPicked: function(color) { popup.textColorPicked(color) }
        }
        FsColorRow {
            iconSource: "qrc:/icons/bgcolor.svg"
            colors: popup.bgColors
            current: popup.currentBgColor
            onPicked: function(color) { popup.bgColorPicked(color) }
        }

        Item {
            width: parent.width
            height: 28

            Image {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 15
                height: 15
                source: "qrc:/icons/text.svg"
                opacity: 0.7
            }
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                FsFormatBtn {
                    mark: "B"
                    boldMark: true
                    selected: popup.currentBold
                    onClicked: popup.boldPicked()
                }
                FsFormatBtn {
                    mark: "S"
                    strikeMark: true
                    selected: popup.currentStrike
                    onClicked: popup.strikePicked()
                }
                FsFormatBtn {
                    ruleMark: true
                    onClicked: popup.dividerPicked()
                }
            }
        }
    }

    component FsHeadingBtn: Item {
        id: hbtn
        property string mark: ""
        property int markSize: 12
        property bool selected: false
        signal clicked()
        width: 21
        height: 21
        Rectangle {
            anchors.centerIn: parent
            width: 19
            height: 19
            radius: 4
            color: hbtn.selected ? "#3D3E44" : (ma.containsMouse ? "#3A3A3E" : "transparent")
            border.color: hbtn.selected ? "#F2F2F5" : "#55555A"
            border.width: hbtn.selected ? 1.5 : 1
        }
        Text {
            anchors.centerIn: parent
            text: hbtn.mark
            color: "#E8E8EC"
            font.family: "Times New Roman, Georgia"
            font.pixelSize: hbtn.markSize
            font.bold: true
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: hbtn.clicked()
        }
    }

    component FsFormatBtn: Item {
        id: fbtn
        property string mark: ""
        property bool boldMark: false
        property bool strikeMark: false
        property bool ruleMark: false
        property bool selected: false
        signal clicked()
        width: 21
        height: 21
        Rectangle {
            anchors.centerIn: parent
            width: 19
            height: 19
            radius: 4
            color: fbtn.selected ? "#3D3E44" : (fma.containsMouse ? "#3A3A3E" : "transparent")
            border.color: fbtn.selected ? "#F2F2F5" : "#55555A"
            border.width: fbtn.selected ? 1.5 : 1
        }
        Text {
            anchors.centerIn: parent
            visible: !fbtn.ruleMark
            text: fbtn.mark
            color: "#E8E8EC"
            font.family: "Times New Roman, Georgia"
            font.pixelSize: 13
            font.bold: fbtn.boldMark
        }
        Rectangle {
            anchors.centerIn: parent
            visible: fbtn.strikeMark
            width: 11
            height: 1.4
            color: "#E8E8EC"
        }
        Rectangle {
            anchors.centerIn: parent
            visible: fbtn.ruleMark
            width: 13
            height: 1.6
            color: "#E8E8EC"
        }
        MouseArea {
            id: fma
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: fbtn.clicked()
        }
    }

    component FsColorRow: Item {
        id: crow
        property string iconSource: ""
        property var colors: []
        property string current: ""
        signal picked(string color)
        width: parent.width
        height: 28

        Image {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 15
            height: 15
            source: crow.iconSource
            opacity: 0.7
        }
        Row {
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            Repeater {
                model: crow.colors
                Item {
                    width: 21
                    height: 21
                    Rectangle {
                        anchors.centerIn: parent
                        width: 19
                        height: 19
                        radius: 4
                        color: modelData.value !== "" ? modelData.value : "#3A3A3E"
                        border.color: crow.current === modelData.value ? "#F2F2F5" : "#55555A"
                        border.width: crow.current === modelData.value ? 1.5 : 1
                        Rectangle {
                            visible: modelData.value === ""
                            anchors.centerIn: parent
                            width: 11
                            height: 1.5
                            rotation: -45
                            color: "#9A9AA4"
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: crow.picked(modelData.value)
                    }
                }
            }
        }
    }
}
