import QtQuick

// The octopus of an app of the family; nothing for an unknown one.
Image {
    property string app
    visible: ["plan", "points", "pitance", "pecule", "picto"].includes(app)
    source: visible ? Qt.resolvedUrl("poulpes/" + app + ".png") : ""
    height: width
    sourceSize: Qt.size(192, 192)
    smooth: true
    mipmap: true
}
