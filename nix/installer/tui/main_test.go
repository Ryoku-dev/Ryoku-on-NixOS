package main

import (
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
	choices := isoChoices("kernel")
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
	m.picks["disk"] = "/dev/vda"
	for _, want := range []string{"disk", "partitioning", "username", "hostname", "password", "compositor", "review", "confirm"} {
		if m.current().key != want {
			t.Fatalf("expected %s, got %s", want, m.current().key)
		}
		m.next()
	}
	m.back()
	m.back()
	if m.current().key != "compositor" {
		t.Fatal("back from review should return to compositor")
	}
	if got := isoChoices("compositor"); len(got) != 3 {
		t.Fatalf("offline compositor choices = %d, want 3", len(got))
	}
	m.picks["compositor"] = "umbriel"
	m.text["username"], m.text["hostname"] = "alex", "studio-1"
	args := strings.Join(m.backendArgs(), " ")
	for _, want := range []string{"--username alex", "--hostname studio-1", "--kernel latest", "--browser firefox", "--apps prompt,fastfetch", "--compositor umbriel", "--confirm-disk /dev/vda"} {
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
	m.picks["disk"] = "/dev/vda"
	m.gotoKey("confirm")
	m.text["disk-confirm"] = "/dev/sda"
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
	m.gotoKey("network")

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
	if cmd != nil || got.text["disk-confirm"] != "q" {
		t.Fatalf("confirm: q was not entered into disk confirmation: %q", got.text["disk-confirm"])
	}
}

func TestISOTimezonePickerAcceptsQAsSearch(t *testing.T) {
	o := defaultOptions()
	o.iso = true

	m := newISOModel(o)
	m.timezones = []string{
		"America/Sao_Paulo",
		"UTC",
	}

	m.gotoKey("timezone")

	before := m.text["timezone"]

	model, cmd := m.onKey("q")
	got := model.(isoModel)

	if cmd != nil {
		t.Fatal("typing q unexpectedly returned a command")
	}

	if got.timezoneQuery != "q" {
		t.Fatalf(
			"q was not entered into timezone search: got %q",
			got.timezoneQuery,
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
	if len(steps) != 7 || steps[0] != "Resolve flake inputs" || steps[1] != "Validate target config" {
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
	m.gotoKey("confirm")
	m.picks["disk"] = "/dev/vda"
	m.text["disk-confirm"] = "/dev/vda"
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
	if !strings.Contains(screen, "Do not confirm the disk again") || !strings.Contains(screen, "Full log:") || !strings.Contains(screen, "ryoku-") {
		t.Fatal("failure screen lacks safety guidance or log filename")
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
	m.gotoKey("review")
	m.picks["configuration"] = "import"
	m.picks["disk"] = "/dev/vda"
	m.text["import-path"] = "/tmp/import-test"
	screen, pages := m.layout()
	if pages == 0 || !strings.Contains(screen, "ALL DATA ON /dev/vda") || !strings.Contains(screen, "PgUp/Dn") {
		t.Fatal("compact review must show the disk warning and scrolling keys")
	}
	next, _ := m.onKey("pgdown")
	screen = next.(isoModel).render()
	if !strings.Contains(screen, "/tmp/import-test") || !strings.Contains(screen, "final confirmation") {
		t.Fatal("import details and confirmation action must be reachable")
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
	for _, size := range [][2]int{{76, 24}, {80, 25}, {128, 60}} {
		m := isoModel{w: size[0], h: size[1], installing: true, installAt: 2,
			installLogPath: "/home/nixos/.local/state/ryoku/installer/ryoku-iso-20261215-172654-2650749654.log"}
		for range 40 {
			m.installLog = append(m.installLog, "17:26:54  "+strings.Repeat("界", 100))
		}
		m.installLog = append(m.installLog, "17:26:55  latest output")
		screen, pages := m.layout()
		if pages != 0 || lipgloss.Height(screen) != m.h || lipgloss.Width(screen) != m.w {
			t.Fatalf("%v console rendered %dx%d, last page %d", size, lipgloss.Width(screen), lipgloss.Height(screen), pages)
		}
		for _, want := range []string{"Stage 3 / 7", "Partition disk", "latest output", "Full log", "abort installation"} {
			if !strings.Contains(screen, want) {
				t.Errorf("%v console missing %q", size, want)
			}
		}
		m.opts.dryRun = true
		if preview := m.render(); strings.Contains(preview, "Partition disk") || !strings.Contains(preview, "Preview configuration") {
			t.Errorf("%v preview shows incorrect stage", size)
		}
	}
}

func TestInstallerCompositors(t *testing.T) {
	for _, choices := range [][]choice{flow[0].choices, isoChoices("compositor")} {
		var keys []string
		for _, item := range choices {
			keys = append(keys, item.key)
		}
		if !reflect.DeepEqual(keys, []string{"niri", "hyprland", "umbriel"}) {
			t.Fatalf("unexpected compositor choices: %v", keys)
		}
	}
}

func TestISOPartitioning(t *testing.T) {
	t.Run("online", func(t *testing.T) { testPartitioning(t, false, "filesystem") })
	t.Run("offline", func(t *testing.T) { testPartitioning(t, true, "username") })
}

func testPartitioning(t *testing.T, offline bool, nextStep string) {
	m := isoModelForProfile(options{iso: true}, offline)
	m.disks = []isoDisk{{Path: "/dev/vda", Size: minISODiskBytes}}
	m.gotoKey("disk")
	key := func(k string) {
		next, _ := m.onKey(k)
		m = next.(isoModel)
	}
	key("enter")
	if m.current().key != "partitioning" || len(isoChoices("partitioning")) != 2 {
		t.Fatal("missing partitioning choices")
	}
	key("enter")
	if m.current().key != nextStep {
		t.Fatal("wipe must skip individual partitions")
	}
	key("esc")
	key("down")
	key("enter")
	if !m.busy || m.current().key != "root" {
		t.Fatal("manual choice must scan disk")
	}
	next, _ := m.Update(partitionsMsg{inventory: partitionInventory{Firmware: "uefi", Snapshot: "layout", Partitions: []isoPartition{
		{Role: "root", Path: "/dev/vda3"}, {Role: "boot", Path: "/dev/vda1", FS: "vfat"},
	}}})
	m = next.(isoModel)
	key("enter")
	key("enter")
	args := strings.Join(m.backendArgs(), " ")
	if m.current().key != nextStep || strings.Contains(args, "--confirm-disk") {
		t.Fatal(args)
	}
	for _, want := range []string{"--partitioning manual", "--root-partition /dev/vda3", "--boot-partition /dev/vda1", "--boot-action reuse", "--partition-snapshot layout", "--confirm-root /dev/vda3"} {
		if !strings.Contains(args, want) {
			t.Fatal(args)
		}
	}
	m.gotoKey("confirm")
	m.text["disk-confirm"] = "/dev/vda"
	key("enter")
	if m.err == nil || m.installing {
		t.Fatal("whole disk confirmation accepted for manual install")
	}
	m.gotoKey("boot")
	key("e")
	if !m.busy {
		t.Fatal("editor did not launch")
	}
	next, _ = m.Update(editorDoneMsg{})
	m = next.(isoModel)
	if m.current().key != "root" || m.inventory.Snapshot != "" || m.picks["root"] != "" || m.picks["boot"] != "" {
		t.Fatal("stale selection after editing")
	}
}
