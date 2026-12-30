import QtQuick
import QtQuick.Layouts

// The card every widget of the family sits in: sky header closed by a straight
// line, octopus, name of the app, yellow « + ». The content goes below.
Item {
    id: card

    // plan, points…: the picture in poulpes/.
    property string app
    // « Plan », in bold after « Poul »; or [title] in its place.
    property string suffix
    property string title
    property string subtitle
    property string addLabel
    property string openLabel
    property bool dark: false
    // Follows the size of the desktop's font.
    readonly property real unit: Math.max(1, metrics.height / 18)
    readonly property Tones tones: Tones { dark: card.dark }
    property alias tools: toolRow.data
    default property alias content: body.data

    signal addClicked()
    signal openClicked()

    FontMetrics { id: metrics }

    Rectangle {
        anchors.fill: parent
        radius: 24 * card.unit
        color: card.tones.background
    }

    Rectangle {
        id: header
        width: parent.width
        height: 54 * card.unit
        topLeftRadius: 24 * card.unit
        topRightRadius: topLeftRadius
        color: card.tones.header

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12 * card.unit
            anchors.rightMargin: 10 * card.unit
            spacing: 4 * card.unit

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                PoulpeImage {
                    id: octopus
                    anchors.verticalCenter: parent.verticalCenter
                    width: 42 * card.unit
                    app: card.app
                }
                Column {
                    anchors.left: octopus.right
                    anchors.leftMargin: 8 * card.unit
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    Row {
                        width: parent.width
                        clip: true
                        PoulText {
                            text: card.title || "Poul"
                            color: card.tones.headerInk
                            title: true
                            size: 19 * card.unit
                            weight: card.title ? 600 : 400
                        }
                        PoulText {
                            visible: !card.title
                            text: card.suffix
                            color: card.tones.headerInk
                            title: true
                            size: 19 * card.unit
                            weight: 750
                        }
                    }
                    PoulText {
                        visible: text !== ""
                        width: parent.width
                        text: card.subtitle
                        color: card.tones.headerInk
                        size: 12 * card.unit
                        weight: 650
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.openClicked()
                }
            }
            Row {
                id: toolRow
                spacing: 2 * card.unit
            }
            PoulButton {
                tones: card.tones
                unit: card.unit
                filled: true
                label: card.addLabel
                path: "M12,5v14M5,12h14"
                strokeWidth: 2.8
                visible: card.addLabel !== ""
                onClicked: card.addClicked()
            }
            PoulButton {
                tones: card.tones
                unit: card.unit
                label: card.openLabel
                path: "M10,5H6a2,2 0,0 0,-2 2v11a2,2 0,0 0,2 2h11a2,2 0,0 0,2 -2v-4M14,4h6v6M20,4l-9,9"
                visible: card.openLabel !== ""
                onClicked: card.openClicked()
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 2 * card.unit
            color: card.tones.edge
        }
    }

    Item {
        id: body
        anchors.fill: parent
        anchors.topMargin: header.height + 6 * card.unit
        anchors.bottomMargin: 10 * card.unit
        anchors.leftMargin: 12 * card.unit
        anchors.rightMargin: 12 * card.unit
    }

    // Last: nothing covers the outline.
    Rectangle {
        anchors.fill: parent
        radius: 24 * card.unit
        color: "transparent"
        border.width: 2 * card.unit
        border.color: card.tones.edge
    }
}
