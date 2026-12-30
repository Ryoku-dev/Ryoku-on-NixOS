package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"charm.land/lipgloss/v2"
)

func TestFreshInstallerSelectsSupportedApps(t *testing.T) {
	m := newModel(defaultOptions())
	got := m.selectedApps()
	var want []string
	for _, app := range optionalApps() {
		want = append(want, app.ID)
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("fresh selected apps = %v, want %v", got, want)
	}
}

func TestAppSelectionKeepsCatalogueOrder(t *testing.T) {
	m := newModel(defaultOptions())
	for id := range m.keep {
		m.keep[id] = false
	}
	m.keep["docker"] = true
	m.keep["prompt"] = true
	m.keep["go"] = true
	got := m.selectedApps()
	want := []string{"prompt", "docker", "go"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("selected apps = %v, want catalogue order %v", got, want)
	}
}

func TestParseOptionsDirectBackendCompatibility(t *testing.T) {
	opts, direct, args, err := parseOptions([]string{
		"--cli", "--flake", "/tmp/nixos#host", "--source", "path:/tmp/ryoku",
		"--compositor", "niri", "--browser", "firefox", "--shell", "zsh",
		"--apps", "prompt,docker", "--dry-run", "-y",
	})
	if err != nil {
		t.Fatal(err)
	}
	if !direct {
		t.Fatal("--cli/-y should select direct backend mode")
	}
	if opts.flake != "/tmp/nixos#host" || opts.source != "path:/tmp/ryoku" || !opts.sourceExplicit || !opts.dryRun {
		t.Fatalf("parsed options = %+v", opts)
	}
	if len(args) == 0 || args[0] != "--flake" {
		t.Fatalf("backend args = %v", args)
	}
}

func TestRenderAllScreens(t *testing.T) {
	m := newModel(defaultOptions())
	m.w, m.h = 112, 40
	if got := m.render(); got == "" {
		t.Fatal("welcome rendered empty")
	}
	m.state = "wizard"
	for i := range flow {
		m.idx = i
		m.setCursorForStep()
		if got := m.render(); got == "" {
			t.Fatalf("screen %s rendered empty", flow[i].key)
		}
	}
	m.state = "install"
	if got := m.render(); got == "" {
		t.Fatal("install rendered empty")
	}
}

func TestBackendOnlyOptionsSelectDirectMode(t *testing.T) {
	_, direct, args, err := parseOptions([]string{"--compositor", "niri", "--browser", "firefox"})
	if err != nil {
		t.Fatal(err)
	}
	if !direct {
		t.Fatal("backend-only selection flags must bypass the interactive TUI")
	}
	if len(args) != 4 {
		t.Fatalf("backend args = %v", args)
	}
}

func TestISOFlagKeepsInteractiveTUI(t *testing.T) {
	opts, direct, args, err := parseOptions([]string{"--iso"})
	if err != nil {
		t.Fatal(err)
	}
	if direct {
		t.Fatal("--iso alone must keep the interactive TUI")
	}
	if !opts.iso {
		t.Fatal("--iso did not set ISO mode")
	}
	if !reflect.DeepEqual(args, []string{"--iso"}) {
		t.Fatalf("backend args = %v", args)
	}

	m := newModel(opts)
	m.w, m.h = 112, 40
	if got := m.render(); got == "" {
		t.Fatal("ISO welcome rendered empty")
	}
}

func TestISODiskAutomationSelectsDirectBackend(t *testing.T) {
	opts, direct, args, err := parseOptions([]string{
		"--iso", "--disk", "/dev/vda", "--filesystem", "ext4",
		"--hostname", "ryoku-test", "--username", "tester",
		"--confirm-disk", "/dev/vda", "--yes",
	})
	if err != nil {
		t.Fatal(err)
	}
	if !opts.iso || !direct {
		t.Fatalf("opts=%+v direct=%v", opts, direct)
	}
	if len(args) < 2 || args[0] != "--iso" {
		t.Fatalf("backend args = %v", args)
	}
}

func TestISOKernelChoicesMatchBackendContract(t *testing.T) {
	want := []string{"default", "latest", "zen"}
	choices := isoChoices("kernel", false)
	if len(choices) != len(want) {
		t.Fatalf("kernel choices = %d, want %d", len(choices), len(want))
	}
	for i, key := range want {
		if choices[i].key != key {
			t.Fatalf("kernel choice %d = %q, want %q", i, choices[i].key, key)
		}
	}
}

