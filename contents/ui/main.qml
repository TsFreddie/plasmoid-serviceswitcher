/*
    Service Switcher — monitor and toggle custom systemd services.

    SPDX-FileCopyrightText: 2026 tsfreddie
    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root

    // ------------------------------------------------------------------
    // configuration
    // ------------------------------------------------------------------
    property string configFile: "serviceswitcher.conf"
    property int cfgPollInterval: Plasmoid.configuration.pollInterval || 10
    // ------------------------------------------------------------------
    // derived state
    // ------------------------------------------------------------------
    property int runningCount: 0
    property int failedCount: 0
    property int rowHeight: Kirigami.Units.gridUnit * 2
    // ------------------------------------------------------------------
    // command execution through the Plasma "executable" data engine.
    // All commands are executed serially through one data source so that
    // results can never be mixed up between concurrent invocations.
    // ------------------------------------------------------------------
    property string busySource: ""
    property var busyCallback: null
    property var cmdQueue: []
    property bool loadedOnce: false

    function enqueueCommand(cmd, callback) {
        cmdQueue.push({
            "cmd": cmd,
            "callback": callback
        });
        pumpQueue();
    }

    function pumpQueue() {
        if (busySource !== "")
            return ;

        if (cmdQueue.length === 0)
            return ;

        var job = cmdQueue.shift();
        busySource = job.cmd;
        busyCallback = job.callback;
        watchdog.restart();
        exec.connectSource(job.cmd);
    }

    function loadServices() {
        enqueueCommand("kreadconfig6 --file " + root.configFile + " --group General --key services --default '[]'", function(exitCode, stdout) {
            root.loadedOnce = true;
            var arr = [];
            try {
                arr = JSON.parse(String(stdout).trim() || "[]");
            } catch (e) {
                arr = [];
            }
            if (!Array.isArray(arr))
                arr = [];

            servicesModel.clear();
            for (var i = 0; i < arr.length; ++i) {
                var e = arr[i];
                servicesModel.append({
                    "name": String(e.name || ""),
                    "isUser": !!e.user,
                    "state": "unknown",
                    "busy": false
                });
            }
            console.log("SERVICESWITCHER loaded:", JSON.stringify(arr));
            updateCounts();
            poll();
        });
    }

    function saveServices() {
        var arr = [];
        for (var i = 0; i < servicesModel.count; ++i) {
            var e = servicesModel.get(i);
            arr.push({
                "name": e.name,
                "user": e.isUser
            });
        }
        var json = JSON.stringify(arr);
        console.log("SERVICESWITCHER save:", json);
        enqueueCommand("kwriteconfig6 --file " + root.configFile + " --group General --key services '" + json + "'", function() {
            console.log("SERVICESWITCHER saved to ~/.config/" + root.configFile);
        });
    }

    function addService(name, isUser) {
        var trimmed = String(name).trim();
        if (trimmed.length === 0)
            return ;

        servicesModel.append({
            "name": trimmed,
            "isUser": !!isUser,
            "state": "unknown",
            "busy": false
        });
        saveServices();
    }

    function removeService(index) {
        servicesModel.remove(index, 1);
        saveServices();
    }

    function toggleService(index) {
        var s = servicesModel.get(index);
        if (s.busy)
            return ;

        servicesModel.setProperty(index, "busy", true);
        var args = [];
        if (s.isUser)
            args.push("--user");

        args.push(s.state === "active" ? "stop" : "start", s.name);
        var cmd = "systemctl " + args.join(" ");
        // system services need root: use pkexec, which shows a polkit prompt
        if (!s.isUser)
            cmd = "pkexec " + cmd;

        enqueueCommand(cmd, function() {
            servicesModel.setProperty(index, "busy", false);
            poll();
        });
    }

    // ------------------------------------------------------------------
    // status polling
    // ------------------------------------------------------------------
    function poll() {
        for (var i = 0; i < servicesModel.count; ++i) {
            enqueueCommand(statusCommand(i), statusCallback(i));
        }
    }

    function statusCommand(index) {
        var s = servicesModel.get(index);
        return "systemctl " + (s.isUser ? "--user " : "") + "is-active " + s.name;
    }

    function statusCallback(index) {
        return function(exitCode, stdout) {
            var out = String(stdout).trim();
            var state = "inactive";
            if (out === "active" || out === "activating" || out === "reloading")
                state = "active";
            else if (out === "failed")
                state = "failed";
            else if (out === "unknown")
                state = "unknown";
            servicesModel.setProperty(index, "state", state);
            updateCounts();
        };
    }

    function updateCounts() {
        var run = 0;
        var fail = 0;
        for (var i = 0; i < servicesModel.count; ++i) {
            var st = servicesModel.get(i).state;
            if (st === "active")
                ++run;
            else if (st === "failed")
                ++fail;
        }
        root.runningCount = run;
        root.failedCount = fail;
    }

    // show the full service list when placed on the desktop (planar);
    // in the panel or system tray the compact icon is used instead, and
    // the popup opens on click
    preferredRepresentation: Plasmoid.formFactor === PlasmaCore.Types.Planar ? fullRepresentation : null
    onCfgPollIntervalChanged: {
        pollTimer.interval = Math.max(1000, root.cfgPollInterval * 1000);
    }
    Component.onCompleted: {
        loadServices();
        loadRetry.running = true;
    }
    onExpandedChanged: {
        if (expanded)
            poll();

    }
    // ------------------------------------------------------------------
    // tooltip
    // ------------------------------------------------------------------
    toolTipMainText: i18n("Service Switcher")
    toolTipSubText: {
        if (servicesModel.count === 0)
            return i18n("No services configured");

        var text = i18np("%1 service running", "%1 services running", root.runningCount) + " / " + servicesModel.count;
        if (root.failedCount > 0)
            text += " · " + i18np("%1 failed", "%1 failed", root.failedCount);

        return text;
    }

    // The "executable" data engine may not be ready to run commands yet when
    // the applet is created, which silently drops the first command. Keep
    // retrying until a load actually completes.
    Timer {
        id: loadRetry

        interval: 1500
        repeat: true
        onTriggered: {
            if (!root.loadedOnce)
                root.loadServices();
            else
                stop();
        }
    }

    Plasma5Support.DataSource {
        id: exec

        engine: "executable"
        onNewData: function(sourceName, data) {
            if (sourceName !== root.busySource)
                return ;

            watchdog.stop();
            var cb = root.busyCallback;
            root.busySource = "";
            root.busyCallback = null;
            exec.disconnectSource(sourceName);
            if (cb)
                cb(data["exit code"], data["stdout"] || "", data["stderr"] || "");

            root.pumpQueue();
        }
    }

    // safety net: never let a single command stall the queue forever
    Timer {
        id: watchdog

        interval: 30000
        onTriggered: {
            if (root.busySource !== "") {
                exec.disconnectSource(root.busySource);
                root.busySource = "";
                root.busyCallback = null;
            }
            root.pumpQueue();
        }
    }

    // ------------------------------------------------------------------
    // services model
    // ------------------------------------------------------------------
    ListModel {
        id: servicesModel
    }

    Timer {
        id: pollTimer

        interval: Math.max(1000, root.cfgPollInterval * 1000)
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.poll()
    }

    // ------------------------------------------------------------------
    // service row
    // ------------------------------------------------------------------
    Component {
        id: rowDelegate

        Item {
            id: delegateRoot

            property string unitName: model.name
            property bool unitIsUser: model.isUser
            property string unitState: model.state
            property bool unitBusy: model.busy

            width: ListView.view.width
            height: root.rowHeight
            // Sync the switch only when the real service state actually
            // differs from the switch position. A click on the switch breaks
            // its binding, so this also covers the "toggle failed" case
            // (the switch snaps back once the poll reports the old state).
            onUnitStateChanged: {
                var isActive = delegateRoot.unitState === "active";
                if (isActive !== toggleSwitch.checked)
                    toggleSwitch.checked = isActive;

            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.smallSpacing * 5
                anchors.rightMargin: Kirigami.Units.smallSpacing * 5
                spacing: Kirigami.Units.smallSpacing * 2

                Rectangle {
                    Layout.preferredWidth: 9
                    Layout.preferredHeight: 9
                    Layout.alignment: Qt.AlignVCenter
                    radius: width / 2
                    color: {
                        switch (delegateRoot.unitState) {
                        case "active":
                            return "#46a758";
                        case "failed":
                            return "#e5484d";
                        case "unknown":
                            return "#f5a524";
                        default:
                            return "#9a9a9a";
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0

                    PC3.Label {
                        Layout.fillWidth: true
                        text: delegateRoot.unitName
                        elide: Text.ElideRight
                        font: Kirigami.Theme.defaultFont
                    }

                    PC3.Label {
                        Layout.fillWidth: true
                        text: {
                            var parts = [delegateRoot.unitState];
                            parts.push(delegateRoot.unitIsUser ? i18n("user") : i18n("system"));
                            return parts.join(" · ");
                        }
                        font: Kirigami.Theme.smallestFont
                        opacity: 0.7
                    }

                }

                Item {
                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                    Layout.alignment: Qt.AlignVCenter

                    PC3.BusyIndicator {
                        anchors.centerIn: parent
                        width: parent.width
                        height: parent.height
                        running: delegateRoot.unitBusy
                        visible: delegateRoot.unitBusy
                    }

                }

                PC3.Switch {
                    id: toggleSwitch

                    Layout.alignment: Qt.AlignVCenter
                    checked: delegateRoot.unitState === "active"
                    enabled: !delegateRoot.unitBusy
                    onToggled: root.toggleService(index)
                }

                PC3.ToolButton {
                    Layout.alignment: Qt.AlignVCenter
                    icon.name: "edit-delete"
                    text: i18n("Remove")
                    display: PC3.AbstractButton.IconOnly
                    onClicked: root.removeService(index)
                }

            }

        }

    }

    // ------------------------------------------------------------------
    // compact representation: icon + status dot (shown in tray/panel)
    // ------------------------------------------------------------------
    compactRepresentation: Item {
        Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
        Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium

        Kirigami.Icon {
            anchors.fill: parent
            source: "services"
        }

        Rectangle {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: Kirigami.Units.devicePixelRatio * 6
            height: width
            radius: width / 2
            border.width: 1
            border.color: Kirigami.Theme.backgroundColor
            visible: servicesModel.count > 0
            color: {
                if (root.failedCount > 0)
                    return "#e5484d";

                if (root.runningCount === servicesModel.count)
                    return "#46a758";

                if (root.runningCount > 0)
                    return "#f5a524";

                return "#9a9a9a";
            }
        }

    }

    // ------------------------------------------------------------------
    // full representation: the popup with status, toggles and editor
    // ------------------------------------------------------------------
    fullRepresentation: PlasmaExtras.Representation {
        implicitWidth: 360
        implicitHeight: Kirigami.Units.gridUnit * 18
        Layout.preferredWidth: 360
        Layout.preferredHeight: Kirigami.Units.gridUnit * 18

        header: PlasmaExtras.PlasmoidHeading {

            contentItem: RowLayout {
                spacing: Kirigami.Units.smallSpacing

                PlasmaExtras.Heading {
                    level: 2
                    text: i18n("Services")
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }

                PC3.ToolButton {
                    icon.name: "view-refresh"
                    text: i18n("Refresh")
                    display: PC3.AbstractButton.IconOnly
                    onClicked: root.poll()
                }

            }

        }

        contentItem: ColumnLayout {
            spacing: 0

            // ---------------- service list ----------------
            Item {
                id: listArea

                Layout.fillWidth: true
                Layout.fillHeight: true

                ListView {
                    id: listView

                    anchors.fill: parent
                    anchors.topMargin: Kirigami.Units.smallSpacing * 2
                    anchors.bottomMargin: Kirigami.Units.smallSpacing * 2
                    model: servicesModel
                    clip: true
                    interactive: true
                    delegate: rowDelegate

                    PC3.ScrollBar.vertical: PC3.ScrollBar {
                        visible: listView.contentHeight > listView.height
                    }

                }

                PlasmaExtras.PlaceholderMessage {
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.gridUnit * 2
                    visible: servicesModel.count === 0
                    iconName: "services"
                    text: i18n("No services configured")
                    explanation: i18n("Add a systemd unit name below to monitor and toggle it")
                }

            }

            // ---------------- add / remove editor ----------------
            ColumnLayout {
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.smallSpacing
                Layout.leftMargin: Kirigami.Units.smallSpacing * 2
                Layout.rightMargin: Kirigami.Units.smallSpacing * 2
                Layout.bottomMargin: Kirigami.Units.smallSpacing * 2
                spacing: Kirigami.Units.smallSpacing

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    PC3.TextField {
                        id: nameField

                        Layout.fillWidth: true
                        placeholderText: i18n("Unit name, e.g. nginx")
                        onAccepted: addButton.clicked()
                    }

                    PC3.Button {
                        id: addButton

                        text: i18n("Add")
                        enabled: nameField.text.trim().length > 0
                        onClicked: {
                            root.addService(nameField.text, userBox.checked);
                            nameField.text = "";
                            userBox.checked = true;
                            nameField.forceActiveFocus();
                        }
                    }

                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.largeSpacing

                    PC3.CheckBox {
                        id: userBox

                        text: i18n("user service")
                        checked: true
                        PC3.ToolTip.text: i18n("Manage via systemctl --user")
                        PC3.ToolTip.visible: hovered
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                }

            }

        }

    }

}
