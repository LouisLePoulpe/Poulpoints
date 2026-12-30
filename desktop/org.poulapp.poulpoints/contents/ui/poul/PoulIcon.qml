import QtQuick

// The widget folded in a panel: the octopus alone.
Item {
    id: icon
    property alias app: image.app
    signal clicked()
    PoulpeImage {
        id: image
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height)
    }
    MouseArea {
        anchors.fill: parent
        onClicked: icon.clicked()
    }
}
