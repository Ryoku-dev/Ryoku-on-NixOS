.pragma library

var title = "Ryoku apps";
var lead = "Choose which apps NixOS installs for everyone. Save applies all changes in one rebuild. Turning an app off keeps your personal data.";
var sections = [{ id: "apps", title: "System applications" }];
var rows = [
    { id: "ryomanager", label: "RyoManager", detail: "Monitor processes and system resources" },
    { id: "ryoni", label: "Ryoni", detail: "AI assistant and coding workspace" },
    { id: "ryotunes", label: "Ryotunes", detail: "Music player and background service" },
    { id: "ryoport", label: "Ryoport", detail: "Manage machines, servers and consoles" }
].map(app => ({ id: app.id, section: "apps", label: app.label, detail: app.detail, template: true,
                keywords: ["enable", "disable", "install", "remove", "nixos"] }));
var related = ["oni-helper", "installed-apps", "updates"];
