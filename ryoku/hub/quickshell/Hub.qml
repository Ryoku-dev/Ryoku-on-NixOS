import QtQuick
<<<<<<< port (migration/single-branch)
import QtQuick.Window
import QtQuick.Controls
=======
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Lithic
import Ryoku.Ui.Singletons
import Ryoku.Ui as RyokuUi
import Ryoku.Text
import "Singletons"
<<<<<<< port (migration/single-branch)
// The pages load by URL, so nothing else imports their directory, and
// Quickshell writes a qmldir only for directories reached by an import.
// Without one a page cannot name its siblings (UpdatesPage's UpdateRun) and
// fails to load.
import "pages"
import "schema/DesktopPage.js" as DesktopSchema
import "schema/GlobalPage.js" as GlobalSchema
import "schema/BarStudioPage.js" as BarStudioSchema
import "schema/ControlsPage.js" as ControlsSchema
import "schema/GameBarPage.js" as GameBarSchema
import "schema/WindowSettings.js" as WindowSettingsSchema
import "schema/PluginsPage.js" as PluginsSchema
import "schema/InputPage.js" as InputSchema
import "schema/KeybindsPage.js" as KeybindsSchema
import "schema/DisplaysPage.js" as DisplaysSchema
import "schema/GpuPage.js" as GpuSchema
import "schema/RecordingPage.js" as RecordingSchema
import "schema/DictationPage.js" as DictationSchema
import "schema/LauncherPage.js" as LauncherSchema
import "schema/FastfetchPage.js" as FastfetchSchema
import "schema/LockscreenPage.js" as LockscreenSchema
import "schema/AnimationsPage.js" as AnimationsSchema
import "schema/AddonsPage.js" as AddonsSchema
import "schema/WindowRulesPage.js" as WindowRulesSchema
import "schema/AppOverridesPage.js" as AppOverridesSchema
import "schema/LayerRulesPage.js" as LayerRulesSchema
import "schema/SessionPage.js" as SessionSchema
import "schema/PerformancePage.js" as PerformanceSchema
import "schema/UpdatesPage.js" as UpdatesSchema
import "ReloadCoverModel.js" as ReloadCoverModel
import "KeepsakeSequence.js" as Keepsake
import Ryoku.FrameBars
=======
import "components"
import "components/nav"
import "components/sheet"
import "components/about"
import "registry/registry.js" as Registry
import "registry/provider-map.js" as ProviderMap
import "schema/index.js" as Schemas
import "ShellIndex.js" as ShellIndex
import "registry/numbering.js" as Numbering
import "KeepsakeSequence.js" as Keepsake
>>>>>>> upstream Ryoku 2.0.0 (0504f31)

