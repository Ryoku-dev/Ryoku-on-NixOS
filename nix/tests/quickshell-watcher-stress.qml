import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root
    property int iterations: 0
    property int notifications: 0
    property string base: Quickshell.env("WATCH_TEST_DIR")
    FileView {
        id: view
        path: root.iterations % 3 === 0 ? "" : root.base + (root.iterations % 2 === 0 ? "/first" : "/second")
        watchChanges: root.iterations % 5 !== 0
        printErrors: false
        onFileChanged: {
            root.notifications++
            reload()
        }
    }
    Timer {
        interval: 4
        repeat: true
        running: true
        onTriggered: {
            root.iterations++
            if (root.iterations >= 1500) {
                if (root.notifications === 0)
                    console.error("WATCHER-STRESS-FAIL no file notifications")
                else
                    console.log("WATCHER-STRESS-PASS", root.iterations, root.notifications)
                Qt.quit()
            }
        }
    }
}
