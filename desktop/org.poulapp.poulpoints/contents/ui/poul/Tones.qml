import QtQuick

// Colours of the family: the same as PoulColors in poul_commun.
QtObject {
    property bool dark: false
    readonly property color navy: "#0B2559"
    readonly property color yellow: "#FFD04A"
    readonly property color background: dark ? "#101935" : "#FFFFFF"
    readonly property color text: dark ? "#F2F7FF" : navy
    readonly property color dim: dark ? "#B4C3E3" : "#4C5F87"
    readonly property color line: dark ? "#2C3A63" : "#D9E3F2"
    readonly property color header: dark ? "#0A2F6B" : "#BFE4FF"
    readonly property color headerInk: dark ? "#FFFFFF" : navy
    readonly property color edge: dark ? "#54B9FF" : navy
    readonly property color late: dark ? "#FF9D94" : "#B3261E"
    readonly property color good: dark ? "#9BE07A" : "#2E6B12"

    // The apps export their colours as ARGB integers.
    function solid(argb) {
        return Qt.color("#" + (argb >>> 0).toString(16).padStart(8, "0").slice(2));
    }
    function fade(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }
}
