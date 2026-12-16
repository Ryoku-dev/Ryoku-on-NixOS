import QtQuick
import Quickshell
ShellRoot {
    id: root
    FloatingWindow {
        id: win
        visible: false
        implicitWidth: 1100
        implicitHeight: 700
    }
    Component.onCompleted: {
        const base = "file://" + Quickshell.env("PHONE_PANEL_DIR") + "/";
        const sc = Qt.createComponent(base + "Source.qml");
        const c = Qt.createComponent(base + "Section.qml");
        if (sc.status !== Component.Ready || c.status !== Component.Ready) {
            console.error("PHONE-FAIL", sc.errorString(), c.errorString()); Qt.quit(); return;
        }
        const source = sc.createObject(win.contentItem);
        const page = c.createObject(win.contentItem, {s: 1, width: 1100, height: 700, source: source});
        if (!source || !page || !page.hub) { console.error("PHONE-FAIL instance"); Qt.quit(); return; }
        source.hub.update({running: false});
        if (page.primaryAction?.id !== "start") { console.error("PHONE-FAIL start"); Qt.quit(); return; }
        source.hub.update({running: true, name: "Test PC", networks: [{host: "192.0.2.1", kind: "lan"}]});
        if (page.primaryAction?.id !== "pair") { console.error("PHONE-FAIL pair"); Qt.quit(); return; }
        source.hub.invite = {png: Quickshell.env("PHONE_PAIR_PNG")};
        if (page.primaryAction?.id !== "cancel") { console.error("PHONE-FAIL QR view"); Qt.quit(); return; }
        source.hub.invite = null;
        page.hub.act("install");
        page.hub.act("back");
        page.hub.act("mirror");
        page.hub.act("back");
        Qt.callLater(() => {console.log("PHONE-PAIRING-PASS"); Qt.quit();});
    }
}