func TestOfflineISOFlow(t *testing.T) {
	m := isoModelForProfile(defaultOptions(), true)
	m.picks["disk"], m.picks["partitioning"] = "/dev/vda", "wipe"
	for i, want := range []string{"timezone", "kernel", "compositor", "disk", "partitioning", "username", "hostname", "password", "review", "confirm"} {
		if m.current().key != want {
			t.Fatalf("step %d is %s, want %s", i, m.current().key, want)
		}
		m.next()
	}
	m.back()
	m.back()
	if m.current().key != "password" {
		t.Fatal("back from review should return to the password")
	}
	if got := isoChoices("compositor", true); len(got) != 3 {
		t.Fatalf("offline compositor choices = %d, want 3", len(got))
	}
	if got := isoChoices("kernel", true); len(got) != 2 || got[0].key != "latest" || got[1].key != "zen" {
		t.Fatalf("offline kernels = %v", got)
	}
	if m.text["username"] != "user" || m.text["hostname"] != "ryoku" {
		t.Fatalf("offline defaults = %s, %s", m.text["username"], m.text["hostname"])
	}
	m.picks["compositor"], m.picks["kernel"] = "umbriel", "zen"
	m.text["username"], m.text["hostname"], m.text["timezone"] = "alex", "studio-1", "Europe/Paris"
	args := strings.Join(m.backendArgs(), " ")
	for _, want := range []string{"--username alex", "--hostname studio-1", "--kernel zen", "--timezone Europe/Paris", "--browser firefox", "--apps prompt,fastfetch", "--compositor umbriel", "--confirm-disk /dev/vda"} {
		if !strings.Contains(args, want) {
			t.Fatalf("missing %s in %s", want, args)
		}
	}
}

func TestISOBackendArgsAreFullyNonInteractive(t *testing.T) {
	o := defaultOptions()
	o.iso = true
	m := newISOModel(o)
	m.disks = []isoDisk{{Path: "/dev/vda", Size: minISODiskBytes}}
	m.picks["disk"] = "/dev/vda"
	m.passwordHash = "$y$test$hash"
	m.text["password"] = "super secret plaintext"
	m.text["confirm"] = "super secret plaintext"
	args := m.backendArgs()
	joined := strings.Join(args, " ")
	for _, required := range []string{
		"--iso", "--yes", "--disk /dev/vda", "--confirm-disk /dev/vda",
		"--filesystem ext4", "--hostname ryoku", "--username user",
		"--timezone UTC", "--locale en_US.UTF-8", "--keyboard us",
		"--kernel default", "--gpu auto", "--firmware auto",
		"--config-mode ryoku",
	} {
		if !strings.Contains(joined, required) {
			t.Fatalf("backend args missing %q: %s", required, joined)
		}
	}
	if strings.Contains(joined, "super secret plaintext") || strings.Contains(joined, m.passwordHash) {
		t.Fatalf("password material leaked into argv: %s", joined)
	}
}

func TestISOImportArgsOnlyDeclareImportContract(t *testing.T) {
	o := defaultOptions()
	o.iso = true
	m := newISOModel(o)
	m.picks["disk"] = "/dev/vda"
	m.picks["configuration"] = "import"
	m.text["import-path"] = "/tmp/existing"
	m.text["import-host"] = "laptop"
	joined := strings.Join(m.backendArgs(), " ")
	for _, required := range []string{"--config-mode import", "--import-flake /tmp/existing", "--import-host laptop"} {
		if !strings.Contains(joined, required) {
			t.Fatalf("import args missing %q: %s", required, joined)
		}
	}
}

