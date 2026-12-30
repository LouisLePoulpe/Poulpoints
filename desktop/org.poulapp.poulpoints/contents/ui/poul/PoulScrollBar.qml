import QtQuick

// A thin mark in the margin of the card, when there is more to see.
Rectangle {
    required property Flickable list
    required property Tones tones
    property real unit: 1
    visible: list.contentHeight > list.height + 1
    x: list.x + list.width + 3.5 * unit
    y: list.y + (list.contentY - list.originY) / list.contentHeight * list.height
    width: 4 * unit
    height: Math.max(20 * unit, list.height / list.contentHeight * list.height)
    radius: width / 2
    color: tones.fade(tones.dim, list.moving ? 0.8 : 0.35)
}
