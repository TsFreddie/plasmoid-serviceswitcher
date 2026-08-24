/*
    SPDX-FileCopyrightText: 2026 tsfreddie
    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

QQC2.Pane {
    id: page

    Kirigami.FormLayout {
        anchors.fill: parent

        QQC2.Label {
            text: i18n("Services are managed from the widget popup and saved to ~/.config/serviceswitcher.conf.")
            opacity: 0.7
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

    }

}