func TestISOExactDiskConfirmation(t *testing.T) {
	o := defaultOptions()
	o.iso = true
	m := newISOModel(o)
	m.w, m.h = 112, 40
	m.picks["disk"], m.picks["partitioning"] = "/dev/vda", "wipe"
	m.gotoKey("confirm")
	m.text["typed"] = "/dev/sda"
	model, cmd := m.onKey("enter")
	got := model.(isoModel)
	if cmd != nil || got.installing || got.err == nil {
		t.Fatalf("wrong confirmation unexpectedly started install: installing=%v err=%v", got.installing, got.err)
	}
}
func TestISODryRunUsesSyntheticDiskWhenNoneFound(t *testing.T) {
	o := defaultOptions()
	o.iso = true
	o.dryRun = true
	m := newISOModel(o)
	m.gotoKey("configuration")

	model, _ := m.Update(isoDisksMsg{disks: nil})
	got := model.(isoModel)
	if !got.syntheticDisk {
		t.Fatal("dry run with no disks must enable the synthetic target")
	}
	if got.picks["disk"] != dryRunDiskPath {
		t.Fatalf("synthetic disk = %q, want %q", got.picks["disk"], dryRunDiskPath)
	}

	got.next()
	if got.current().key != "filesystem" {
		t.Fatalf("dry run should skip disk picker, landed on %q", got.current().key)
	}
}

func TestISORealInstallDoesNotInventDisk(t *testing.T) {
	o := defaultOptions()
	o.iso = true
	m := newISOModel(o)

	model, _ := m.Update(isoDisksMsg{disks: nil})
	got := model.(isoModel)
	if got.syntheticDisk || got.picks["disk"] != "" {
		t.Fatalf("real install invented a disk: synthetic=%v disk=%q", got.syntheticDisk, got.picks["disk"])
	}
}

func TestDefaultSourceIsNotForwardedAsExplicitOverride(t *testing.T) {
	opts := defaultOptions()
	if opts.sourceExplicit {
		t.Fatal("environment/default source must not be treated as an explicit CLI override")
	}
	m := newISOModel(opts)
	m.picks["disk"] = "/dev/vda"
	args := m.backendArgs()
	for i := 0; i < len(args); i++ {
		if args[i] == "--source" {
			t.Fatalf("implicit source leaked into ISO backend args: %v", args)
		}
	}
}

func TestISOTextFieldsAcceptQ(t *testing.T) {
	o := defaultOptions()
	o.iso = true
	for _, key := range []string{"hostname", "username", "import-path", "import-host"} {
		m := newISOModel(o)
		m.gotoKey(key)
		before := m.text[key]
		model, cmd := m.onKey("q")
		got := model.(isoModel)
		if cmd != nil {
			t.Fatalf("%s: q unexpectedly returned a command", key)
		}
		if got.text[key] != before+"q" {
			t.Fatalf("%s: q was not entered as text: before=%q after=%q", key, before, got.text[key])
		}
	}

	m := newISOModel(o)
	m.gotoKey("confirm")
	model, cmd := m.onKey("q")
	got := model.(isoModel)
	if cmd != nil || got.text["typed"] != "q" {
		t.Fatalf("confirm: q was not entered into disk confirmation: %q", got.text["typed"])
	}
}

func TestISOTimezonePickerAcceptsQAsSearch(t *testing.T) {
	o := defaultOptions()
	o.iso = true

	m := newISOModel(o)
	m.lists = map[string][]choice{"timezone": {
		{"America/Sao_Paulo", "America/Sao_Paulo", ""},
		{"UTC", "UTC", ""},
	}}

	m.gotoKey("timezone")

	before := m.text["timezone"]

	model, cmd := m.onKey("q")
	got := model.(isoModel)

	if cmd != nil {
		t.Fatal("typing q unexpectedly returned a command")
	}

	if got.query != "q" {
		t.Fatalf(
			"q was not entered into timezone search: got %q",
			got.query,
		)
	}

	if got.text["timezone"] != before {
		t.Fatalf(
			"search modified selected timezone: before=%q after=%q",
			before,
			got.text["timezone"],
		)
	}
}

func TestISOInstallStepContractIncludesPreflightValidation(t *testing.T) {
	steps := isoInstallSteps()
	if len(steps) != 7 || steps[0] != "Look up packages" || steps[1] != "Check the configuration" {
		t.Fatalf("unexpected install steps: %v", steps)
	}
	if idx, ok := isoInstallStepIndex("validate"); !ok || idx != 1 {
		t.Fatalf("validate step index = %d, %v", idx, ok)
	}
}

