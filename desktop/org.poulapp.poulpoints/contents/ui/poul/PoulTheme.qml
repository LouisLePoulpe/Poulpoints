pragma Singleton
import QtQuick
import org.kde.kirigami as Kirigami

// The family's light or dark colours, following the desktop's.
QtObject {
    readonly property bool dark: Kirigami.ColorUtils.brightnessForColor(palette.window) === Kirigami.ColorUtils.Dark
    readonly property SystemPalette palette: SystemPalette {}
}
