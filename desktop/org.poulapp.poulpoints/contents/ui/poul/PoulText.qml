import QtQuick

// A text of the family: Nunito, or Fredoka for a [title]. The weight goes
// through the font's axis: Qt keeps the thinnest one otherwise.
Text {
    property bool title: false
    property int weight: 600
    property real size: 13
    readonly property FontLoader fredoka: FontLoader { source: Qt.resolvedUrl("Fredoka.ttf") }
    readonly property FontLoader nunito: FontLoader { source: Qt.resolvedUrl("Nunito.ttf") }
    textFormat: Text.PlainText
    elide: Text.ElideRight
    font.family: title ? fredoka.name : nunito.name
    font.pixelSize: size
    font.variableAxes: ({ "wght": weight })
}