func TestISOBackendFailureKeepsDiagnosticsAndBlocksRetry(t *testing.T) {
	dir := t.TempDir()
	backend := filepath.Join(dir, "backend")
	content := "#!/bin/sh\nprintf '@@RYOKU_STEP install\\n'\nprintf 'nixos-install: simulated build failure\\n' >&2\nexit 42\n"
	if err := os.WriteFile(backend, []byte(content), 0700); err != nil {
		t.Fatal(err)
	}
	t.Setenv("RYOKU_INSTALL_BACKEND", backend)
	t.Setenv("TMPDIR", dir)
	t.Setenv("XDG_STATE_HOME", dir)
	o := defaultOptions()
	o.iso = true
	m := newISOModel(o)
	m.w, m.h = 120, 44
	m.picks["disk"], m.picks["partitioning"] = "/dev/vda", "wipe"
	m.gotoKey("confirm")
	m.text["typed"] = "/dev/vda"
	started, next := m.onKey("enter")
	m = started.(isoModel)
	if !m.installing || next == nil {
		t.Fatal("confirmed install did not start")
	}
	for i := 0; i < 15; i++ {
		model, cmd := m.Update(next())
		m = model.(isoModel)
		if !m.installing {
			break
		}
		next = cmd
		if next == nil {
			t.Fatal("stream stopped before backend completed")
		}
	}
	if !m.failed || m.done || m.err == nil || m.installing {
		t.Fatalf("backend failure not retained: failed=%v done=%v installing=%v err=%v", m.failed, m.done, m.installing, m.err)
	}
	if m.installAt != 5 || m.installLogPath == "" {
		t.Fatalf("missing install stage or log: stage=%d path=%q", m.installAt, m.installLogPath)
	}
	data, err := os.ReadFile(m.installLogPath)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(data), "[stderr] nixos-install: simulated build failure") || len(m.errorTail) == 0 {
		t.Fatalf("backend output not logged: %q", data)
	}
	screen := isoANSI.ReplaceAllString(m.render(), "")
	if !strings.Contains(screen, "already being changed") || strings.Contains(screen, "back to review") || !strings.Contains(screen, "Full log:") || !strings.Contains(screen, ".log") {
		t.Fatalf("failure screen lacks safety guidance or log filename:\n%s", screen)
	}
	for _, key := range []string{"x", "r"} {
		model, cmd := m.onKey(key)
		m = model.(isoModel)
		if cmd != nil || m.installing || !m.failed || m.current().key != "confirm" {
			t.Fatalf("%s restarted installation or cleared failure", key)
		}
	}
}

func TestCompactISOReviewKeepsDiskWarningAndPagesImportDetails(t *testing.T) {
	m := newISOModel(defaultOptions())
	m.w, m.h = 80, 24
	m.picks["configuration"], m.picks["disk"], m.picks["partitioning"] = "import", "/dev/vda", "wipe"
	m.text["import-path"] = "/tmp/import-test"
	m.gotoKey("review")
	screen, pages := m.layout()
	if pages == 0 || !strings.Contains(screen, "ALL DATA ON /dev/vda") || !strings.Contains(screen, "PgUp/PgDn") {
		t.Fatal("compact review must show the disk warning and scrolling keys")
	}
	seen := screen
	for range pages {
		next, _ := m.onKey("pgdown")
		m = next.(isoModel)
		screen = m.render()
		seen += screen
		if !strings.Contains(screen, "Yes") {
			t.Fatal("the answer must stay visible while scrolling")
		}
	}
	if !strings.Contains(seen, "/tmp/import-test") {
		t.Fatal("import details must be reachable")
	}
}

func TestInstallerJournalRecordsFailureAndPreservesCLIOutput(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_STATE_HOME", dir)
	log, err := openInstallLog(options{dryRun: true})
	if err != nil {
		t.Fatal(err)
	}
	cmd := &loggedCommand{log: log, direct: true, cmd: exec.Command("sh", "-c",
		"printf '@@RYOKU_STEP build\\n'; printf 'Host? '; read -r answer; printf '\\033[31mfailed\\033[0m\\r\\n' >&2; exit 7")}
	var stdout, stderr strings.Builder
	cmd.SetStdout(&stdout)
	cmd.SetStderr(&stderr)
	cmd.SetStdin(strings.NewReader("private-input\n"))
	err = cmd.Run()
	if exit, ok := err.(*exec.ExitError); !ok || exit.ExitCode() != 7 {
		t.Fatalf("exit = %v", err)
	}
	if notice := log.finish(err); notice != "" {
		t.Fatal(notice)
	}
	if stdout.String() != "@@RYOKU_STEP build\nHost? " {
		t.Fatalf("stdout = %q", stdout.String())
	}
	path := log.file.Name()
	stat, err := os.Stat(path)
	if err != nil || stat.Mode().Perm() != 0600 {
		t.Fatalf("log permissions: %v, %v", stat, err)
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"desktop dry run started", "[stage] build", "[stdout] Host?", "[stderr] failed", "Failed: exit status 7 (stage: build)"} {
		if !strings.Contains(string(data), want) {
			t.Errorf("missing %q in %s", want, data)
		}
	}
	if strings.ContainsAny(string(data), "\x1b\r") || strings.Contains(string(data), "private-input") {
		t.Fatal("journal contains terminal codes or input")
	}
}

