import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kitemmodels as KItemModels
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasmoid
import org.kde.plasma.workspace.dbus as DBus
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    // ids of the desktops shown right now, one per monitor
    property var current: []

    function refresh() {
        current = Qt.application.screens.map(s => String(desktops.currentDesktopByScreenName(s.name)));
    }

    preferredRepresentation: fullRepresentation
    Component.onCompleted: refresh()

    TaskManager.VirtualDesktopInfo {
        id: desktops
        onCurrentDesktopChanged: root.refresh()
        onCurrentDesktopForScreenChanged: root.refresh()
        onDesktopIdsChanged: root.refresh()
    }

    fullRepresentation: RowLayout {
        spacing: 2

        Repeater {
            model: desktops.desktopIds

            Rectangle {
                id: cell

                required property int index
                required property var modelData
                readonly property bool active: root.current.indexOf(String(modelData)) >= 0

                Layout.fillHeight: true
                Layout.topMargin: 2
                Layout.bottomMargin: 2
                implicitWidth: content.implicitWidth + 10
                radius: 4
                color: active ? Qt.alpha(Kirigami.Theme.highlightColor, 0.45)
                    : mouse.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.12) : "transparent"

                TaskManager.TasksModel {
                    id: tasks
                    virtualDesktop: cell.modelData
                    filterByVirtualDesktop: true
                    groupMode: TaskManager.TasksModel.GroupApplications
                    sortMode: TaskManager.TasksModel.SortAlpha
                }

                // TasksModel lists pinned windows (Chrome's PiP), launching apps and windows that want attention on every desktop
                KItemModels.KSortFilterProxyModel {
                    id: apps
                    sourceModel: tasks
                    filterRowCallback: (row, parent) =>
                        (tasks.data(tasks.index(row, 0, parent), TaskManager.AbstractTasksModel.VirtualDesktops) ?? []).includes(cell.modelData)
                }

                RowLayout {
                    id: content
                    anchors.centerIn: parent
                    spacing: 3

                    PlasmaComponents.Label {
                        text: desktops.desktopNames[cell.index] ?? cell.index + 1
                        font.bold: cell.active
                        opacity: cell.active || apps.count > 0 ? 1 : 0.4
                    }

                    Repeater {
                        model: apps

                        Kirigami.Icon {
                            required property var model
                            source: model.decoration
                            implicitWidth: 16
                            implicitHeight: 16
                        }
                    }
                }

                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    // the same action as Ctrl+Super+number, so each workspace opens on its own monitor
                    onClicked: DBus.SessionBus.asyncCall({
                        service: "org.kde.kglobalaccel",
                        path: "/component/kwin",
                        iface: "org.kde.kglobalaccel.Component",
                        member: "invokeShortcut",
                        arguments: [new DBus.string("aerospace_workspace_" + (cell.index + 1))]
                    })
                }
            }
        }
    }
}
