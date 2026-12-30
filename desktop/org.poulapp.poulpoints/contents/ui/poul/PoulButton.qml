import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Shapes

// A round button with a line drawing of 24 x 24.
Item {
    id: button
    required property Tones tones
    property real unit: 1
    property bool filled: false
    property string label
    property string path
    property real strokeWidth: 2.2
    signal clicked()

    width: 36 * unit
    height: width
    implicitWidth: width
    implicitHeight: height
    opacity: enabled ? 1 : 0.35
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: button.clicked()
    Keys.onReturnPressed: button.clicked()
    Keys.onSpacePressed: button.clicked()

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: button.filled ? button.tones.yellow
            : area.containsMouse ? button.tones.fade(button.tones.headerInk, 0.12) : "transparent"
        border.width: button.filled || button.activeFocus ? 2 * button.unit : 0
        border.color: button.filled ? button.tones.navy : button.tones.headerInk
        scale: area.pressed ? 0.93 : 1
    }
    Shape {
        width: 24
        height: 24
        anchors.centerIn: parent
        scale: 0.92 * button.unit
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: button.filled ? button.tones.navy : button.tones.headerInk
            strokeWidth: button.strokeWidth
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: button.path }
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: button.clicked()
    }
    Controls.ToolTip.text: label
    Controls.ToolTip.visible: area.containsMouse && label !== ""
    Controls.ToolTip.delay: 600
}