func TestISOProgressFitsConsole(t *testing.T) {
	for _, size := range [][2]int{{minW, minH}, {80, 25}, {128, 60}} {
		m := isoModel{clock: clock{intro: 1}, w: size[0], h: size[1], installing: true, installAt: 2, flow: isoFlow,
			installLogPath: "/home/nixos/.local/state/ryoku/installer/ryoku-iso-20261215-172654-2650749654.log"}
		for range 40 {
			m.installLog = append(m.installLog, "17:26:54  "+strings.Repeat("界", 100))
		}
		m.installLog = append(m.installLog, "17:26:55  latest output")
		screen, pages := m.layout()
		if pages != 0 || lipgloss.Height(screen) != m.h || lipgloss.Width(screen) > m.w {
			t.Fatalf("%v console rendered %dx%d, last page %d", size, lipgloss.Width(screen), lipgloss.Height(screen), pages)
		}
		for _, want := range []string{"Prepare the disk", "latest output", "log  /home/nixos", "stop the installation"} {
			if !strings.Contains(screen, want) {
				t.Errorf("%v console missing %q", size, want)
			}
		}
	}
	m := isoModel{installAt: 5, total: 200, built: 100}
	if got := m.progress(); got < 0.5 || got > 0.6 {
		t.Errorf("half of the packages = %.2f", got)
	}
}

// Every screen must fit every console, and only use glyphs its font has.
func TestScreensFitConsoles(t *testing.T) {
	saved := []*string{&gCheck, &gPend, &gCurrent, &gSelect, &gPrompt, &gCaret, &gBad, &gWarn, &gMore, &gHide, &gFull, &gEmpty, &gMove, &gSides}
	values := make([]string, len(saved))
	for i, glyph := range saved {
		values[i] = *glyph
	}
	savedSpinner := spinner
	t.Cleanup(func() {
		for i, glyph := range saved {
			*glyph = values[i]
		}
		spinner = savedSpinner
	})
	t.Setenv("TERM", "linux")
	initGlyphs()
	const cp437 = "─│┌┐└┘═║╔╗╚╝█▀▄▌░·•►√↑↓←→"
	for _, size := range [][2]int{{minW, minH}, {76, 24}, {80, 25}, {128, 48}, {240, 67}} {
		for _, offline := range []bool{false, true} {
			for _, demo := range demoModels(offline) {
				m := demo.model
				m.w, m.h = size[0], size[1]
				screen, pages := m.layout()
				for page := 0; page <= pages; page++ {
					m.page = page
					screen = isoANSI.ReplaceAllString(m.render(), "")
					if lipgloss.Height(screen) != m.h || lipgloss.Width(screen) > m.w {
						t.Fatalf("%s at %v rendered %dx%d", demo.name, size, lipgloss.Width(screen), lipgloss.Height(screen))
					}
				}
				for _, r := range screen {
					if r > 126 && !strings.ContainsRune(cp437, r) {
						t.Fatalf("%s uses %q, which the console cannot draw", demo.name, r)
					}
				}
			}
		}
	}
}

func TestInstallerCompositors(t *testing.T) {
	for _, choices := range [][]choice{flow[0].choices, isoChoices("compositor", false)} {
		var keys []string
		for _, item := range choices {
			keys = append(keys, item.key)
		}
		if !reflect.DeepEqual(keys, []string{"niri", "hyprland", "umbriel"}) {
			t.Fatalf("unexpected compositor choices: %v", keys)
		}
	}
}

func press(t *testing.T, m *isoModel, keys ...string) {
	t.Helper()
	for _, k := range keys {
		next, _ := m.onKey(k)
		*m = next.(isoModel)
	}
}

