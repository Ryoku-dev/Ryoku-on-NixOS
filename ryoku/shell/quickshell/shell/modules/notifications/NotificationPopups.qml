pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import shell.services

Scope {
    id: popupHost

    required property var modelData

    // The selected notification contribution's card comes first, then a flat
    // store card; either draws in Ryoku's column, which keeps the server.
    readonly property var selection: Shells.selected("notification")
    readonly property string designName: popupHost.selection ? String(popupHost.selection.id) : Designs.notification
    readonly property string notificationUrl: popupHost.selection
        ? String(popupHost.selection.entry) : Designs.notificationUrl
    property string failedNotificationUrl: ""
    onNotificationUrlChanged: popupHost.failedNotificationUrl = ""
    // mirrored here so the loader never reads its own item
    property bool mapped: false

<<<<<<< port (migration/single-branch)
    screen: modelData
    readonly property bool tansuOwnsNotifications: {
        if (BarProducts.sceneUrl("tansu") === "")
            return false

        for (const screen of Quickshell.screens) {
            if (screen && screen.name
                    && Tokens.barEnabledFor(screen.name)
                    && Config.barStyleFor(screen.name) === "tansu")
                return true
        }
        return false
    }


    visible: mapped
        && Config.barStyle !== "nacre"
        && !Config.styleOwnsBannersFor(
            modelData ? modelData.name : ""
        )
        && !win.tansuOwnsNotifications
    color: "transparent"
    // Exclusive zone 0: reserve nothing, respect other layers' zones (contract
    // 12 sec 1). ExclusionMode.Ignore would request -1 instead.
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "ryoku-notifications"
=======
    LazyLoader {
        id: column
        active: Notifs.popups.length > 0 || popupHost.mapped
>>>>>>> upstream Ryoku 2.0.0 (0504f31)

        NotificationColumn {
            modelData: popupHost.modelData
            host: popupHost
        }
    }
}
