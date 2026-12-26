.pragma library

var title = "Oni Helper";
var lead = "Oni Helper is set up in Ryoni.";

var sections = [
    { id: "helper", title: "Oni Helper" }
];

// The old keywords stay so a search for the switches, the model or the browser
// extension still lands here, now on the one row that opens Ryoni.
var keywords = ["browser extension", "model", "ember", "pi", "omp", "selection", "ryoni settings",
                "assistant", "provider", "chromium", "firefox", "install", "extension"];

var rows = [
<<<<<<< port (main)
    { id: "oni-enabled", section: "helper", label: "Enable Oni Helper", control: "custom", activatable: true,
      detail: "Open Oni from the app launcher or with your keyboard shortcut.",
      keywords: ["disable", "assistant", "system helper"] },
    { id: "oni-model", section: "helper", label: "Harness and model", control: "action",
      command: ["oni-helper", "settings"], actionText: "Open Ryoni",
      detail: "Ryoku Ember from your Ryoku Account unless you choose another model in Ryoni.",
      keywords: ["ryoni settings", "ember", "ryoku ember", "pi", "omp", "provider"] },
    { id: "oni-selections", section: "helper", label: "Show on browser selections", control: "custom", activatable: true,
      detail: selectionsDetail(""),
      keywords: ["automatic", "bubble", "menu"] },
    { id: "oni-browser", section: "extension", label: "Browser", control: "custom",
      keywords: ["Chromium", "Helium", "Chrome", "Brave", "Vivaldi", "Edge", "Firefox", "Zen", "LibreWolf"] },
    { id: "oni-install", section: "extension", label: "Install extension", control: "custom", activatable: true,
      keywords: ["connect", "native messaging", "enable", "remove", "disconnect"] },
    { id: "oni-path", section: "extension", label: "Extension folder", control: "custom", activatable: true,
      keywords: ["copy path", "load unpacked", "manifest.json", "temporary add-on"] },
    { id: "oni-open", section: "extension", label: "Manage extensions", control: "custom", activatable: true,
      keywords: ["open extensions", "reload", "approve"] }
=======
    { id: "oni-settings", section: "helper", label: "Oni Helper settings", control: "action",
      command: ["ryoku-ryoni", "--oni-helper-settings"], actionText: "Open in Ryoni",
      detail: "Switches, model and browser extension are in Ryoni.",
      keywords: keywords }
>>>>>>> upstream Ryoku 2.1.1 (5d7e009)
];

// The same row when Ryoni is not there. Ryoni installs Oni Helper itself,
// so Ryoni alone is enough to open the page.
var missing = { control: "link", link: "ryoku-apps", actionText: "Install Ryoni",
                detail: "Install Ryoni to open Oni Helper settings." };

var related = ["ryoku-apps"];