func wizardAtDisk(offline bool, disk isoDisk) isoModel {
	m := isoModelForProfile(options{iso: true}, offline)
	next, _ := m.Update(isoDisksMsg{disks: []isoDisk{disk}})
	m = next.(isoModel)
	m.w, m.h = 112, 40
	m.gotoKey("disk")
	return m
}

func afterStorage(offline bool) string {
	if offline {
		return "username"
	}
	return "filesystem"
}

func TestISOKeepsWindowsByDefault(t *testing.T) {
	for _, offline := range []bool{false, true} {
		m := wizardAtDisk(offline, demoDisk())
		press(t, &m, "enter")
		items, _ := m.storageChoices()
		if len(items) != 3 || items[len(items)-1].key != "wipe" {
			t.Fatalf("erasing must come last: %v", items)
		}
		if _, set := m.picks["partitioning"]; set {
			t.Fatal("nothing may be chosen before the user chooses")
		}
		press(t, &m, "enter")
		if m.current().key != afterStorage(offline) || m.picks["partitioning"] != "alongside" {
			t.Fatalf("enter chose %q", m.picks["partitioning"])
		}
		args := strings.Join(m.backendArgs(), " ")
		region := demoDisk().Inv.Free[0]
		want := fmt.Sprintf("--partitioning alongside --free-start %d --free-size %d --partition-snapshot demo", region.Start, region.Size)
		if !strings.Contains(args, want) || strings.Contains(args, "confirm") {
			t.Fatal(args)
		}
		if m.needsTyping() {
			t.Fatal("an install that deletes nothing needs no typed confirmation")
		}
		m.gotoKey("review")
		if screen := m.render(); !strings.Contains(screen, "Your partitions and files stay") || strings.Contains(screen, "ERASED") {
			t.Fatal("review must say that existing data stays")
		}
		// The safe answer is preselected.
		press(t, &m, "enter")
		if m.installing || m.current().key != "password" {
			t.Fatal("enter on No must not install")
		}
	}
}

func TestISOErasingWindowsIsExplicit(t *testing.T) {
	m := wizardAtDisk(false, demoDisk())
	press(t, &m, "enter", "down", "down")
	if !strings.Contains(m.render(), "This deletes Windows") {
		t.Fatal("erasing must name Windows")
	}
	press(t, &m, "enter")
	m.gotoKey("review")
	if !strings.Contains(m.render(), "THIS INCLUDES WINDOWS") {
		t.Fatal("review must name Windows")
	}
	press(t, &m, "y", "enter")
	if m.installing || m.current().key != "confirm" {
		t.Fatal("erasing needs a typed confirmation")
	}
	press(t, &m, "enter")
	if m.installing || m.err == nil {
		t.Fatal("an empty confirmation started the install")
	}
	if screen := m.render(); !strings.Contains(screen, "erased") || !strings.Contains(screen, "nvme0n1p3") {
		t.Fatal("the last check must list what is lost")
	}
}

func TestISOStorageWithoutFreeSpace(t *testing.T) {
	disk := demoDisk()
	disk.Inv.Free, disk.Inv.Alongside = nil, "Needs 40 GiB of unallocated space."
	m := wizardAtDisk(true, disk)
	press(t, &m, "enter")
	items, off := m.storageChoices()
	if off["alongside"] == "" || !strings.Contains(off["alongside"], "Shrink Volume") || items[m.cursor].key != "manual" {
		t.Fatalf("items %v, reasons %v, cursor %d", items, off, m.cursor)
	}
	press(t, &m, "1")
	if m.current().key != "partitioning" {
		t.Fatal("an impossible choice was accepted")
	}

	blank := isoDisk{Path: "/dev/vda", Size: minISODiskBytes, Inv: partitionInventory{Snapshot: "blank", Firmware: "uefi"}}
	m = wizardAtDisk(true, blank)
	press(t, &m, "enter")
	if items, _ := m.storageChoices(); items[m.cursor].key != "wipe" {
		t.Fatal("an empty disk should offer the whole disk first")
	}
	press(t, &m, "enter")
	if m.needsTyping() {
		t.Fatal("an empty disk has nothing to confirm")
	}

	old := demoDisk()
	old.Inv.Table, old.Inv.Free, old.Inv.Alongside = "dos", nil, "This disk uses the old MBR layout."
	m = wizardAtDisk(true, old)
	press(t, &m, "enter", "enter")
	if items, _ := m.storageChoices(); m.current().key != "partitioning" || items[m.cursor].key == "wipe" {
		t.Fatal("erasing an old Windows disk must not be the default")
	}

	disk.Err = errors.New("unmount it first")
	m = wizardAtDisk(true, disk)
	press(t, &m, "enter")
	if m.current().key != "disk" || !strings.Contains(m.render(), "unmount it first") {
		t.Fatal("a disk the backend refuses must not be selectable")
	}
}

