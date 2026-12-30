import QtQuick
import QtQuick.Layouts
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid

import "poul"

// The tasks of PoulPoints. Reads what the app publishes through helper.py;
// ticking a task asks the app to finish it, without opening its window.
PlasmoidItem {
    id: root

    property var tasks: []
    property string error: "Chargement…"
    // Name of the list shown; empty: all of them.
    property string selected: ""
    property double nowMs: Date.now()
    // Ticked here, until the app publishes the list without them.
    property var ticked: ({})
    readonly property var lists: [...new Set(tasks.map(t => t.list))].sort((a, b) => a.localeCompare(b))
    readonly property int late: tasks.filter(isLate).length
    readonly property string helper: "python3 \"${XDG_DATA_HOME:-$HOME/.local/share}/poulpoints-desktop/helper.py\" "

    Plasmoid.icon: "org.poulapp.poulpoints"
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: "PoulPoints"
    toolTipSubText: summary()

    function summary() {
        if (error) return error;
        if (tasks.length === 0) return "Rien à faire";
        return tasks.length + (tasks.length > 1 ? " tâches" : " tâche") + (late > 0 ? " · " + late + " en retard" : "");
    }

    // Without a time, a task is late once its day is over.
    function isLate(task) {
        const limit = task.hasDueTime === false ? new Date(nowMs).setHours(0, 0, 0, 0) : nowMs;
        return typeof task.due === "number" && task.due < limit;
    }

    // Calendar days through UTC: a day may last 23 or 25 hours.
    function daysFromToday(ms) {
        const day = d => Date.UTC(d.getFullYear(), d.getMonth(), d.getDate());
        return Math.round((day(new Date(ms)) - day(new Date(nowMs))) / 86400000);
    }

    function lateText(task) {
        const days = -daysFromToday(task.due);
        return days <= 0 ? "En retard" : "J+" + days;
    }

    function detail(task) {
        if (typeof task.due !== "number") return task.list;
        const due = new Date(task.due), days = daysFromToday(task.due), fr = Qt.locale("fr_FR");
        const day = days === 0 ? "Aujourd'hui" : days === 1 ? "Demain" : days === -1 ? "Hier"
            : fr.toString(due, due.getFullYear() === new Date(nowMs).getFullYear() ? "ddd d MMM" : "d MMM yyyy");
        return task.list + " · " + day + (task.hasDueTime ? " à " + fr.toString(due, "HH:mm") : "");
    }

    // The late ones first, the others in the order of the app.
    function shown() {
        const some = tasks.filter(t => selected === "" || t.list === selected);
        return some.filter(isLate).concat(some.filter(t => !isLate(t)));
    }

    function load(text) {
        try {
            const snapshot = JSON.parse(text);
            tasks = snapshot.tasks || [];
            error = snapshot.error || "";
        } catch (e) {
            error = "Installe PoulPoints sur ce PC.";
        }
        if (selected !== "" && !lists.includes(selected)) selected = "";
        const left = {};
        for (const t of tasks) {
            // Still there after a minute: it was not finished after all.
            if (ticked[t.id] && Date.now() - ticked[t.id] < 60000) left[t.id] = ticked[t.id];
        }
        ticked = left;
    }

    function call(operation, task) {
        const target = JSON.stringify({ id: task.id, revision: task.revision });
        runner.run(helper + operation + " " + Qt.btoa(unescape(encodeURIComponent(target))));
    }

    function finish(task) {
        if (ticked[task.id]) return;
        ticked = Object.assign({}, ticked, { [task.id]: Date.now() });
        call("complete", task);
    }

    Runner {
        id: runner
        onFinished: (command, output, code) => {
            if (command === root.helper + "read") root.load(output);
            else if (code !== 0) root.error = "PoulPoints ne répond pas.";
        }
    }
    Timer {
        interval: 5000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.nowMs = Date.now();
            runner.run(root.helper + "read");
        }
    }

    compactRepresentation: PoulIcon {
        app: "points"
        onClicked: root.expanded = !root.expanded
    }

    fullRepresentation: PoulCard {
        id: card
        app: "points"
        suffix: "Points"
        subtitle: root.summary()
        addLabel: "Nouvelle tâche"
        openLabel: "Ouvrir PoulPoints"
        dark: PoulTheme.dark
        onAddClicked: runner.run(root.helper + "new")
        onOpenClicked: runner.run(root.helper + "open")

        Layout.minimumWidth: 250 * unit
        Layout.preferredWidth: 340 * unit
        Layout.minimumHeight: 240 * unit
        Layout.preferredHeight: 420 * unit

        PoulScrollBar {
            list: list
            tones: card.tones
            unit: card.unit
        }
        ColumnLayout {
            anchors.fill: parent
            spacing: 6 * card.unit

            Flickable {
                id: chips
                Layout.fillWidth: true
                Layout.preferredHeight: 28 * card.unit
                visible: root.lists.length > 1
                clip: true
                contentWidth: chipRow.width
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                Row {
                    id: chipRow
                    height: parent.height
                    spacing: 6 * card.unit
                    Repeater {
                        model: [""].concat(root.lists)
                        delegate: Rectangle {
                            id: chip
                            required property string modelData
                            readonly property bool chosen: modelData === root.selected
                            width: chipText.implicitWidth + 22 * card.unit
                            height: 26 * card.unit
                            radius: height / 2
                            color: chosen ? card.tones.yellow : card.tones.background
                            border.width: (chosen ? 2 : 1.5) * card.unit
                            border.color: chosen ? card.tones.navy : card.tones.line
                            activeFocusOnTab: true
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: chipText.text
                            Accessible.checked: chosen
                            Keys.onSpacePressed: root.selected = modelData
                            PoulText {
                                id: chipText
                                anchors.centerIn: parent
                                text: chip.modelData || "Toutes"
                                color: chip.chosen ? card.tones.navy : card.tones.text
                                size: 12.5 * card.unit
                                weight: 700
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.selected = chip.modelData
                            }
                        }
                    }
                }
            }

            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6 * card.unit
                boundsBehavior: Flickable.StopAtBounds
                model: root.shown()
                // The list is read again every five seconds: stay in place.
                property real kept: 0
                onContentYChanged: if (moving) kept = contentY
                onModelChanged: contentY = Math.max(0, Math.min(kept, contentHeight - height))

                delegate: Rectangle {
                    id: row
                    required property var modelData
                    readonly property bool late: root.isLate(modelData)
                    readonly property bool done: root.ticked[modelData.id] !== undefined
                    readonly property var tint: card.dark ? modelData.colorNight : modelData.color
                    width: ListView.view.width
                    height: 48 * card.unit
                    radius: 13 * card.unit
                    opacity: done ? 0.6 : 1
                    // An older app does not say the colours.
                    color: tint === undefined ? card.tones.fade(card.tones.header, 0.5) : card.tones.solid(tint)

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: "Ouvrir " + row.modelData.title
                        Accessible.onPressAction: root.call("open-task", row.modelData)
                        Keys.onReturnPressed: root.call("open-task", row.modelData)
                        onClicked: root.call("open-task", row.modelData)
                    }
                    Rectangle {
                        id: circle
                        x: 11 * card.unit
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22 * card.unit
                        height: width
                        radius: width / 2
                        color: row.done ? card.tones.yellow : area.containsMouse
                            ? card.tones.fade(card.tones.yellow, 0.6) : card.tones.background
                        border.width: 2 * card.unit
                        border.color: card.tones.edge
                    }
                    MouseArea {
                        id: area
                        width: 42 * card.unit
                        height: parent.height
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        activeFocusOnTab: true
                        Accessible.role: Accessible.CheckBox
                        Accessible.name: "Terminer " + row.modelData.title
                        Accessible.onPressAction: root.finish(row.modelData)
                        Keys.onSpacePressed: root.finish(row.modelData)
                        onClicked: root.finish(row.modelData)
                    }
                    Column {
                        anchors.left: area.right
                        anchors.right: parent.right
                        anchors.rightMargin: 10 * card.unit + (row.late ? badge.width + 6 * card.unit : 0)
                        anchors.verticalCenter: parent.verticalCenter
                        PoulText {
                            width: parent.width
                            text: row.modelData.title
                            color: card.tones.text
                            size: 14 * card.unit
                            weight: 750
                            font.strikeout: row.done
                        }
                        PoulText {
                            width: parent.width
                            text: root.detail(row.modelData)
                            color: card.tones.text
                            size: 12 * card.unit
                            weight: 550
                        }
                    }
                    PoulText {
                        id: badge
                        visible: row.late
                        anchors.right: parent.right
                        anchors.rightMargin: 10 * card.unit
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.late ? root.lateText(row.modelData) : ""
                        color: card.tones.late
                        size: 12 * card.unit
                        weight: 850
                    }
                }
                PoulText {
                    anchors.centerIn: parent
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    visible: list.count === 0
                    text: root.error || "Rien à faire, profite !"
                    color: card.tones.dim
                    size: 14 * card.unit
                    weight: 650
                }
            }
        }
    }
}
