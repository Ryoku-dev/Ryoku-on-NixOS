import QtQuick
import Lithic
import Ryoku.Ui.Singletons
import "../Singletons"
import "../components"
import "../schema/ryoku-apps.js" as Schema

Item {
    id: root
    required property var hub
    property var saved: null
    property var pending: ({})
    property bool busy: false
    property string message: ""
    readonly property bool dirty: Object.keys(pending).length > 0

    function focusRow(rowId) { page.focusRow(rowId); }

    function load(afterSave = false, cleanupFailed = false) {
        if (busy)
            return;
        busy = true;
        message = I18n.tr("Reading NixOS configuration…");
        Changes.run(["ryoku-nix-apps", "status"], function(ok, out) {
            root.busy = false;
            if (ok) {
                try {
                    const state = JSON.parse(out);
                    if (Schema.rows.every(app => typeof state[app.id] === "boolean")) {
                        root.saved = state;
                        root.pending = {};
                        root.message = cleanupFailed ? I18n.tr("NixOS rebuilt, but profile cleanup failed. Check your Nix profile.")
                            : afterSave ? I18n.tr("Your app choices are saved.") : "";
                        return;
                    }
                } catch (e) {}
            }
            if (afterSave) {
                root.saved = null;
                root.pending = {};
            }
            root.message = I18n.tr("Could not read Ryoku app settings from /etc/nixos.");
        });
    }

    function stage(key, value) {
        const next = Object.assign({}, pending);
        if (value === saved[key])
            delete next[key];
        else
            next[key] = value;
        pending = next;
        message = "";
    }

    function save() {
        if (busy || !saved || (!dirty && !saved.profileApps))
            return;
        busy = true;
        const rebuild = dirty;
        message = rebuild ? I18n.tr("Waiting for authorization and rebuilding NixOS…")
            : I18n.tr("Removing apps from your Nix profile…");
        const command = rebuild ? ["ryoku-nix-apps", "save", JSON.stringify(pending)]
            : ["ryoku-nix-apps", "cleanup"];
        Changes.run(command, function(ok, out, err, code) {
            root.busy = false;
            if (ok) {
                root.load(true);
            } else if (!rebuild) {
                root.message = I18n.tr("Could not remove apps from your Nix profile.");
            } else if (code === 3) {
                root.load(true, true);
            } else {
                root.message = code === 126 || code === 127 ? I18n.tr("Authorization canceled or denied.")
                    : I18n.tr("Could not apply app settings. Check /etc/nixos and retry.");
            }
        });
    }

    Component.onCompleted: load()
    SettingsPage {
        id: page
        anchors.fill: parent
        hub: root.hub
        pageId: "ryoku-apps"
        schema: ({ title: Schema.title, lead: Schema.lead, sections: Schema.sections,
                   rows: Schema.rows, related: Schema.related })
        bodies: ({ apps: appBody })
    }

    Component {
        id: appBody
        Column {
            spacing: LithicTokens.space.s2
            Slab {
                width: parent.width
                Column {
                    width: parent.width
                    Repeater {
                        model: Schema.rows
                        delegate: SettingRow {
                            required property var modelData
                            required property int index
                            width: parent.width
                            first: index === 0
                            title: modelData.label
                            detail: I18n.tr(modelData.detail)
                            Toggle {
                                enabled: root.saved !== null && !root.busy
                                Accessible.name: modelData.label
                                checked: modelData.id in root.pending ? root.pending[modelData.id]
                                    : root.saved !== null && root.saved[modelData.id]
                                onToggled: root.stage(modelData.id, checked)
                            }
                        }
                    }
                }
            }
            Label {
                width: parent.width
                visible: text !== ""
                text: root.message
                typeRole: "detail"
                wrapMode: Text.Wrap
                elide: Text.ElideNone
            }
            Row {
                spacing: LithicTokens.space.s2
                Plaque {
                    text: root.saved ? I18n.tr("Save") : I18n.tr("Retry")
                    busy: root.busy
                    enabled: !root.busy && (!root.saved || root.dirty || !!root.saved.profileApps)
                    onClicked: root.saved ? root.save() : root.load()
                }
                Plaque {
                    text: I18n.tr("Discard")
                    kind: "quiet"
                    enabled: !root.busy && root.dirty
                    onClicked: { root.pending = {}; root.message = ""; }
                }
                Plaque {
                    text: I18n.tr("Sync")
                    kind: "quiet"
                    glyph: "sync"
                    enabled: !root.busy
                    onClicked: root.load()
                }
            }
        }
    }
}