// the Settings frame: a rail of categories, the category's pages, the page
FocusScope {
    id: hub
    Binding { target: Badge; property: "settingsOpen"; value: hub.visible }
    // an online card's custom picture is published from a fresh still of the card, rendered here
    CardShare {
        id: badgeCapture
        hub: hub
        onCaptured: path => Badge.publish(path)
        onCaptureFailed: reason => Badge.captureFailed(reason)
    }
    Connections { target: Badge; function onCaptureRequested() { badgeCapture.take("sync"); } }

<<<<<<< port (migration/single-branch)
    implicitWidth: 1400
    implicitHeight: 880
    color: Tokens.paper
    focus: true

    // A local, durable unlock marker. No global shortcut and no config schema changes.
    property bool keepsakeOpen: false
    property int keepsakeIndex: 0
    property double keepsakeLastAt: 0

    function keepsakeTextFocused() {
        const window = hub.Window.window;
        let item = window ? window.activeFocusItem : null;
        while (item && item !== hub) {
            const type = String(item).toLowerCase();
            if (type.indexOf("textinput") >= 0 || type.indexOf("textedit") >= 0
                    || type.indexOf("textfield") >= 0)
                return true;
            item = item.parent;
        }
        return false;
    }

    readonly property bool nixManaged:
        (Quickshell.env("RYOKU_UPDATE_BACKEND") || "") === "nix"

    // ── which page ───────────────────────────────────────────────────────
    property string section: "windowmanager"
    property string connectionSub: ""
    // remember the last section so a reopen lands where you left, not the default.
    // Read once at startup by `sectionGet` below; written here on every change.
    onSectionChanged: Quickshell.execDetached(["ryoku-hub", "config", "set", "section", hub.section])
    // Retired page names stay useful as entry points, but the desktop owns the
    // editors now. A direct navigation call hands off without changing the
    // already-open Hub's current page.
    function editorSectionFor(target) {
        if (target === "visualizer" || target === "desktop-scene-visualizer")
            return "visualizer";
        if (target === "widgets" || target === "desktop-scene-widgets")
            return "widgets";
        if (target === "stage" || target === "desktop-scene")
            return "depth";
        return "";
    }
    function canonicalSection(s) {
        if (s === "windows") return "windowmanager";
        if (s === "cursor") return "input";
        if (s === "autostart" || s === "environment") return "session";
        if (s === "sidebar" || s === "sidebars-left" || s === "sidebars-right") return "controls";
        return s;
    }
    // An explicit jump must win over the remembered section. `sectionGet` is
    // asynchronous, so navigation latches before changing the current page.
    function navigate(target) {
        var editorSection = hub.editorSectionFor(target);
        if (editorSection !== "") {
            hub.navigated = true;
            editorHandoff.command = ["qs", "-c", "shell", "ipc", "call",
                "desktop", "editSection", editorSection, ""];
            editorHandoff.running = true;
            return;
=======
    property string categoryId: "appearance"
    property string pageId: ""
    // About is the one page that shows the package counts and the rest of the full read-out
    onPageIdChanged: {
        if (hub.pageId === "about") {
            SysInfo.load();
            if (Version.rawVersion)
                Version.refresh();
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
        }
    }
    // "home": no page is open; "category": one is
    property string listMode: "home"
    // the sidebar stands beside the page while the window is wide enough; narrower, it is a
    // drawer the page lies under ("nav" while it is drawn out, "work" while it is put away)
    readonly property bool wide: hub.width >= 880
    property string narrowView: "work"
    readonly property real sideWidth: 272
    // search was asked for: the field keeps the keys until it is left empty
    property bool searchOpen: false
    // the page each category last showed this session, so its tile returns there
    property var lastInCategory: ({})
    property string query: ""
    property string lastSection: ""
    property string usersProfileId: ""
    property bool quitting: false
    readonly property string loadedKey: content.currentSlot ? content.currentSlot.key : ""
    property bool keepsakeOpen: false
    property int keepsakeIndex: 0
    property double keepsakeLastAt: 0

<<<<<<< port (migration/single-branch)
    // progressive disclosure: one global Advanced switch (in the rail) reveals the
    // deep knobs across every schema page. persisted like `section`, restored at
    // startup by `advancedGet` below.
    property bool advanced: false
    onAdvancedChanged: Quickshell.execDetached(["ryoku-hub", "config", "set", "advanced", hub.advanced ? "1" : "0"])

    // The daemon owns this preference; the shared file reader covers startup
    // before the first settings frame arrives.
    readonly property bool showJapaneseGloss: Settings.ready
        ? Settings.get("showJapaneseGloss") !== false
        : UiPreferences.showJapaneseGloss
    readonly property string brandMark: showJapaneseGloss ? "力" : "R"

    // The full catalogue. `wired` marks the pages whose content and
    // persistence are ported; the rest render an honest porting plate rather
    // than a settings page that cannot save. `needs` is what the active window
    // manager must offer for a page to mean anything: a behavioural capability
    // (`cap`), a provider being present at all (`provider`), or the page holding
    // at least one row the provider actually backs (`rows`, tested against the
    // effective set of Hub rows plus the provider's own). A page with no `needs`
    // is compositor-neutral and always shows. The rail lists every section it
    // can back, grouped by task, so a control is never shown that nothing would
    // write. The rail scrolls; the "Advanced" switch at its foot only reveals the
    // deep per-page knobs inside a schema page, never whole sections, so a page
    // stays calm until asked. Compositor-owned pages sit together under one group
    // so a compositor's settings live in one place, not sprinkled through the list.
    readonly property var groups: [
        { name: "OVERVIEW", items: [ { key: "profile", name: "Profile" }, { key: "global", name: "General" }, { key: "updates", name: "Updates" } ] },
        { name: "DEVICES", items: [
            { key: "displays", name: "Displays", needs: { cap: "monitorConfig" } }, { key: "connections", name: "Connections" },
            { key: "input", name: "Input" }, { key: "gpu", name: "Graphics & Power" } ] },
        { name: "LOOK", items: [
            { key: "animations", name: "Animations" }, { key: "lockscreen", name: "Lockscreen" } ] },
        { name: "COMPOSITOR", items: [
            { key: "windowmanager", name: "Window Manager", needs: { provider: true } }, { key: "plugins", name: "Plugins", needs: { cap: "plugins" } },
            { key: "layerrules", name: "Layer Rules", adv: true, needs: { rows: true } } ] },
        { name: "DESKTOP", items: [
            { key: "subshells", name: "Subshells", wired: true }, { key: "bar-studio", name: "Bar Studio", wired: true }, { key: "desktop", name: "Desktop", wired: true },
            { key: "controls", name: "Controls", wired: true }, { key: "overlays", name: "Overlays", wired: true },
            { key: "gamebar", name: "Game Bar" },
            { key: "launcher", name: "App Launcher" } ] },
        { name: "KEYS & APPS", items: [
            { key: "keybinds", name: "Keybinds" }, { key: "appoverrides", name: "App Overrides", adv: true },
            { key: "windowrules", name: "Window Rules", adv: true } ] },
        { name: "SYSTEM", items: [
            { key: "performance", name: "Performance" }, { key: "session", name: "Session" },
            { key: "recording", name: "Recording" }, { key: "dictation", name: "Dictation" }, { key: "fastfetch", name: "Fastfetch", adv: true },
            { key: "import", name: "Import config", adv: true, wired: true } ] },
        { name: "EXTEND", items: [
            { key: "addons", name: "Add-ons" }, { key: "rashin", name: "Rashin" } ] },
        { name: "", items: hub.nixManaged
            ? [
                { key: "nixos-info", name: "NixOS information" },
                { key: "credits", name: "Credits" }
              ]
            : [ { key: "credits", name: "Credits" } ] }
    ]

    // Each section's terse kanji, paired with its Latin name in the rail. Latin
    // names the thing; the kanji is its seal. The two scripts sitting together
    // is the texture, and every gloss is the real word, never decoration:
    // 外観 = appearance, 接続 = connections, 演算 = compute (Machine), and so on.
    readonly property var jpName: ({
        "profile": "横顔", "displays": "画面", "input": "入力", "keybinds": "操作",
        "connections": "接続", "gpu": "演算", "recording": "録画", "dictation": "音声",
        "plugins": "補", "subshells": "殻", "bar-studio": "帯", "desktop": "卓上", "controls": "操作",
        "overlays": "重ね", "launcher": "起動", "fastfetch": "情報", "lockscreen": "施錠", "animations": "動き",
        "gamebar": "遊戯",
        "addons": "拡張", "windowrules": "規則", "appoverrides": "上書", "layerrules": "階層",
        "session": "起動", "performance": "性能", "rashin": "羅針",
        "updates": "更新", "nixos-info": "雪", "credits": "謝辞", "global": "全般", "import": "取込", "windowmanager": "合成"
    })

    // Extra search vocabulary per section: the words a user actually types that
    // the labels never use. This is what lets the search reach a page with no
    // schema rows (Connections, Rashin) and cover synonyms the copy avoids
    // (transparency->opacity, startup->autostart, screensaver->lockscreen).
    readonly property var sectionKeywords: ({
        "global": "language locale region formats format date time number currency text size font scale icons icon theme appearance location city weather timezone international i18n l10n",
        "profile": "dashboard status overview telemetry hostname cpu gpu memory uptime specs",
        "displays": "monitor screen resolution refresh scale rotation arrange mirror hidpi dual second external multiple",
        "connections": "wifi wi-fi wireless bluetooth network hotspot tether internet ethernet pair pairing device phone android kde connect scrcpy mirror webcam microphone clipboard adb",
        "input": "keyboard mouse touchpad pointer trackpad sensitivity scroll layout dvorak remap capslock repeat gesture",
        "keybinds": "shortcuts hotkeys binds keys browser terminal editor files launch super",
        "gpu": "graphics nvidia amd vram passthrough vfio rendering hybrid performance cpu governor epp frequency thermal battery charge ceiling aspm profile",
        "recording": "screen record capture video screencast screenshot fps codec framerate",
        "dictation": "voice typing speech transcribe whisper microphone stt",
        "windowmanager": "compositor window manager wm wayland switch change swap session provider window windows rounding corners softness gaps border borders thickness colour tiling layout opacity transparency transparent dim blur shadow float snap resize animation spread offset",
        "plugins": "plugin plugins hyprland compositor hyprpm title bar titlebar hyprbars glass hyprglass image border imgborders cursor motion dynamic cursors focus flash hyprfocus key sound sounds keyboard keysounds typing click clicky thock creamy cherry mx topre mechvibes switch version abi mismatch rebuild build update add git repository install",
        "subshells": "subshell full shell gokko caelestia tansu python imi macshell serpantinum desktop panels dock launcher quick settings bar",
        "bar-studio": "bar frame rails zones widgets menus surfaces style catalogue layout framebars sidebar dock dockapps pinned pin magnify autohide auto-hide media chip peek labels edge taskbar",
        "desktop": "desktop brand logo mark name wallpaper picker clipboard sidebar sidebars controls today panel corner",
        "controls": "controls quick settings super escape sidebar panel layout sections order graph vitals levels media plugins",
        "overlays": "osd volume popup brightness popup notifications popups toasts sidebar super escape quick settings design designs store",
        "gamebar": "game bar gamebar overlay ingame in-game widgets dim snap snapping grid spring damping edges curve pinned pin drag capture performance fps",
        "launcher": "launcher spotlight command palette greeting weather home",
        "fastfetch": "fetch neofetch terminal system info logo ascii emblem readout",
        "lockscreen": "lock screensaver signin greeter skin theme login",
        "animations": "animation animations motion transition bezier curve speed feel wobbly disable enable toggle",
        "addons": "installed plugin addon extension manage enable remove update widget bundle extras store marketplace browse",
        "windowrules": "window rule float pin size place opacity class title override",
        "appoverrides": "app override per-app opacity blur corner class inherit opaque transparent",
        "layerrules": "layer rule namespace blur dim bar notification surface",
        "session": "session login startup autostart launch run command boot environment variable env var export",
        "performance": "performance battery power saving save lowpower potato lag cpu gpu ram memory idle freeze reduce motion fps",
        "rashin": "rashin agent ai assistant hermes vault memory skills chat code llm needle",
        "updates": "update upgrade version channel commit behind check origin",
        "nixos-info": "nix nixos guide packages flake rebuild update generation rollback configuration declarative kernel driver",
        "import": "import bring migrate dotfiles config existing kitty fish fastfetch drop folder git backup undo restore adopt",
        "credits": "credits thanks acknowledgement gratitude contributor"
    })

    // ── global search ────────────────────────────────────────────────────
    // The rail search matches page titles AND every option (label, hint, key)
    // inside every schema page, so "noise" finds the Blur noise control from
    // anywhere. Ranking is fuzzy: exact word > substring > subsequence.
    // section -> its schema rows, the one source for both global search and the
    // compositor-driving classification, so the two cannot drift apart.
    readonly property var sectionRows: ({
        "bar-studio": BarStudioSchema.rows, "desktop": DesktopSchema.rows, "controls": ControlsSchema.rows,
        "windowmanager": WindowSettingsSchema.rows, "plugins": PluginsSchema.rows,
        "input": InputSchema.rows, "keybinds": KeybindsSchema.rows,
        "displays": DisplaysSchema.rows, "gpu": GpuSchema.rows,
        "recording": RecordingSchema.rows, "dictation": DictationSchema.rows,
        "launcher": LauncherSchema.rows, "fastfetch": FastfetchSchema.rows,
        "lockscreen": LockscreenSchema.rows,
        "animations": AnimationsSchema.rows, "addons": AddonsSchema.rows,
        "windowrules": WindowRulesSchema.rows, "appoverrides": AppOverridesSchema.rows,
        "layerrules": LayerRulesSchema.rows, "session": SessionSchema.rows,
        "performance": PerformanceSchema.rows,
        "updates": UpdatesSchema.rows, "global": GlobalSchema.rows,
        "gamebar": GameBarSchema.rows
    })
    readonly property var searchIndex: {
        var srcs = hub.sectionRows;
        // a real, navigable setting vs a doc-only "surface" row (an action button
        // or a dynamic-title note) whose engineering copy must never surface.
        var isSetting = function (r) {
            if (!r || !r.label) return false;
            if (r.ctl === "action" || r.ctl === "layoutdemo") return false;
            if (/^\s*\(/.test(r.label) || /\((action bar|quick action)\)/.test(r.label)) return false;
            return true;
        };
        // a result breadcrumb shows the group; the schemas hide engineering notes
        // in it (parentheticals, <dynamic> tokens), so drop those from display.
        var cleanGroup = function (g) {
            if (!g) return "";
            if (g.indexOf("(") >= 0 || g.indexOf("<") >= 0) return "";
            return g;
        };
        var nameOf = {}, out = [];
        for (var gi = 0; gi < groups.length; gi++)
            for (var ii = 0; ii < groups[gi].items.length; ii++) {
                var it = groups[gi].items[ii];
                nameOf[it.key] = it.name;
                // a page the active provider cannot back is hidden in the rail, so
                // the deep-link path through a search hit must be closed here too.
                if (!hub.needsMet(it)) continue;
                var pkw = sectionKeywords[it.key] || "";
                // the window-manager page answers to the running compositor's own
                // name, read live from the provider rather than a hardcoded list, so
                // a user reaches it by typing the name of the desktop they run.
                if (it.key === "windowmanager" && Settings.provider)
                    pkw += " " + Settings.provider;
                out.push({ section: it.key, sectionName: it.name, group: "", tab: "", label: it.name, desc: "", kw: pkw, key: "", isPage: true });
            }
        // Updates left the rail for the top-right corner button, so it has no
        // page row here; its one setting still surfaces in search, named right.
        nameOf["updates"] = "Updates";
        for (var k in srcs) {
            // rows on a filtered page never surface either, or the gate is cosmetic.
            if (!hub.sectionAvailable(k)) continue;
            var rows = srcs[k] || [];
            for (var ri = 0; ri < rows.length; ri++) {
                var r = rows[ri];
                if (!isSetting(r)) continue;
                if (!Settings.supports(r.caps, r.hostCaps)) continue;
                if (!Settings.modelsKey(r.key)) continue;
                // a setting also matches its option values (h264, dwindle, dark,
                // fahrenheit): index the lowercase ones (skips DisplaysPage's
                // capitalised doc placeholders) so an enum value finds its row.
                var optkw = (r.keywords || "") + " " + (r.opts ? r.opts.filter(function (o) { return typeof o === "string" && /^[a-z0-9][a-z0-9 ._/-]*$/.test(o); }).join(" ") : "");
                out.push({ section: k, sectionName: nameOf[k] || k, group: cleanGroup(r.group), tab: r.tab || "", label: r.label, desc: r.desc || "", kw: optkw, key: r.key || "", isPage: false });
            }
=======
    function keepsakeTextFocused() {
        var window = hub.Window.window;
        var item = window ? window.activeFocusItem : null;
        while (item && item !== hub) {
            var type = String(item).toLowerCase();
            if (type.indexOf("textinput") >= 0 || type.indexOf("textedit") >= 0 ||
                type.indexOf("textfield") >= 0)
                return true;
            item = item.parent;
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
        }
        return false;
    }

    readonly property string sizeClass: hub.width >= 1180 ? "expanded" : hub.wide ? "medium" : "compact"
    readonly property Item search: sidebar.search
    readonly property Item overlayItem: overlayLayer
    // the open page's sections and the one being read, which the sidebar hangs under its line.
    // They come from the page, or from the settings sheet a page wraps (its direct child) while
    // that sheet is the one on show
    readonly property Item outlined: {
        var page = content.item;
        if (!page)
            return null;
        if (page.outline !== undefined)
            return page;
        for (var i = 0; i < page.children.length; i++) {
            var sheet = page.children[i];
            if (sheet.outline !== undefined && sheet.visible)
                return sheet;
        }
        return null;
    }
<<<<<<< port (migration/single-branch)
    function sectionAvailable(s) {
        if (s === "keepsake") return false;
        var it = hub.itemFor(s);
        return it ? hub.needsMet(it) : true;
    }
    // Whether the active provider backs at least one setting on this page, tested
    // against the effective row set under the same supports + modelsKey gate the
    // rows themselves pass. A keyless row (a header or an action) is not a setting
    // the provider models, so it never keeps an otherwise-empty page alive.
    function hasModeledRow(s) {
        var rows = hub.effectiveRows(s);
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            if (!r || !r.key) continue;
            if (!Settings.supports(r.caps, r.hostCaps)) continue;
            if (Settings.modelsKey(r.key)) return true;
=======
    readonly property var outline: hub.outlined ? hub.outlined.outline : []
    readonly property int outlineIndex: hub.outlined ? hub.outlined.currentSection : -1
    function chooseSection(index) {
        if (hub.outlined)
            hub.outlined.chooseSection(index);
    }
    readonly property var changes: Changes
    readonly property bool searching: hub.query.trim().length > 0

    // whether RyoManager is here to take its pages over; the pages are read again with the gate
    property bool managerKnown: false
    property bool manager: false
    Process {
        command: ["sh", "-c", "command -v ryoku-manager"]
        running: true
        onExited: code => {
            Registry.useManager(code === 0);
            hub.manager = code === 0;
            hub.managerKnown = true;
            hub.openPendingStart(false);
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
        }
    }
<<<<<<< port (migration/single-branch)
    // The rows that back a page: the Hub's static schema for it plus the active
    // provider's own schema rows for the same page, so a row that has migrated
    // into the provider still counts. One source, so the gate and the page never
    // read a different row set.
    function effectiveRows(s) {
        var base = hub.sectionRows[s] || [];
        var prov = ProviderSchema.rowsFor(s);
        return (prov && prov.length) ? base.concat(prov) : base;
    }
    function pageFile(s) {
        var map = {
            "plugins": "PluginsPage", "profile": "ProfilePage",
            "subshells": "SubshellsPage", "bar-studio": "BarStudioPage", "desktop": "DesktopPage", "controls": "ControlsPage", "overlays": "OverlaysPage", "session": "SessionPage",
            "layerrules": "LayerRulesPage", "windowrules": "WindowRulesPage",
            "appoverrides": "AppOverridesPage", "animations": "AnimationsPage",
            "input": "InputPage", "keybinds": "KeybindsPage",
            "dictation": "DictationPage", "displays": "DisplaysPage",
            "connections": "ConnectionsPage", "gpu": "GpuPage",
            "updates": "UpdatesPage", "rashin": "RashinPage",
            "recording": "RecordingPage", "performance": "PerformancePage",
            "launcher": "LauncherPage", "lockscreen": "LockscreenPage",
            "fastfetch": "FastfetchPage", "addons": "AddonsPage",
            "nixos-info": "NixOSInfoPage", "credits": "CreditsPage", "gamebar": "GameBarPage"
        };
        map.global = "GlobalPage";
        map["import"] = "ImportPage";
        map.windowmanager = "WindowManagerPage";
        return map[s] ? Qt.resolvedUrl("pages/" + map[s] + ".qml") : "";
    }
    function openPick(r) { picker.openFor(r); }

    // Compositor actions and the live window list for the pages, over the daemon
    // wm seam so no page forks a compositor CLI.
    readonly property var wmWindows: Settings.windows
    readonly property var wmConfigFiles: Settings.configFiles
    function wmSettingsFilename() {
        var files = hub.wmConfigFiles || [];
        for (var i = 0; i < files.length; i++) {
            var leaf = String(files[i]).split("/").pop();
            var dot = leaf.lastIndexOf(".");
            if (dot >= 0)
                return "settings" + leaf.slice(dot);
        }
        return "desktop.json";
    }
    function wmAct(action, args) { Settings.send("wm.act", { action: action, args: args || [] }); }

    // ── the store ─────────────────────────────────────────────────────────
    // draft is the live full map; committed mirrors disk; defs are factory.
    property var draft: ({})
    property var committed: ({})
    property bool pristine: true

    readonly property var defs: ({
        "frameRadius": 9, "roundness": 10, "frameBorder": 59, "frameEnabled": true,
        "frameSmoothing": 8, "frameOpacity": 1, "shadowStrength": 0.63, "shadowSize": 12,
        "frameThickness": 2, "frameCorner": 8,
        "surfaceColor": "#0f1115", "osdRadius": 28, "osdOpacity": 1,
        "fontFamily": "Space Grotesk", "terminalFontFamily": "JetBrainsMono Nerd Font",
        "fontSize": 11, "fontScale": 1.3,
        "frameBars": FrameBars.defaultConfig(),
        "weatherLocation": "", "weatherUnit": "auto", "formatLocale": "",
        "general.clock_format_24_h": false,
        "reloadCover": ReloadCoverModel.empty(),
        "language": "Auto", "barStyle": "karuma", "showJapaneseGloss": true, "obi": {}, "nacre": NacreConfig.defaultConfig(), "qsbar": {}, "dock": {},
        "notifications.show_images": false,
        "deckFrostEnabled": true, "deckFrost": 0.45,
        "clipboard.widthPercent": 65, "clipboard.heightPercent": 42, "clipboard.bottomPercent": 0,
        "clipboard.panelRadius": 18, "clipboard.paneRadius": 12, "clipboard.cardRadius": 9,
        "clipboard.pruneWeekly": false,
        "gamebar.enabled": true, "gamebar.dim": 0.62, "gamebar.fade": 200,
        "gamebar.scale": 1, "gamebar.radius": 14,
        "gamebar.snap": true, "gamebar.snapReach": 9, "gamebar.snapGrid": 24,
        "gamebar.guideGrid": true, "gamebar.gridStep": 48, "gamebar.gridAlpha": 0.28,
        "gamebar.spring": 3.2, "gamebar.damping": 0.58, "gamebar.mass": 1,
        "gamebar.voiceAvatars": 8, "gamebar.voiceDim": true, "gamebar.voiceDimOpacity": 0.5,
        "gamebar.voiceAvatarSize": 52, "gamebar.voiceNames": true,
        "gamebar.voiceControls": true, "gamebar.voiceBgOpacity": 0.72
=======

    readonly property var gate: ({
        manager: hub.manager,
        known: Settings.loaded,
        provider: Settings.provider,
        supports: function (cap) { return Settings.supports(cap); }
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
    })
    // the provider schema is read once a page or search needs it; Home never does
    readonly property bool providerWanted: hub.pageId !== "" || hub.searchArmed

    // provider rows placed in the new pages, refreshed with the provider schema
    readonly property var providerPlaced: {
        if (!hub.providerWanted)
            return ({});
        ProviderSchema.revision;
        var mapped = ProviderMap.mapRows(ProviderSchema.rows);
        if (mapped.unknown.length > 0 && Quickshell.env("RYOKU_HUB_DEV") === "1")
            console.warn("hub: provider rows with no page: " + mapped.unknown.map(r => r.key).join(", "));
        return mapped.pages;
    }

    function providerRowsFor(id) {
        return hub.providerPlaced[id] || [];
    }

    function pageAvailable(id) {
        return Registry.available(id, hub.gate);
    }

    // a window manager setting the window manager reports it cannot keep: its reason, in the
    // provider's words, else "". The row stays choosable so a value it does keep can be picked
    function unhonoredReason(row) {
        if (!row || !row.bind || row.bind.store !== "desktop" || !hub.providerWanted)
            return "";
        ProviderSchema.revision;
        var u = (ProviderSchema.unhonored || []).find(x => x && x.key === "desktop." + row.bind.key);
        return u && u.reason ? String(u.reason) : "";
    }

    function rowAvailable(row) {
        var n = row.needs || {};
        if (!Settings.supports(n.cap, n.hostCap))
            return false;
        if (row.control === "link" && !hub.pageAvailable(Registry.resolve(row.link)))
            return false;
        // a rule property the window manager lists no action for; unknown until the list lands
        if (n.ruleAction && Settings.windowRuleActions.length > 0 && Settings.windowRuleActions.indexOf(n.ruleAction) < 0)
            return false;
        // a look override the window manager neither writes nor lists an action for; unknown until the list lands
        if (n.lookField && Settings.appOverrideFields.length > 0 && Settings.appOverrideFields.indexOf(n.lookField) < 0
                && Settings.windowRuleActions.indexOf(n.orRuleAction) < 0)
            return false;
        if (n.layerRule && hub.layerRuleNames !== null && hub.layerRuleNames.indexOf(n.layerRule) < 0)
            return false;
        // needs.unless: { bind, is: [values] } hides the row while its store reads one of them
        // (a page's own state, such as a profile account); unknown until the store answers
        if (n.unless && n.unless.bind) {
            var said = Changes.value(n.unless.bind);
            if (said !== undefined && (n.unless.is || [true]).some(v => Changes.same(v, said)))
                return false;
        }
        if (row.bind && row.bind.store === "desktop") {
            if (!Settings.modelsKey(Changes.storePath(row.bind.key)))
                return false;
            if (!Changes.desktopReady || Changes.value(row.bind) === undefined)
                return false;
        }
        return true;
    }

    // what the provider's layer rule list can set (its fields and action choices), null until known
    readonly property var layerRuleNames: {
        if (!hub.providerWanted)
            return null;
        ProviderSchema.revision;
        if (!ProviderSchema.ready)
            return null;
        var rows = ProviderSchema.rowsFor("layerrules"), out = [];
        rows.filter(r => r.ctl === "list" && String(r.key).indexOf("[") < 0).forEach(list => {
            (list.fields || []).forEach(f => out.push(f.name));
            var action = rows.find(r => r.key === list.key + "[i].action");
            if (action)
                out = out.concat(action.opts || []);
        });
        return out;
    }

    function summaryContext() {
        Changes.revision;
        Settings.revision;
        Live.revision;
        Attention.items;
        return {
            tr: s => I18n.tr(s),
            settings: k => Settings.get(k),
            desktop: k => Changes.value({ store: "desktop", key: k }),
            text: path => Live.text(path),
            textRead: path => Live.textRead(path),
            latest: Updates.latestName || Updates.latestVersion,
            value: bind => Changes.value(bind),
            topic: name => Live.topic(name),
            config: name => Live.config(name),
            attention: id => Attention.items.find(i => i.id === id) || null,
            bluetooth: () => hub.bluetoothState(),
            language: () => hub.languageName(),
            version: Updates.currentName || Updates.currentVersion,
            distro: SysInfo.sysDistro,
            supports: cap => Settings.supports(cap),
            models: key => Settings.modelsKey(key),
            hostSupports: cap => Host.supports(cap),
            desktopReady: Changes.desktopReady,
            provider: Settings.provider,
            barStyle: Settings.get("barStyle") || "",
            updateReady: Updates.available,
            updateKnown: Updates.lastChecked !== null,
            serviceDown: hub.serviceDown,
            // the outputs the compositor drives now, so turning one off shows at once
            monitors: String(Quickshell.screens.length),
            battery: SysInfo.sysBattery
        };
    }

    // { present, on, connected: [names] }, read from BlueZ as it changes
    function bluetoothState() {
        var a = Bluetooth.defaultAdapter;
        if (!a)
            return { present: false, on: false, connected: [] };
        var connected = Bluetooth.devices.values.filter(d => d.connected).map(d => RyokuUi.BtName.label(d));
        return { present: true, on: a.enabled, connected: connected };
    }

    // the chosen language under its own name, or "System language"
    function languageName() {
        var code = I18n._code(Settings.get("language") || "auto");
        if (!code)
            return I18n.tr("System language");
        var l = I18n.langs.find(x => x.code === code);
        return l ? l.native : code;
    }
    readonly property var summaries: hub.summaryContext()

    // navigation

    function setCategory(id) {
        hub.categoryId = id;
        hub.listMode = "category";
    }

    function leaveCategory() {
        hub.listMode = "home";
    }

    // a dialog or popover left open over the page closes when Settings goes elsewhere, so keys
    // never change a setting under it (notices stay)
    function closeOverlays() {
        var walk = item => {
            (item.children || []).forEach(child => {
                if (child === placards)
                    return;
                if (child.opened === true && typeof child.close === "function")
                    child.close();
                walk(child);
            });
        };
        walk(overlayLayer);
    }

    // a page id, alias or "page/row"; unknown lands on Home
    // quiet: the frame chose the page (a category's tile), so it is not remembered as where the
    // reader left off
    function navigate(target, rowId, quiet) {
        hub.closeOverlays();
        var id = Registry.resolve(target);
        var row = rowId || Registry.rowPart(target);
        if (id === "" || !hub.pageAvailable(id)) {
            hub.goHome();
            return;
        }
        var p = Registry.page(id);
        if (p.handoff) {
            Spawn.runApp(p.handoff, { label: String(p.handoff[0]).replace(/^.*\//, "") });
            return;
        }
        hub.setCategory(p.category);
        hub.narrowView = "work";
        var again = hub.pageId === id;
        if (!again) {
            hub.pageId = id;
            var last = Object.assign({}, hub.lastInCategory);
            last[p.category] = id;
            hub.lastInCategory = last;
            if (quiet !== true) {
                hub.lastSection = id;
                Quickshell.execDetached(["ryoku-hub", "config", "set", "section", id]);
            }
        }
        hub.showContent(row);
        // choosing the open page again returns it to its start (a page with sub-views)
        if (again && !row && content.item && typeof content.item.reset === "function")
            content.item.reset();
        // a narrow window put its drawer away: the keys go to the page it opened
        if (!hub.wide)
            hub.focusContent();
    }

    function goHome() {
        hub.closeOverlays();
        hub.pageId = "";
        hub.leaveCategory();
        hub.searchOpen = false;
        hub.clearSearch();
        hub.narrowView = "work";
        hub.showContent("");
    }

    // the page a category opens on: where it was last, else its first page that opens here
    function categoryStart(id) {
        var pages = Registry.pagesOf(id, hub.gate).filter(p => !p.handoff);
        var last = hub.lastInCategory[id];
        if (last && pages.some(p => p.id === last))
            return last;
        return pages.length > 0 ? pages[0].id : "";
    }

    // a category from Home's list: a wide window opens its page at once; a narrow one draws
    // the sidebar out with the category's folder open, to choose from
    function openCategory(index) {
        var c = Registry.categories[index];
        if (!c)
            return;
        // a category of one page (Ryoku Account, Updates) is that page
        if (c.pages.length === 1) {
            hub.navigate(c.pages[0], "");
            return;
        }
        var start = hub.categoryStart(c.id);
        if (hub.wide && start !== "") {
            if (hub.categoryId !== c.id || hub.pageId === "" || hub.listMode !== "category")
                hub.navigate(start, "", true);
            return;
        }
        hub.closeOverlays();
        sidebar.tree.setExpanded(c.id, true);
        hub.openDrawer();
    }

    // a narrow window draws its sidebar out over the page, with the keys in the tree
    function openDrawer() {
        hub.narrowView = "nav";
        sidebar.tree.focusFirst();
    }
    // a window that grows wide has no drawer to leave open for the next time it narrows
    onWideChanged: {
        if (hub.wide)
            hub.narrowView = "work";
    }

    // a shell word, quoted
    function shq(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'";
    }

    // the user's terminal ($TERMINAL, kitty when unset) runs $1 under the window id $2;
    // each terminal names its window and takes a command its own way
    readonly property string terminalScript: "t=\"${TERMINAL:-kitty}\"; id=\"$2\"; case \"${t##*/}\" in "
        + "foot|footclient) exec \"$t\" --app-id=\"$id\" sh -c \"$1\";; "
        + "kitty) exec \"$t\" --class=\"$id\" sh -c \"$1\";; "
        + "wezterm) exec \"$t\" start -- sh -c \"$1\";; "
        + "ghostty|alacritty) exec \"$t\" --class=\"$id\" -e sh -c \"$1\";; "
        + "*) exec \"$t\" -e sh -c \"$1\";; esac"

    // run a shell line in a terminal window, which waits for Enter before it closes.
    // With done, the terminal is Settings' child: done(ok, code) once it closed (ok false when
    // it could not start) and the process is returned so the caller can stop it. Without
    // done it is launched detached, so closing Settings never cuts the work short
    function runInTerminal(line, windowId, done, closeText) {
        var full = line + "; printf '\\n%s\\n' " + hub.shq(closeText || I18n.tr("Press Enter to close this window.")) + "; read -r _";
        var argv = ["sh", "-c", hub.terminalScript, "sh", full, windowId || "dev.ryoku.settings"];
        if (!done) {
            Spawn.runApp(argv, { label: "terminal" });
            return null;
        }
        return Changes.run(argv, function (ok, out, err, code) { done(ok, code); });
    }

    // the one way Settings logs out: it asks first, Cancel focused
    function logOut() {
        hub.confirm({
            title: I18n.tr("Log out now?"),
            text: I18n.tr("Every open app closes, and work you have not saved is lost."),
            actionText: I18n.tr("Log out")
        }, () => Spawn.run(Registry.logOut));
    }

    function openUsersProfile(profileId) {
        hub.usersProfileId = String(profileId || "");
        hub.navigate("users", "");
    }

    // a confirmation over the whole window: yes() on Confirm, no() on anything
    // else; with options.timeout (seconds) it counts down and answers no by itself
    function confirm(options, yes, no) {
        confirmLoader.active = true;
        var d = confirmLoader.item;
        d.title = options.title || "";
        d.lead = options.text || "";
        d.actionText = options.actionText || I18n.tr("Confirm");
        d.cancelText = options.cancelText || I18n.tr("Cancel");
        d.destructive = options.destructive !== false;
        d.requiredName = options.requiredName || "";
        d.yes = yes || null;
        d.no = no || null;
        d.opener = options.opener || hub.pointerOpener();
        d.remaining = options.timeout > 0 ? Math.round(options.timeout) : 0;
        d.reset();
        d.open();
        if (d.remaining > 0)
            countdown.restart();
    }

    // icon buttons take no focus, so the pointer tells which control asked for a dialog
    HoverHandler {
        id: pointer
    }
    function pointerOpener() {
        var focused = hub.Window.activeFocusItem;
        if (!pointer.hovered || (focused && focused.visualFocus === true))
            return null;
        var item = hub, x = pointer.point.position.x, y = pointer.point.position.y, found = null;
        for (var next = item.childAt(x, y); next; next = item.childAt(x, y)) {
            var local = item.mapToItem(next, x, y);
            item = next;
            x = local.x;
            y = local.y;
            if (typeof item.clicked === "function" && item.pressed !== undefined && item.hovered === true)
                found = item;
        }
        return found;
    }

    // how much of the work pane's foot the newest notice covers, so pages keep controls above it
    readonly property real noticeInset: placards.cards.length > 0 && placards.cards[0]
        ? placards.cards[0].height + LithicTokens.space.s4 : 0

    // the sheet's small life at rest runs only while Settings is the focused window
    Binding {
        target: Ambient
        property: "on"
        value: !!hub.Window.window && hub.Window.window.active && !Lithic.reduceMotion
    }
    // how far the open page is read, 0..1, or -1 for one that does not scroll
    readonly property real readProgress: hub.outlined && hub.outlined.readProgress !== undefined
        ? hub.outlined.readProgress : -1
    readonly property bool pageScrolled: !!hub.outlined && hub.outlined.headAway === true

    // the desktop service unreachable for a few seconds (a short gap at start is normal)
    property bool serviceDown: false
    Timer {
        interval: 3000
        running: !Bus.connected
        onTriggered: hub.serviceDown = true
    }
    Connections {
        target: Bus
        function onConnectedChanged() {
            if (Bus.connected)
                hub.serviceDown = false;
        }
    }

    // the keys go to what the work pane shows
    function focusContent() {
        if (content.item)
            content.item.forceActiveFocus(Qt.OtherFocusReason);
        else
            hub.forceActiveFocus(Qt.OtherFocusReason);
    }

    // the search closes, and a narrow window puts the sidebar away again
    function closeSearch() {
        hub.searchOpen = false;
        if (!hub.wide)
            hub.narrowView = "work";
        hub.focusContent();
    }

    // an empty search that lost the keys is over
    function searchLeftField() {
        searchLeft.restart();
    }
    Timer {
        id: searchLeft
        interval: 0
        onTriggered: {
            if (search.activeFocus || hub.searching || !hub.searchOpen)
                return;
            hub.searchOpen = false;
        }
    }

    // Escape and Alt+Left: results, then the search field, then the page, then Home, then the
    // window
    function back() {
        if (hub.searching) {
            hub.clearSearch();
            return;
        }
        // a search opened and left empty: Escape leaves the field, never the window
        if (search.activeFocus || (hub.searchOpen && hub.listMode === "home")) {
            hub.closeSearch();
            return;
        }
        if (!hub.wide && hub.narrowView === "nav") {
            hub.narrowView = "work";
            hub.focusContent();
            return;
        }
        // a page with its own sub-view steps out of it first; back() returns true when it did
        if (hub.pageId !== "" && content.item && typeof content.item.back === "function" && content.item.back())
            return;
        if (hub.listMode !== "home") {
            hub.goHome();
            // the keys stay in the work pane: Home's first control takes them, so Tab goes on
            // there, not to the sidebar
            if (content.item) {
                var first = content.item.nextItemInFocusChain(true);
                var inside = false;
                for (var p = first; p; p = p.parent)
                    inside = inside || p === content.item;
                if (first && inside)
                    first.forceActiveFocus(Qt.TabFocusReason);
                else
                    content.item.forceActiveFocus(Qt.OtherFocusReason);
            }
            return;
        }
        hub.requestQuit();
    }

    function requestQuit() {
        if (hub.quitting)
            return;
        hub.quitting = true;
        Changes.flush(() => Qt.quit());
    }

    // the work pane: Home or a page (a hand-off page never opens here)
    function showContent(rowId) {
        var key = hub.pageId === "" ? "home" : hub.pageId;
        if (key !== hub.loadedKey || content.failed) {
            content.pendingRow = "";
            var p = hub.pageId === "" ? null : Registry.page(hub.pageId);
            if (p && p.file)
                content.show(key, Qt.resolvedUrl("pages/" + p.file + ".qml"));
            else
                content.show(key, Qt.resolvedUrl("components/Home.qml"));
            rise.restart();
        }
        if (rowId) {
            if (content.item)
                content.item.focusRow(rowId);
            else
                content.pendingRow = rowId;
        }
    }

    // search

    // the search is the sidebar's; a narrow window draws the sidebar out for it
    function focusSearch() {
        hub.searchOpen = true;
        if (!hub.wide)
            hub.narrowView = "nav";
        search.forceActiveFocus();
        search.selectAll();
    }

    function clearSearch() {
        search.clear();
        hub.query = "";
    }

    readonly property var synonyms: ({
        "transparency": "opacity", "transparent": "opacity", "seethrough": "opacity", "opacity": "transparency",
        "darkmode": "dark", "lightmode": "light", "color": "colour", "colour": "color",
        "hotkey": "shortcut", "hotkeys": "shortcuts", "keybind": "shortcut", "keybinds": "shortcuts",
        "wifi": "wi-fi network", "internet": "network wi-fi", "monitor": "display", "monitors": "displays",
        "resolution": "displays", "rounding": "corners radius", "corners": "rounding", "radius": "corners",
        "frost": "blur", "glass": "blur", "titlebar": "title bars", "titlebars": "title bars",
        "gap": "gaps", "spacing": "gaps", "screenshot": "capture", "recording": "capture",
        "dictation": "voice typing", "speech": "voice typing", "lock": "lock screen", "screensaver": "lock screen",
        "startup": "startup apps", "autostart": "startup", "gpu": "graphics", "battery": "power",
        "font": "fonts", "cursor": "pointer", "outline": "border", "frame": "border"
    })

    // "Category › Page › Section"; a page named like its category ("Updates › Updates") shows once
    function entryCrumb(parts) {
        return parts.filter((p, i) => p && p.length > 0 && p !== parts[i - 1]).join(" › ");
    }

    function both(text) {
        var t = I18n.tr(text);
        return t === text ? text : text + " " + t;
    }

    function schemaFor(file) {
        return Schemas.forFile(file, shellIndex.item ? shellIndex.item.index : null);
    }

    // the search index is built when search is first used, then once per change to what it
    // reads: the revisions one change moves arrive apart, so rebuilds wait a moment to gather
    property bool searchArmed: false
    // the bar style in use's own options editor ("nacre", "frame-rails" or none): the Bar page
    // shows only that editor's option rows, so search lists only those
    LazyLoader {
        id: shellIndex
        active: hub.searchArmed
        ShellIndexFile {}
    }
    readonly property string barEditor: {
        Settings.revision;
        var index = shellIndex.item ? shellIndex.item.index : null;
        if (!index)
            return "";
        var style = String(Settings.get("barStyle") || "") || index.fallback;
        var entry = ShellIndex.items(index, ["subshells"]).find(e => e.id === style);
        return entry && entry.settings ? String(entry.settings.hubEditor || "") : "";
    }
    readonly property var searchSources: hub.searchArmed ? [hub.manager, Settings.revision, Settings.loaded, Settings.provider, ProviderSchema.revision,
        ProviderSchema.ready, Changes.desktopReady, Changes.revision, Host.ready, hub.barEditor, shellIndex.item ? shellIndex.item.index : null,
        I18n.tr("Search settings")] : []
    onSearchSourcesChanged: {
        if (hub.searchArmed)
            searchRebuild.restart();
    }
    onSearchingChanged: {
        if (hub.searching)
            hub.armSearch();
    }
    function armSearch() {
        if (hub.searchArmed)
            return;
        hub.searchArmed = true;
        searchIndex.setEntries(hub.buildSearchEntries());
        // arming itself moved the sources; the build above already covers them
        searchRebuild.stop();
    }
    Timer {
        id: searchRebuild
        interval: 150
        onTriggered: searchIndex.setEntries(hub.buildSearchEntries())
    }

    function buildSearchEntries() {
        var out = [];
        var ids = Registry.allPageIds();
        for (var i = 0; i < ids.length; i++) {
            var id = ids[i];
            if (!hub.pageAvailable(id))
                continue;
            var p = Registry.page(id);
            var cat = Registry.category(p.category);
            var kw = p.keywords.join(" ") + " " + hub.both(cat.label);
            if (id === "window-manager" && Settings.provider)
                kw += " " + Settings.provider;
            out.push({
                kind: p.handoff ? "handoff" : "page", page: id, row: "", command: p.handoff || [],
                display: I18n.tr(p.title), label: hub.both(p.title), desc: "", kw: kw,
                group: "", tab: "", sectionName: hub.both(cat.label), isPage: true,
                groupKey: id, groupTitle: I18n.tr(p.title), crumb: I18n.tr(cat.label)
            });
            var schema = hub.schemaFor(p.file);
            if (!schema || p.handoff)
                continue;
            var titles = {};
            for (var s = 0; s < schema.sections.length; s++)
                titles[schema.sections[s].id] = schema.sections[s].title;
            var rows = schema.rows.concat(hub.providerRowsFor(id));
            // each section is a result of its own, landing on its first row, unless a row
            // of that section already carries the same words; a section left with only its note
            // (nothing this window manager offers there) lands on the section itself
            for (var t = 0; t < schema.sections.length; t++) {
                var section = schema.sections[t];
                var first = rows.find(x => x.section === section.id && x.more !== true && hub.rowAvailable(x))
                    || rows.find(x => x.section === section.id && hub.rowAvailable(x));
                var same = rows.some(x => x.section === section.id && String(x.label).toLowerCase() === String(section.title).toLowerCase());
                // the page shows the note only for a section that has rows, none of them offered
                var noteOnly = !first && !!section.missing && rows.some(x => x.section === section.id);
                if (same || (!first && !noteOnly))
                    continue;
                out.push({
                    kind: "row", page: id, row: first ? first.id : section.id, command: [],
                    display: I18n.tr(section.title), label: hub.both(section.title), desc: "", kw: "",
                    group: hub.both(section.title), tab: "", sectionName: hub.both(p.title), isPage: false,
                    groupKey: id, groupTitle: I18n.tr(p.title),
                    crumb: hub.entryCrumb([I18n.tr(cat.label), I18n.tr(p.title)])
                });
            }
            for (var r = 0; r < rows.length; r++) {
                var row = rows[r];
                if (!hub.rowAvailable(row) || (row.editor && row.editor !== hub.barEditor))
                    continue;
                var sec = titles[row.section] || "";
                var opts = (row.options || []).map(o => hub.both(o.label)).join(" ");
                out.push({
                    kind: "row", page: id, row: row.id, command: [],
                    display: I18n.tr(row.label), label: hub.both(row.label),
                    desc: row.detail ? hub.both(row.detail) : "",
                    kw: (row.keywords || []).join(" ") + " " + opts,
                    group: hub.both(sec), tab: "", sectionName: hub.both(p.title), isPage: false,
                    groupKey: id, groupTitle: I18n.tr(p.title),
                    crumb: hub.entryCrumb([I18n.tr(cat.label), I18n.tr(p.title), I18n.tr(sec)])
                });
            }
        }
        var wp = Registry.page("wallpaper-colours");
        for (var h = 0; h < Registry.handoffEntries.length; h++) {
            var e = Registry.handoffEntries[h];
            out.push({
                kind: "handoff", page: "wallpaper-colours", row: "", command: e.command,
                display: I18n.tr(e.label), label: hub.both(e.label), desc: "", kw: e.keywords.join(" "),
                group: "", tab: "", sectionName: hub.both(wp.title), isPage: false,
                groupKey: "wallpaper-colours", groupTitle: I18n.tr(wp.title),
                crumb: hub.entryCrumb([I18n.tr("Appearance"), I18n.tr(wp.title)])
            });
        }
        // Home's own look: the profile opens its editor
        var looks = [
            { label: "Customise Home", detail: "Your figure, name and words, and which parts Home shows", studio: "picture",
              kw: "profile hero picture image avatar banner name tagline figure dashboard" },
            { label: "Adjust your card's picture", detail: "Zoom, move and tune your own picture, as a photo or in dots", studio: "adjust",
              kw: "image photo zoom crop resize position brightness contrast colour dither dots black white" },
            { label: "System card", detail: "Your computer as a trading card, its rarity, and sharing its picture", studio: "share",
              kw: "system card trading card rarity holo secret rare share copy save flex pokemon" },
            { label: "Badge", detail: "Your badge, request code and own card design", studio: "badge",
              kw: "badge team tester contributor code certificate request design wear custom card" },
            { label: "Show the card on Home", detail: "Home opens on the plate or on your system card", studio: "layout",
              kw: "home view card plate layout start page" },
            { label: "Card binder", detail: "Collect friends' cards and compare your machines", studio: "binder",
              kw: "binder trade cards friends collection compare paste" }
        ];
        for (var k = 0; k < looks.length; k++)
            out.push({
                kind: "home", studio: looks[k].studio, page: "", row: "", command: [],
                display: I18n.tr(looks[k].label), label: hub.both(looks[k].label), desc: hub.both(looks[k].detail), kw: looks[k].kw,
                group: "", tab: "", sectionName: hub.both("Home"), isPage: false,
                groupKey: "home", groupTitle: I18n.tr("Home"), crumb: I18n.tr("Home")
            });
        return out;
    }

    HubSearchIndex {
        id: searchIndex
        Component.onCompleted: setSynonyms(hub.synonyms)
    }

    // the index splits entries on "_", "-", "." and "/", so the query is split the same way
    // ("wpa_supplicant", "user.zsh")
    readonly property string searchText: hub.query.replace(/[_\-.\/]+/g, " ")
    // the index scores each word; an entry that holds the query as a whole phrase (in its name,
    // words or detail) comes first, keeping the index's order otherwise
    readonly property var results: {
        var found = searchIndex.revision >= 0 && hub.searching ? searchIndex.query(hub.searchText, 60) : [];
        var plain = s => String(s || "").replace(/[_\-.\/]+/g, " ").replace(/\s+/g, " ").trim().toLowerCase();
        var phrase = plain(hub.searchText);
        if (phrase.indexOf(" ") < 0)
            return found;
        var holds = e => plain(e.display).indexOf(phrase) >= 0 || plain(e.kw).indexOf(phrase) >= 0 || plain(e.desc).indexOf(phrase) >= 0;
        return found.filter(holds).concat(found.filter(e => !holds(e)));
    }
    readonly property var nearby: {
        if (!hub.searching || hub.results.length > 0)
            return [];
        var seen = {}, out = [];
        var words = hub.searchText.toLowerCase().split(/\s+/).filter(w => w.length >= 3);
        for (var i = 0; i < words.length && out.length < 3; i++) {
            var hits = searchIndex.query(words[i].slice(0, 3), 20);
            for (var j = 0; j < hits.length && out.length < 3; j++)
                if (hits[j].isPage && !seen[hits[j].page]) {
                    seen[hits[j].page] = true;
                    out.push(hits[j]);
                }
        }
        return out;
    }

    // Home's look: its editor opens over Home
    function customiseHome(tab) {
        hub.goHome();
        if (content.item && typeof content.item.customise === "function")
            content.item.customise(tab || "picture");
    }


    function openBinder() {
        hub.goHome();
        if (content.item && typeof content.item.openBinder === "function")
            content.item.openBinder();
    }
    function choose(entry) {
        if (!entry)
            return;
        if (entry.kind === "handoff") {
            Spawn.runApp(entry.command, { label: String(entry.command[0]).replace(/^.*\//, "") });
            return;
        }
        if (entry.kind === "home") {
            if (entry.studio === "binder")
                hub.openBinder();
            else
                hub.customiseHome(entry.studio);
            return;
        }
        hub.navigate(entry.page, entry.row);
        // a narrow window showed the results in the page's place: the search is done with
        if (!hub.wide) {
            hub.searchOpen = false;
            hub.clearSearch();
        }
        // the keyboard follows the choice into the page; its landing then takes the row
        if (content.item)
            content.item.forceActiveFocus(Qt.OtherFocusReason);
    }

    // Up and Down in the search: through the results, or down into the tree
    function moveCursor(delta) {
        if (hub.searching)
            sidebar.results.move(delta);
        else if (delta > 0)
            sidebar.tree.focusFirst();
    }

    function openCursor() {
        if (hub.searching)
            sidebar.results.activate();
    }

    Keys.onPressed: event => {
        if (hub.keepsakeOpen) {
            if (event.key === Qt.Key_Escape) hub.keepsakeOpen = false;
            event.accepted = true;
            return;
        }
        var ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        if (ctrl && (event.key === Qt.Key_K || event.key === Qt.Key_F)) {
            hub.focusSearch();
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_Z) {
            // on a page, the newest change made there; on Home, the newest of all
            Changes.undo(hub.pageId);
            event.accepted = true;
        } else if (event.key === Qt.Key_Slash && event.modifiers === Qt.NoModifier) {
            hub.focusSearch();
            event.accepted = true;
        } else if (event.key === Qt.Key_Left && (event.modifiers & Qt.AltModifier)) {
            hub.back();
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape) {
            hub.back();
            event.accepted = true;
        } else if (ctrl && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
            hub.flipPage(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1);
            event.accepted = true;
        } else if (!hub.keepsakeTextFocused()) {
            var key = event.key === Qt.Key_W ? "W" : event.key === Qt.Key_S ? "S"
                : event.key === Qt.Key_A ? "A" : event.key === Qt.Key_D ? "D" : "";
            var next = Keepsake.step(hub.keepsakeIndex, hub.keepsakeLastAt, key,
                Date.now(), event.modifiers !== Qt.NoModifier, event.isAutoRepeat);
            hub.keepsakeIndex = next.index;
            hub.keepsakeLastAt = next.at;
            if (next.complete) {
                hub.keepsakeOpen = true;
                event.accepted = true;
            }
        } else {
            hub.keepsakeIndex = 0;
            hub.keepsakeLastAt = 0;
        }
    }

    // Ctrl+Tab and Ctrl+Shift+Tab leaf through the pages in the tree's order, as an editor
    // steps through its open files; from Home they start at the first page or the last
    function flipPage(direction) {
        var ids = Registry.allPageIds().filter(id => hub.pageAvailable(id) && !Registry.page(id).handoff);
        if (ids.length === 0)
            return;
        var at = ids.indexOf(hub.pageId);
        var next = at < 0 ? (direction > 0 ? 0 : ids.length - 1) : (at + direction + ids.length) % ids.length;
        hub.navigate(ids[next], "");
    }

    Process {
        command: ["ryoku-hub", "config", "get", "section"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
<<<<<<< port (migration/single-branch)
                if (hub.navigated)
                    return;
                var s = hub.canonicalSection(this.text.trim());
                if (s === "keepsake") return;
                if (s && hub.pageFile(s) !== "" && hub.sectionAvailable(s)) hub.section = s;
=======
                if (hub.lastSection === "")
                    hub.lastSection = this.text.trim();
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
            }
        }
    }

    Connections {
        target: Changes
        function onAnnounced(entry) { placards.announce(entry); }
        function onUndone(entry) {
            var key = Changes.keyOf(entry.bind);
            placards.cards.filter(p => p.key === key).forEach(p => p.close());
        }
    }

    Component.onCompleted: {
        // a deep link from the launcher arrives with the process, so Home is never built first
        hub.pendingStart = Quickshell.env("RYOKU_HUB_START") || "";
        var startId = hub.pendingStart === "" ? "" : Registry.resolve(hub.pendingStart);
        var startPage = startId !== "" ? Registry.page(startId) : null;
        if (startPage && !startPage.handoff) {
            // the first frame already shows the page's category, only the page waits
            hub.setCategory(startPage.category);
        } else {
            hub.leaveCategory();
        }
        hub.narrowView = "work";
        if (hub.pendingStart === "") {
            hub.showContent("");
            return;
        }
        startLimit.start();
    }

    // the start page is built once the window has shown its first frame, so the window comes up
    // as fast as Home's; a page gated on what the desktop supports opens once the settings frame
    // says it can
    property string pendingStart: ""
    property bool framed: false
    function openPendingStart(force) {
        if (hub.pendingStart === "")
            return;
        var id = Registry.resolve(hub.pendingStart);
        if (!force && (!hub.framed || !hub.managerKnown || id === "" || !hub.pageAvailable(id)))
            return;
        var start = hub.pendingStart;
        hub.pendingStart = "";
        startLimit.stop();
        // a page another app opens leaves nothing to show here, so Home is behind it
        if (id !== "" && Registry.page(id).handoff)
            hub.goHome();
        hub.navigate(start, "");
    }
    Connections {
        target: hub.Window.window
        enabled: !hub.framed
        function onFrameSwapped() {
            hub.framed = true;
            hub.openPendingStart(false);
        }
    }
    Connections {
        target: Settings
        function onRevisionChanged() { hub.openPendingStart(false); }
    }
    // a page the desktop never offers lands on Home, as a deep link to it always has
    Timer {
        id: startLimit
        interval: 3000
        onTriggered: hub.openPendingStart(true)
    }

<<<<<<< port (migration/single-branch)
    Keys.onEscapePressed: {
        if (hub.keepsakeOpen) { hub.keepsakeOpen = false; return; }
        else if (diffPop.open) diffPop.open = false;
        else if (hub.query !== "") { hub.query = ""; searchField.clear(); hub.searchCursor = 0; }
        else hub.requestQuit();
    }
    Keys.onPressed: (e) => {
        if ((e.key === Qt.Key_K || e.key === Qt.Key_F) && (e.modifiers & Qt.ControlModifier)) {
            searchField.grabFocus();
            e.accepted = true;
            return;
        }
        if (hub.keepsakeTextFocused()) {
            hub.keepsakeIndex = 0;
            return;
        }
        const letter = e.key === Qt.Key_W ? "W" : e.key === Qt.Key_S ? "S"
            : e.key === Qt.Key_A ? "A" : e.key === Qt.Key_D ? "D" : "";
        const next = Keepsake.step(hub.keepsakeIndex, hub.keepsakeLastAt, letter,
            Date.now(), e.modifiers !== Qt.NoModifier, e.isAutoRepeat);
        hub.keepsakeIndex = next.index;
        hub.keepsakeLastAt = next.at;
        if (next.complete) {

            hub.navigated = true;
            hub.keepsakeOpen = true;
            e.accepted = true;
        }
    }

    // ── rail ────────────────────────────────────────────────────────────
    Item {
        id: rail
        anchors { left: parent.left; top: parent.top; bottom: bar.top }
        width: Tokens.railW
        Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Tokens.line }

        Column {
            id: railHead
            anchors { left: parent.left; right: parent.right; top: parent.top }
            anchors.margins: Tokens.s5
            spacing: Tokens.s4

            // the masthead as a poster plate: framed, register-ticked, with the
            // seal and a /// mark. The reference sheet's title block, scaled down.
            Rectangle {
                width: parent.width
                height: 64
                color: "transparent"
                radius: Tokens.radius
                border.width: Tokens.border
                border.color: Tokens.line
                Row {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter; leftMargin: Tokens.s4 }
                    spacing: Tokens.s3
                    Text { text: hub.brandMark; color: Tokens.ink; font.family: Tokens.jp; font.pixelSize: 22 }
                    Column {
                        spacing: 1
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            text: I18n.tr("RYOKU NIX"); color: Tokens.ink; font.family: Tokens.ui
                            font.pixelSize: 14; font.weight: Font.Medium; font.letterSpacing: 2.4
                        }
                        Text {
                            text: I18n.tr("SETTINGS"); color: Tokens.inkMuted
                            font.family: Tokens.mono; font.pixelSize: 10; font.letterSpacing: 1.4
                        }
                    }
                }
            }
            Field {
                id: searchField
                width: parent.width
                toolbar: true
                placeholder: I18n.tr("Search settings…")
                onEdited: (t) => { hub.query = t; hub.searchCursor = 0 }
                onAccepted: hub.activateSearch(hub.searchCursor)
                Keys.onUpPressed: (e) => {
                    if (hub.searchResults.length === 0) return;
                    hub.searchCursor = (hub.searchCursor - 1 + hub.searchResults.length) % hub.searchResults.length;
                    searchList.positionViewAtIndex(hub.searchCursor, ListView.Contain);
                    e.accepted = true;
                }
                Keys.onDownPressed: (e) => {
                    if (hub.searchResults.length === 0) return;
                    hub.searchCursor = (hub.searchCursor + 1) % hub.searchResults.length;
                    searchList.positionViewAtIndex(hub.searchCursor, ListView.Contain);
                    e.accepted = true;
                }
            }
        }

        // The one global switch at the foot: Advanced reveals the deep per-page
        // knobs inside a schema page (the rail always lists every section). It
        // persists and restores at startup by `advancedGet` / the settings
        // daemon.
        Item {
            id: advToggle
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            anchors.leftMargin: Tokens.s5; anchors.rightMargin: Tokens.s5
            anchors.bottomMargin: Tokens.s4
            height: Tokens.ctlH
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: -Tokens.s3 }
                height: 1; color: Tokens.lineSoft
            }
            Text {
                anchors { left: parent.left; right: advSw.left; rightMargin: Tokens.s3; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: I18n.tr("Advanced")
                color: hub.advanced ? Tokens.ink : Tokens.inkMuted
                font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                font.weight: Font.Medium; font.letterSpacing: Tokens.trackLabel
            }
            Sw {
                id: advSw
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                on: hub.advanced
                onToggled: (v) => hub.advanced = v
            }
        }

        Flickable {
            id: navFlick
            anchors { left: parent.left; right: parent.right; top: railHead.bottom; bottom: advToggle.top }
            anchors.margins: Tokens.s5
            anchors.topMargin: Tokens.s4
            contentHeight: nav.height
            clip: true
            ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
            WheelScroll { }

            // keep the active section on screen: jumping there by search, IPC or
            // a config-restored section must never leave the selection clipped at
            // the rail edge. Only scrolls when the item is actually off-screen,
            // and animates the scroll, so an in-view click never jumps the rail.
            function reveal(it) {
                var y = it.mapToItem(nav, 0, 0).y;
                if (y >= contentY && y + it.height <= contentY + height)
                    return;
                var max = Math.max(0, nav.height - height);
                railScroll.to = Math.max(0, Math.min(y - height / 2, max));
                railScroll.restart();
            }
            NumberAnimation {
                id: railScroll
                target: navFlick; property: "contentY"
                duration: Tokens.move; easing.type: Tokens.ease
            }

            Column {
                id: nav
                width: navFlick.width - 12
                spacing: 0

                Repeater {
                    model: hub.groups
                    Column {
                        id: grp
                        required property var modelData
                        required property int index
                        width: nav.width
                        spacing: 0

                        // a breath between groups, so the rail reads as clusters
                        // rather than one long list of rows
                        Item { width: 1; height: grp.index === 0 ? 0 : Tokens.s2 }

                        // which group holds the open section: its header lifts up
                        // the ink ramp (faint -> dim) as a quiet "you are here",
                        // monochrome, never a colour, so the bone-plate item stays
                        // the one emphasis.
                        readonly property bool activeGroup: grp.modelData.items.some(function (i) { return i.key === hub.section; })

                        Item {
                            // the header shows only while the group has a visible
                            // item: a section the active provider cannot back, or a
                            // power-user (adv) section with Advanced off, drops out,
                            // and a group whose every item drops out folds its header
                            // away instead of leaving a bare label. The open section
                            // always counts, so you never lose your place.
                            readonly property bool anyShown: grp.modelData.items.some(function (i) {
                                return hub.needsMet(i) && (!i.adv || hub.advanced || hub.section === i.key);
                            })
                            width: parent.width
                            height: !anyShown ? 0 : (grp.modelData.name === "" ? Tokens.s4 : 34)
                            visible: anyShown
                            Row {
                                visible: grp.modelData.name !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.bottomMargin: 2
                                spacing: Tokens.s2
                                // the poster's plate numerals: each group carries
                                // its index, 01..05, in tabular mono.
                                Text {
                                    text: (grp.index + 1 < 10 ? "0" : "") + (grp.index + 1)
                                    color: grp.activeGroup ? Tokens.inkDim : Tokens.inkFaint
                                    font.family: Tokens.mono; font.pixelSize: 9
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    text: I18n.tr(grp.modelData.name); color: grp.activeGroup ? Tokens.inkDim : Tokens.inkFaint
                                    font.family: Tokens.ui; font.pixelSize: 9
                                    font.weight: Font.Medium; font.letterSpacing: 2
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Rectangle {
                                    width: Math.max(0, nav.width - 130); height: 1; color: Tokens.lineSoft
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Rectangle {
                                    width: 1; height: 5; color: grp.activeGroup ? Tokens.lineStrong : Tokens.line
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.verticalCenterOffset: -2
                                }
                            }
                        }

                        Repeater {
                            model: grp.modelData.items
                            Item {
                                id: navItem
                                required property var modelData
                                // Advanced off hides the power-user (adv) sections
                                // from the rail while search still reaches them; a
                                // section the active provider cannot back is hidden
                                // outright and unreachable. The open section stays put
                                // so turning Advanced off never strands you on a page
                                // the rail no longer lists.
                                readonly property bool shown: hub.needsMet(modelData)
                                    && (!modelData.adv || hub.advanced || hub.section === modelData.key)
                                width: nav.width
                                height: shown ? 36 : 0
                                visible: shown
                                readonly property bool sel: hub.section === modelData.key
                                onSelChanged: if (sel) navFlick.reveal(navItem)
                                Component.onCompleted: if (sel) navFlick.reveal(navItem)

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.topMargin: 1; anchors.bottomMargin: 1
                                    radius: Tokens.radius
                                    color: navItem.sel ? Tokens.bone : (nh.hovered ? Tokens.tint10 : "transparent")
                                    Behavior on color { ColorAnimation { duration: Tokens.snap } }
                                }
                                // selection is typography, never a coloured bar:
                                // the live section takes the sheet's // lead. On
                                // the right, every item carries its kanji seal,
                                // Latin and Japanese sitting side by side.
                                Row {
                                    x: Tokens.s3
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Tokens.s2
                                    Text {
                                        id: navLead
                                        visible: navItem.sel
                                        text: "//"
                                        color: Tokens.inkOnBoneDim
                                        font.family: Tokens.mono; font.pixelSize: 11
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        id: navLatin
                                        text: I18n.tr(navItem.modelData.name)
                                        color: navItem.sel ? Tokens.inkOnBone : Tokens.inkDim
                                        font.family: Tokens.ui; font.pixelSize: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        elide: Text.ElideRight
                                        width: Math.max(0, navKana.x - Tokens.s2 - Tokens.s3
                                            - (navItem.sel ? navLead.width + Tokens.s2 : 0))
                                        Behavior on color { ColorAnimation { duration: Tokens.snap } }
                                    }
                                }
                                Text {
                                    id: navKana
                                    anchors { right: parent.right; rightMargin: Tokens.s3; verticalCenter: parent.verticalCenter }
                                    text: hub.showJapaneseGloss ? (hub.jpName[navItem.modelData.key] || "") : ""
                                    color: navItem.sel ? Tokens.inkOnBoneDim : Tokens.inkFaint
                                    font.family: Tokens.jp; font.pixelSize: 12
                                    Behavior on color { ColorAnimation { duration: Tokens.snap } }
                                }
                                HoverHandler { id: nh; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: { hub.query = ""; searchField.clear(); hub.section = navItem.modelData.key } }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── the page ──────────────────────────────────────────────────────────
    Item {
        id: pageArea
        // full/framed and the ledger are derived from the section via the sets
        // above, never the loaded item, so the chrome holds still through an
        // async page swap (only the page content fades). A porting page (no
        // file) stays framed too.
        // the section on screen, not the one just clicked: the incoming page
        // loads async, and until it reveals the outgoing page keeps its own
        // frame (a porting page never loads, so it takes the click).
        readonly property string laidOut: hub.pageFile(hub.section) === "" ? hub.section : pageHost.shown
        readonly property bool full: hub.pageFile(pageArea.laidOut) !== "" && !hub.framedSet[pageArea.laidOut]
        anchors.top: parent.top
        anchors.bottom: pageArea.full ? parent.bottom : bar.top
        anchors.topMargin: pageArea.full ? 0 : Tokens.s5
        anchors.bottomMargin: pageArea.full ? 0 : Tokens.s3
        // Framed pages fill the window beside the rail: the Hub opens
        // page-wide, and a page that refuses the width it was given wastes it.
        // Nothing needs a global cap -- a page that reads better on a shorter
        // measure (a paragraph, a list, a release note) caps its own blocks, and
        // a grid page caps itself through its cards. Placed by `x` alone (an
        // anchor here would silently win and pin the page to the rail).
        width: parent.width - rail.width - (pageArea.full ? 0 : 2 * Tokens.s6)
        x: rail.width + (pageArea.full
            ? 0
            : Math.max(Tokens.s6, Math.round((parent.width - rail.width - width) / 2)))

        // Each page has its own loader: the incoming page loads async into a
        // hidden loader, then takes over with a settle slide in the direction
        // of the navigation, so the content never blanks to bare paper
        // mid-swap (that blank was the "flicker on section change") and never
        // sits half-transparent over its successor (the crossfade read as the
        // words flashing). The visible page is never disturbed while another
        // loads, even on rapid switches, and a stale load from a superseded
        // switch never reveals. A page left recently is still loaded and
        // takes over at once.
        Item {
            id: pageHost
            anchors.fill: parent
            clip: true
            readonly property string src: hub.pageFile(hub.section)
            property Item front: null
            // the loader parked mid-slide, waiting for its exit to finish
            property Item parking: null
            // the settle slide: content enters from the direction of travel and
            // its predecessor leaves the other way, both fully opaque. A
            // crossfade put two half-transparent pages on screen at once, which
            // read as the words flashing.
            property int dir: 1
            readonly property int slide: Tokens.s6 * 2
            // the rail/router set `section` before the async load lands, so the
            // direction of travel is decided here, once, off the section the
            // screen is still showing.
            property string shown: hub.section
            Connections {
                target: hub
                function onSectionChanged() {
                    pageHost.dir = pageHost.indexOf(hub.section) >= pageHost.indexOf(pageHost.shown) ? 1 : -1;
                }
            }
            function indexOf(section) {
                var n = 0;
                for (var gi = 0; gi < hub.groups.length; gi++)
                    for (var ii = 0; ii < hub.groups[gi].items.length; ii++) {
                        var it = hub.groups[gi].items[ii];
                        if (!hub.needsMet(it)) continue;
                        if (it.key === section) return n;
                        n++;
                    }
                return -1;
            }
            onSrcChanged: pageHost.swap()
            Component.onCompleted: pageHost.swap()
            // A page stays loaded for a short while after it is left, so
            // going back to it is instant instead of a fresh load. Kept short
            // and few: pages read their data when they load and some poll
            // while loaded, so one left alone longer reloads fresh.
            property var cache: ({})
            property var hiddenAt: ({})
            readonly property int keepMs: 20000
            readonly property int keepMax: 5
            function swap() {
                var src = "" + pageHost.src;
                var l = pageHost.cache[src];
                if (l && l.status === Loader.Ready) {
                    pageHost.reveal(l);
                    return;
                }
                if (l && l.status === Loader.Error) {
                    if (pageHost.settling === l)
                        pageHost.endSettle();
                    l.destroy();
                    delete pageHost.cache[src];
                    l = null;
                }
                if (l || !src.length)
                    return;
                l = pageLoader.createObject(pageHost, { source: src });
                pageHost.cache[src] = l;
                pageHost.trim();
            }
            function trim() {
                var now = Date.now(), keys = Object.keys(pageHost.cache);
                var cur = "" + pageHost.src;
                var idle = keys.filter(function(k) {
                    var l = pageHost.cache[k];
                    return k !== cur && l !== pageHost.front && l !== pageHost.settling;
                });
                idle.sort(function(a, b) { return (pageHost.hiddenAt[a] || 0) - (pageHost.hiddenAt[b] || 0); });
                var over = keys.length - pageHost.keepMax;
                for (var i = 0; i < idle.length; i++) {
                    var k = idle[i];
                    if (over > 0 || now - (pageHost.hiddenAt[k] || 0) > pageHost.keepMs) {
                        if (pageHost.parking === pageHost.cache[k])
                            pageHost.parking = null;
                        pageHost.cache[k].destroy();
                        delete pageHost.cache[k];
                        delete pageHost.hiddenAt[k];
                        over--;
                    }
                }
            }
            Timer {
                interval: 5000
                repeat: true
                running: true
                onTriggered: pageHost.trim()
            }
            function reveal(l) {
                if (l.source != pageHost.src)
                    return;
                if (pageHost.settling === l)
                    pageHost.endSettle();
                var out = pageHost.front;
                pageHost.front = l;
                pageHost.shown = hub.section;
                // a superseded switch still mid-slide: snap the old exit home
                // before the new pair takes over, or a parked loader can be
                // left slid and half-visible under the new page.
                if (pageHost.parking && pageHost.parking !== out) {
                    pageHost.parking.opacity = 0;
                    pageHost.parking.x = 0;
                    pageHost.parking = null;
                }
                l.z = 1;
                l.opacity = 1;
                inAnim.target = l; inAnim.from = pageHost.dir * pageHost.slide; inAnim.to = 0;
                inAnim.restart();
                // pages paint no background, so an outgoing page left on screen
                // shows through the incoming one and then vanishes in one frame
                // (the "snap"). Hide it as the incoming page takes over.
                if (out && out !== l) {
                    outAnim.stop();
                    out.z = 0; out.opacity = 0; out.x = 0;
                    pageHost.parking = null;
                    pageHost.hiddenAt["" + out.source] = Date.now();
                }
            }
            // A page's card grids (CardColumns) re-lay for a while after it
            // loads, as its cards' heights settle (a heavy page like
            // Animations takes a couple of hundred ms). Revealing on onLoaded
            // showed those unlaid frames (cards stacked over each other) and
            // then a snap, so the incoming page stays hidden until every grid
            // on it reports `settled` and the page is not still fetching
            // (`loading`), capped so a page that never settles still shows.
            // The waiting page stays visible at opacity 0 (and takes no
            // input): Qt lays out only visible items, so a page hidden while
            // it waited reported settled cards that re-laid the moment it
            // appeared.
            property Item settling: null
            property var settleGrids: []
            function settleThenReveal(l) {
                pageHost.endSettle();
                pageHost.settling = l;
                var grids = [], stack = l.item ? [l.item] : [];
                while (stack.length) {
                    var it = stack.pop();
                    if (it.settled !== undefined && it.colWidth !== undefined) {
                        grids.push(it);
                        continue;
                    }
                    var kids = it.children;
                    if (kids) for (var i = 0; i < kids.length; i++) stack.push(kids[i]);
                }
                pageHost.settleGrids = grids;
                for (var g = 0; g < grids.length; g++)
                    grids[g].settledChanged.connect(pageHost.recheck);
                if (l.item && l.item.loading !== undefined)
                    l.item.loadingChanged.connect(pageHost.recheck);
                settleCap.restart();
                pageHost.checkSettled();
            }
            function endSettle() {
                settleCap.stop();
                var l = pageHost.settling;
                for (var g = 0; g < pageHost.settleGrids.length; g++)
                    pageHost.settleGrids[g].settledChanged.disconnect(pageHost.recheck);
                if (l && l.item && l.item.loading !== undefined)
                    l.item.loadingChanged.disconnect(pageHost.recheck);
                pageHost.settleGrids = [];
                pageHost.settling = null;
            }
            // revealing from inside the settled write re-enters its binding
            function recheck() { recheckTimer.restart(); }
            Timer { id: recheckTimer; interval: 0; onTriggered: pageHost.checkSettled() }
            function checkSettled() {
                var l = pageHost.settling;
                if (!l || (l.item && l.item.loading === true))
                    return;
                for (var g = 0; g < pageHost.settleGrids.length; g++)
                    if (!pageHost.settleGrids[g].settled)
                        return;
                pageHost.endSettle();
                pageHost.reveal(l);
            }
            Timer {
                id: settleCap
                interval: 250
                onTriggered: {
                    var l = pageHost.settling;
                    pageHost.endSettle();
                    if (l)
                        pageHost.reveal(l);
                }
            }
            NumberAnimation {
                id: inAnim
                property: "x"
                duration: Tokens.move
                easing.type: Tokens.ease
            }
            NumberAnimation {
                id: outAnim
                property: "x"
                duration: Tokens.move
                easing.type: Tokens.ease
                onFinished: {
                    if (pageHost.parking) {
                        pageHost.parking.opacity = 0;
                        pageHost.parking.x = 0;
                        pageHost.parking = null;
                    }
                }
            }
            // sized, not anchors.fill: an anchor would silently win over the
            // slide's x and pin the page back in place.
            Component {
                id: pageLoader
                Loader {
                    id: pl
                    width: pageHost.width
                    height: pageHost.height
                    x: 0
                    asynchronous: true
                    opacity: 0
                    visible: opacity > 0.01 || pageHost.settling === pl
                    enabled: opacity > 0.01
                    onLoaded: {
                        if (item)
                            item.hub = hub;
                        if (pl.source == pageHost.src)
                            pageHost.settleThenReveal(pl);
                    }
                }
            }
        }

        // honest interim: a page whose content is not ported yet says so,
        // rather than showing settings it cannot persist.
        Column {
            visible: hub.pageFile(hub.section) === ""
            anchors.top: parent.top; anchors.left: parent.left
            spacing: Tokens.s2
            Row {
                spacing: Tokens.s2
                Rectangle { width: 16; height: 1; color: Tokens.ink; anchors.verticalCenter: parent.verticalCenter }
                Text { text: hub.brandMark; color: Tokens.ink; font.family: Tokens.jp; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    text: I18n.tr(hub.groupFor(hub.section)); color: Tokens.inkMuted
                    font.family: Tokens.ui; font.pixelSize: 9; font.weight: Font.Medium
                    font.letterSpacing: Tokens.trackMark; anchors.verticalCenter: parent.verticalCenter
                }
            }
            Text { text: I18n.tr(hub.nameFor(hub.section)); color: Tokens.ink; font.family: Tokens.display; font.pixelSize: Tokens.fTitle }
            Item { width: 1; height: Tokens.s4 }
            Text {
                text: I18n.tr("PORTING IN PROGRESS"); color: Tokens.inkDim; font.family: Tokens.ui
                font.pixelSize: 11; font.weight: Font.Medium; font.letterSpacing: 2
            }
            Text {
                width: 520
                text: I18n.tr("This page is being rebuilt into the monochrome instrument. Its settings and surfaces are wired page by page; the Shell page is the proven pattern.")
                color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: 13; wrapMode: Text.WordWrap
            }
        }
    }


    // ── updates: a corner button, not a rail row ────────────────────────────
    // Updates left the rail for a button in the top-right corner: an English
    // UPDATES chip that opens the Updates page and wears a red dot
    // (`Tokens.alert`, a fixed attention red) when the channel sits behind
    // origin. It rides the top strip beside every page's head: same right inset
    // as the page's content (S6, so it lines up with the last card rather than
    // floating inside it) and a box tall enough to read as a control next to the
    // head instead of a scrap of chrome above it. The `Updates` singleton
    // self-checks on load and on cadence, so the dot is live.
    Item {
        id: updatesBtn
        anchors { top: parent.top; right: parent.right }
        anchors.topMargin: Tokens.s4; anchors.rightMargin: Tokens.s6
        z: 60
        width: ubLabel.implicitWidth + Tokens.s4 * 2
        height: 30
        readonly property bool here: hub.section === "updates"
        Rectangle {
            anchors.fill: parent
            radius: Tokens.radius
            color: updatesBtn.here ? Tokens.bone : (ubh.hovered ? Tokens.paperLift : Tokens.paper)
            border.width: Tokens.border
            border.color: (updatesBtn.here || ubh.hovered) ? Tokens.lineStrong : Tokens.line
            antialiasing: false
            Behavior on color { ColorAnimation { duration: Tokens.snap } }
            Behavior on border.color { ColorAnimation { duration: Tokens.snap } }
        }
        Text {
            id: ubLabel
            anchors.centerIn: parent
            text: I18n.tr("UPDATES")
            color: updatesBtn.here ? Tokens.inkOnBone : Tokens.inkDim
            font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
            font.weight: Font.Medium; font.letterSpacing: Tokens.trackLabel
            Behavior on color { ColorAnimation { duration: Tokens.snap } }
        }
        // the one red accent: an update is waiting on the channel.
        Rectangle {
            visible: Updates.available
            width: 8; height: 8; radius: 4
            color: Tokens.alert
            border.width: 1; border.color: Tokens.paper
            antialiasing: true
            anchors { right: parent.right; top: parent.top; rightMargin: -2; topMargin: -2 }
        }
        HoverHandler { id: ubh; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: hub.section = "updates" }
    }

    // ── settings files: a masthead chip beside UPDATES ───────────────────────
    // Opens a popover naming the files that back the current page: the user-owned
    // layer (kept on update, edits win) and the shipped base it overrides.
    Item {
        id: filesBtn
        anchors { top: parent.top; right: updatesBtn.left }
        anchors.topMargin: Tokens.s4; anchors.rightMargin: Tokens.s3
        z: 60
        visible: hub.settingsFiles().length > 0
        width: fbLabel.implicitWidth + Tokens.s4 * 2
        height: 30
        Rectangle {
            anchors.fill: parent
            radius: Tokens.radius
            color: filesPop.open ? Tokens.bone : (fbh.hovered ? Tokens.paperLift : Tokens.paper)
            border.width: Tokens.border
            border.color: (filesPop.open || fbh.hovered) ? Tokens.lineStrong : Tokens.line
            antialiasing: false
            Behavior on color { ColorAnimation { duration: Tokens.snap } }
            Behavior on border.color { ColorAnimation { duration: Tokens.snap } }
        }
        Text {
            id: fbLabel
            anchors.centerIn: parent
            text: I18n.tr("FILES")
            color: filesPop.open ? Tokens.inkOnBone : Tokens.inkDim
            font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
            font.weight: Font.Medium; font.letterSpacing: Tokens.trackLabel
            Behavior on color { ColorAnimation { duration: Tokens.snap } }
        }
        HoverHandler { id: fbh; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: filesPop.open = !filesPop.open }
    }

    // ── action bar ─────────────────────────────────────────────────────────
    ActionBar {
        id: bar
        visible: !pageArea.full
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        dirty: hub.dirty
        cleanText: pageHost.shown === "controls" && pageHost.front && pageHost.front.item
            ? pageHost.front.item.footerText
            : I18n.tr("SAVED · LIVE ON YOUR DESKTOP")
        onSaved: hub.save()
        onReverted: hub.revert()
        onReset: {
            if (pageHost.shown === "controls" && pageHost.front && pageHost.front.item)
                pageHost.front.item.resetLayout();
            else if (pageHost.shown === "global" && pageHost.front && pageHost.front.item)
                pageHost.front.item.resetDefaults();
            else
                hub.resetDefaults();
        }
        onDiffRequested: diffPop.toggle()
    }
    Text {
        visible: hub.wmSaveError !== ""
        z: 70
        anchors { right: parent.right; rightMargin: Tokens.s6; bottom: bar.top; bottomMargin: Tokens.s2 }
        width: Math.min(560, implicitWidth)
        text: hub.wmSaveError
        color: Tokens.ink
        font.family: Tokens.ui
        font.pixelSize: Tokens.fSmall
        wrapMode: Text.WordWrap
        horizontalAlignment: Text.AlignRight
    }

    // ── catalogue overlay (font pick) ──────────────────────────────────────
    Item {
        id: picker
=======
    Item {
        id: frame
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
        anchors.fill: parent

        Rectangle {
            anchors.fill: parent
            color: Tone.side
        }

        // the page pane: in Lithic the same paper as the sidebar, drawn by its cut hairline; in
        // a round design lifted a step off it
        CutRect {
            id: pane
            x: hub.wide ? hub.sideWidth : 8
            y: 8
            width: parent.width - x - 8
            height: parent.height - 16
            part: "pane"
            fill: Tone.pane
            strokeWidth: 1
            strokeColor: Tone.paneStroke
            Behavior on x {
                NumberAnimation { duration: Tone.move; easing.type: Easing.OutCubic }
            }

            // the registration sheet the page is printed on
            RegSheet {
                visible: Tone.engraved
                anchors.fill: parent
            }
            // a page that fits leaves the sheet's foot empty; its folio fills it
            Folio {
                visible: Tone.engraved && hub.pageId !== "" && hub.readProgress < 0
                anchors.right: parent.right
                anchors.rightMargin: 22
                anchors.bottom: colophon.top
                width: parent.width - 60
                height: 200
                number: Numbering.pageNumber(hub.pageId, hub.gate)
                gloss: Registry.gloss(hub.pageId)
            }

            Masthead {
                id: masthead
                visible: Tone.engraved
                hub: hub
                x: hub.wide ? 28 : 52
                y: 4
                width: parent.width - x - 10
                progress: hub.readProgress
            }

            TopBar {
                id: topBar
                visible: !Tone.engraved
                hub: hub
                y: 4
                width: parent.width
                title: hub.pageId === "" ? "" : I18n.tr(Registry.page(hub.pageId).title)
                scrolled: hub.pageScrolled
            }

            Item {
                id: stage
                property real shift: 0
                x: stage.shift
                y: Tone.engraved ? masthead.y + masthead.height : topBar.y + topBar.height
                width: parent.width
                height: (Tone.engraved ? colophon.y : parent.height) - y
                clip: true

                // a left page stays loaded, hidden and disabled, for keepMs so going back is instant
                Item {
                    id: content
                    readonly property bool flush: hub.loadedKey === "home"
                    anchors.fill: parent
                    // Home is a plate to its edges; a page keeps clear of the pane's rim, its
                    // scroll rail riding the right edge
                    anchors.leftMargin: content.flush ? 0 : 28
                    anchors.rightMargin: content.flush ? 0 : 4
                    anchors.topMargin: content.flush ? 1 : Tone.engraved ? 8 : 0
                    anchors.bottomMargin: 1

                    // A nested Loader can still be incubating when setSource returns.
                    property Loader currentSlot: null
                    readonly property Item item: currentSlot ? currentSlot.item : null
                    readonly property bool failed: currentSlot !== null && currentSlot.status === Loader.Error
                    property string pendingRow: ""
                    property var slots: ({})
                    property var hiddenAt: ({})
                    readonly property int keepMs: 20000
                    readonly property int keepMax: 5

                    function show(key, url) {
                        var left = hub.loadedKey;
                        if (left !== "" && left !== key && content.slots[left])
                            content.hiddenAt[left] = Date.now();
                        delete content.hiddenAt[key];
                        var slot = content.slots[key];
                        if (!slot || slot.status === Loader.Error) {
                            if (slot)
                                slot.destroy();
                            slot = pageSlot.createObject(content, { key: key });
                            content.slots[key] = slot;
                            content.currentSlot = slot;
                            slot.setSource(url, { hub: hub });
                        } else {
                            content.currentSlot = slot;
                            if (slot.item && typeof slot.item.revisited === "function")
                                slot.item.revisited();
                        }
                        content.trim();
                    }

                    function trim() {
                        var now = Date.now();
                        var parked = Object.keys(content.hiddenAt).sort(function (a, b) {
                            return content.hiddenAt[a] - content.hiddenAt[b];
                        });
                        var over = Object.keys(content.slots).length - content.keepMax;
                        for (var i = 0; i < parked.length; i++) {
                            var k = parked[i];
                            if (over > 0 || now - content.hiddenAt[k] > content.keepMs) {
                                content.slots[k].destroy();
                                delete content.slots[k];
                                delete content.hiddenAt[k];
                                over--;
                            }
                        }
                        var oldest = Object.keys(content.hiddenAt).map(function (k) { return content.hiddenAt[k]; });
                        if (oldest.length === 0) {
                            trimTimer.stop();
                            return;
                        }
                        trimTimer.interval = Math.max(50, Math.min.apply(null, oldest) + content.keepMs - now + 25);
                        trimTimer.restart();
                    }

                    // runs only while a page is parked
                    Timer {
                        id: trimTimer
                        onTriggered: content.trim()
                    }

                    Empty {
                        anchors.centerIn: parent
                        width: parent.width
                        visible: content.failed
                        glyph: "error"
                        title: I18n.tr("This page could not open")
                        body: I18n.tr("Try again. If the page still won’t open, update Ryoku and reopen Settings.")
                        actions: [{ text: I18n.tr("Retry"), glyph: "refresh" }]
                        onActionTriggered: hub.showContent(content.pendingRow)
                    }

                    Component {
                        id: pageSlot
                        Loader {
                            id: slot
                            property string key: ""
                            anchors.fill: parent
                            visible: slot === content.currentSlot
                            enabled: slot === content.currentSlot
                            onLoaded: {
                                if (slot === content.currentSlot && content.pendingRow) {
                                    slot.item.focusRow(content.pendingRow);
                                    content.pendingRow = "";
                                }
                            }
                        }
                    }
                }
            }

            Colophon {
                id: colophon
                visible: Tone.engraved
                hub: hub
                x: 28
                y: parent.height - height - 6
                width: parent.width - x - 20
            }

            // a narrow window keeps its sidebar in a drawer, drawn out from here
            IconButton {
                visible: !hub.wide
                x: 10
                y: 10
                glyph: "menu"
                accessibleName: I18n.tr("Show all settings")
                onClicked: hub.openDrawer()
            }

            IconButton {
                anchors.right: parent.right
                anchors.rightMargin: Tone.engraved ? 10 : 12
                y: Tone.engraved ? 6 : 12
                glyph: "close"
                accessibleName: I18n.tr("Close Settings")
                onClicked: hub.requestQuit()
            }
        }

        ParallelAnimation {
            id: rise
            NumberAnimation {
                target: stage
                property: "opacity"
                from: 0
                to: 1
                duration: Tone.move
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: stage
                property: "shift"
                from: Lithic.reduceMotion ? 0 : 14
                to: 0
                duration: Tone.move + 60
                easing.type: Easing.OutCubic
            }
        }

        // the drawer's shade over the page while the sidebar is drawn out of a narrow window
        Rectangle {
            anchors.fill: parent
            color: Lithic.scrim
            opacity: !hub.wide && hub.narrowView === "nav" ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Tone.move } }
            MouseArea {
                anchors.fill: parent
                onClicked: hub.narrowView = "work"
            }
        }

        HubSidebar {
            id: sidebar
            hub: hub
            width: hub.sideWidth
            height: parent.height
            // put away in a narrow window, it takes no keys either
            enabled: hub.wide || hub.narrowView === "nav"
            x: hub.wide || hub.narrowView === "nav" ? 0 : -width - 1
            Behavior on x {
                NumberAnimation { duration: Tone.move; easing.type: Easing.OutCubic }
            }
        }

        // the dialogs and notices stand over everything
        Item {
            id: overlayLayer
            anchors.fill: parent

            // made the first time something asks for a confirmation
            Loader {
                id: confirmLoader
                active: false
                sourceComponent: Component {
                    Confirm {
                        id: confirmDialog
                        property var yes: null
                        property var no: null
                        property string lead: ""
                        property int remaining: 0
                        overlayParent: overlayLayer
                        text: confirmDialog.remaining > 0
                            ? (confirmDialog.lead.length > 0 ? confirmDialog.lead + " " : "")
                              + I18n.tr("Reverting in %1 s.").replace("%1", confirmDialog.remaining)
                            : confirmDialog.lead
                        function answer(accepted) {
                            countdown.stop();
                            var run = accepted ? confirmDialog.yes : confirmDialog.no;
                            confirmDialog.yes = null;
                            confirmDialog.no = null;
                            if (run)
                                run();
                        }
                        onConfirmed: confirmDialog.answer(true)
                        onCancelled: confirmDialog.answer(false)
                        // Escape or the scrim close it without a button
                        onOpenedChanged: {
                            if (!confirmDialog.opened && (confirmDialog.yes || confirmDialog.no))
                                confirmDialog.answer(false);
                        }
                    }
                }
            }

            Timer {
                id: countdown
                interval: 1000
                repeat: true
                onTriggered: {
                    var d = confirmLoader.item;
                    d.remaining--;
                    if (d.remaining <= 0) {
                        d.answer(false);
                        d.close();
                    }
                }
            }

            Item {
                id: placards
                anchors.fill: parent
                property var cards: []

                // newest at the foot; a drag or held key on one setting updates its own notice,
                // while discrete changes (those with a notice of their own) each get a card
                function announce(entry) {
                    var key = Changes.keyOf(entry.bind);
                    var top = placards.cards.length > 0 ? placards.cards[0] : null;
                    if (top && top.key === key && !entry.notice && !top.entry.notice) {
                        top.entry = entry;
                        top.open();
                        return;
                    }
                    var stale = entry.notice ? [] : placards.cards.filter(p => p.key === key && !p.entry.notice);
                    var keep = [placardComponent.createObject(placards, { entry: entry, key: key })]
                        .concat(placards.cards.filter(p => stale.indexOf(p) < 0));
                    var drop = stale.concat(keep.slice(Lithic.style.size.placardStackCount));
                    placards.cards = keep.slice(0, Lithic.style.size.placardStackCount);
                    for (var i = 0; i < placards.cards.length; i++)
                        placards.cards[i].stackIndex = i;
                    for (var j = 0; j < drop.length; j++)
                        drop[j].close();
                    placards.cards[0].open();
                }

                function closed(card) {
                    if (placards.cards.indexOf(card) >= 0) {
                        placards.cards = placards.cards.filter(p => p !== card);
                        for (var i = 0; i < placards.cards.length; i++)
                            placards.cards[i].stackIndex = i;
                    }
                    card.destroy();
                }
            }
        }
    }

<<<<<<< port (migration/single-branch)

    // The unlocked chapter leaves a quiet halo around the whole Hub frame.
    Item {
        id: keepsakeFrameGlow
        anchors.fill: parent
        z: 895
        opacity: hub.section === "keepsake" ? 1 : 0
        visible: opacity > 0.001
        Behavior on opacity {
            NumberAnimation { duration: Tokens.dur(2200); easing.type: Easing.InOutSine }
        }
        Repeater {
            model: 3
            Rectangle {
                required property int index
                anchors.fill: parent
                anchors.margins: index * 5
                radius: Tokens.radius + index * 4
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(Tokens.sun.r, Tokens.sun.g, Tokens.sun.b,
                    0.21 - index * 0.065)
            }
        }
    }


=======
    // Hidden keepsake is local to Settings, never appears in the navigation.
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
    Item {
        id: keepsakeOverlay
        anchors.fill: parent
        z: 1100
        visible: hub.keepsakeOpen
        focus: visible
<<<<<<< port (migration/single-branch)
        onVisibleChanged: {
            if (visible) {
                forceActiveFocus();
            } else {
=======

        onVisibleChanged: {
            if (visible) forceActiveFocus();
            else {
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
                hub.keepsakeIndex = 0;
                hub.keepsakeLastAt = 0;
                hub.forceActiveFocus();
            }
        }
<<<<<<< port (migration/single-branch)
        Keys.onEscapePressed: (event) => {
=======
        Keys.onEscapePressed: event => {
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
            hub.keepsakeOpen = false;
            event.accepted = true;
        }

        Rectangle {
            anchors.fill: parent
<<<<<<< port (migration/single-branch)
            color: Tokens.paper
            MouseArea { anchors.fill: parent }
        }

=======
            color: Lithic.ground
            MouseArea { anchors.fill: parent }
        }
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
        Loader {
            anchors.fill: parent
            active: hub.keepsakeOpen
            source: "pages/KeepsakePage.qml"
<<<<<<< port (migration/single-branch)
            onLoaded: { if (item) item.hub = hub; }
=======
            onLoaded: if (item) item.hub = hub
        }
    }

    Component {
        id: placardComponent
        Placard {
            id: card
            property var entry: null
            property string key: ""
            // worded as it shows, so a change of language (the language row itself) reads in
            // the new language
            message: !card.entry ? "" : card.entry.notice ? card.entry.notice
                : I18n.tr("%1 changed").replace("%1", I18n.tr(card.entry.label))
            autoDismiss: true
            actionText: I18n.tr("Undo")
            onActionTriggered: Changes.undoEntry(card.entry)
            onClosed: placards.closed(card)
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
        }
    }
}
