import QtQuick

QtObject {
    readonly property color sidebar: "#101012"
    readonly property color listBg: "#19191C"
    readonly property color editorBg: "#1E1E21"
    readonly property color toolbarBg: "#1B1B1E"
    readonly property color card: "#2C2C31"
    readonly property color hover: "#252529"
    readonly property color border: "#2C2C31"
    readonly property color divider: "#2A2A2E"
    readonly property color primary: "#2E7CF6"
    readonly property color primaryHover: "#4590FF"
    readonly property color text: "#F2F2F5"
    readonly property color subtext: "#A8A8B3"
    readonly property color faint: "#7C7C88"
    readonly property color danger: "#E5534B"
    readonly property font mainFont: Qt.font({
        family: appFonts.effectiveFamily,
        weight: appFonts.bodyWeight,
        pixelSize: 13,
        hintingPreference: appFonts.hintingPreference
    })
}