func TestISOManualPartitions(t *testing.T) {
	inventory := partitionInventory{Firmware: "uefi", Table: "gpt", Snapshot: "layout", Partitions: []isoPartition{
		{Path: "/dev/vda1", Role: "boot", FS: "vfat", RootReason: "type is not Linux filesystem"},
		{Path: "/dev/vda2", RootReason: "Windows, never formatted here", BootReason: "not an EFI System partition"},
		{Path: "/dev/vda3", Role: "root", BootReason: "not an EFI System partition"},
	}}
	for _, offline := range []bool{false, true} {
		m := wizardAtDisk(offline, isoDisk{Path: "/dev/vda", Size: minISODiskBytes, Inv: inventory})
		press(t, &m, "enter", "2")
		if m.current().key != "root" || m.cursor != 2 {
			t.Fatalf("landed on %s, cursor %d", m.current().key, m.cursor)
		}
		press(t, &m, "up", "enter")
		if m.picks["root"] != "" {
			t.Fatal("a Windows partition was accepted")
		}
		press(t, &m, "down", "enter", "enter")
		args := strings.Join(m.backendArgs(), " ")
		if m.current().key != afterStorage(offline) || strings.Contains(args, "--confirm-disk") {
			t.Fatal(args)
		}
		want := "--partitioning manual --root-partition /dev/vda3 --boot-partition /dev/vda1 --boot-action reuse --partition-snapshot layout --confirm-root /dev/vda3"
		if !strings.Contains(args, want) {
			t.Fatal(args)
		}
		m.gotoKey("confirm")
		m.text["typed"] = "/dev/vda"
		press(t, &m, "enter")
		if m.err == nil || m.installing {
			t.Fatal("whole disk confirmation accepted for manual install")
		}
		m.gotoKey("boot")
		press(t, &m, "e")
		if !m.busy {
			t.Fatal("editor did not launch")
		}
		next, _ := m.Update(editorDoneMsg{})
		m = next.(isoModel)
		if m.current().key != "root" || m.inventory.known() || m.picks["root"] != "" || m.picks["boot"] != "" {
			t.Fatal("stale selection after editing")
		}
	}
}

func TestISOFailureBeforeDiskWritesCanRetry(t *testing.T) {
	m := isoModelForProfile(options{iso: true}, false)
	m.w, m.h = 112, 40
	m.picks["disk"], m.picks["partitioning"] = "/dev/vda", "wipe"
	m.failed, m.installAt, m.err = true, 1, errors.New("exit status 1")
	if !strings.Contains(m.render(), "Nothing was written to your disk") {
		t.Fatal("an early failure must say the disk is untouched")
	}
	press(t, &m, "r")
	if m.failed || m.current().key != "review" {
		t.Fatal("retry should return to the review")
	}
}

func TestLoadKeyboardsAndLocales(t *testing.T) {
	dir := t.TempDir()
	rules := filepath.Join(dir, "base.lst")
	os.WriteFile(rules, []byte("! model\n  pc105  Generic\n! layout\n  us              English (US)\n  fr              French\n  custom          A user-defined custom Layout\n! variant\n  azerty          fr: French (AZERTY)\n"), 0600)
	items, err := loadKeyboards(rules)
	if err != nil || !reflect.DeepEqual(items, []choice{{"us", "English (US)", "us"}, {"fr", "French", "fr"}}) {
		t.Fatalf("%v, %v", items, err)
	}
	if got := filterChoices(items, "fr"); len(got) != 1 || got[0].key != "fr" {
		t.Fatalf("search = %v", got)
	}
	if _, err := loadLocales(filepath.Join(dir, "missing")); err == nil {
		t.Fatal("a missing list must be an error")
	}
}
