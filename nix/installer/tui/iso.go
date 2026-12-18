package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"

	tea "charm.land/bubbletea/v2"
	"charm.land/lipgloss/v2"
	"github.com/charmbracelet/x/ansi"
)

// Match the backend minimum checked before partitioning.
const minISODiskGiB = 40
const minISODiskBytes = int64(minISODiskGiB * 1024 * 1024 * 1024)
const dryRunDiskPath = "/dev/vda"

type isoStep struct {
	key   string
	title string
	desc  string
}

var (
	usernameStep  = isoStep{key: "username", title: "Username", desc: "Create the primary Ryoku user."}
	hostnameStep  = isoStep{key: "hostname", title: "Hostname", desc: "Name this machine on your local network."}
	partitionStep = isoStep{key: "partitioning", title: "Partitioning", desc: "Choose how to use the selected disk."}
	rootStep      = isoStep{key: "root", title: "Root partition", desc: "Choose the partition to format for Ryoku (/)."}
	bootStep      = isoStep{key: "boot", title: "Boot partition", desc: "Choose the boot partition on the same disk."}
)

var isoFlow = []isoStep{
	{key: "network", title: "Network", desc: "Ryoku verifies HTTPS access to the Nix binary cache before installation."},
	{key: "disk", title: "Installation disk", desc: "Choose the disk to install on. You will choose how to partition it next."},
	partitionStep, rootStep, bootStep,
	{key: "filesystem", title: "Filesystem", desc: "Choose the filesystem for the new NixOS root."},
	usernameStep, hostnameStep,
	{key: "password", title: "Password", desc: "The plaintext password stays inside this process. Only its yescrypt hash reaches the backend."},
	{key: "timezone", title: "Timezone", desc: "Search and select your IANA timezone."},
	{key: "kernel", title: "Kernel", desc: "Choose a kernel policy from the ISO's pinned nixpkgs revision."},
	{key: "compositor", title: "Window manager", desc: "Choose the Ryoku compositor selected on first boot."},
	{key: "browser", title: "Web browser", desc: "Choose the declarative browser role."},
	{key: "shell", title: "Interactive shell", desc: "Choose the user's interactive shell."},
	{key: "apps", title: "Apps & tools", desc: "Space toggles optional software. Required desktop contracts remain installed."},
	{key: "configuration", title: "Configuration", desc: "Use Ryoku's generated configuration or import an existing NixOS flake."},
	{key: "import-path", title: "Import flake", desc: "Advanced mode: enter the directory containing the existing flake.nix."},
	{key: "import-host", title: "Import host", desc: "Optional when the imported flake exposes exactly one nixosConfiguration."},
	{key: "review", title: "Review", desc: "Check the selected devices and installation settings."},
	{key: "confirm", title: "Final confirmation", desc: "Check the target before continuing."},
}

var offlineFlow = []isoStep{
	{key: "disk", title: "Offline installation · UEFI", desc: "Choose a disk for Ryoku. The root partition will be formatted as ext4."},
	partitionStep, rootStep, bootStep,
	usernameStep, hostnameStep,
	{key: "password", title: "Password", desc: "Set the administrator password. Keyboard: US."},
	{key: "compositor", title: "Window manager", desc: "Choose the prebuilt Ryoku compositor selected on first boot."},
	{key: "review", title: "Review offline installation", desc: "Check the target disk and prebuilt settings."},
	{key: "confirm", title: "Final confirmation", desc: "Check the target before continuing."},
}

type isoDisk struct {
	Path  string
	Model string
	Size  int64
}

type isoModel struct {
	w, h, page int
	opts       options
	offline    bool
	flow       []isoStep

	idx       int
	cursor    int
	appCursor int
	appOffset int

	picks map[string]string
	keep  map[string]bool

	inventory     partitionInventory
	editorErr     error
	disks         []isoDisk
	diskLoading   bool
	syntheticDisk bool
	netChecked    bool
	netOnline     bool
	busy          bool
	status        string
	err           error

	text          map[string]string
	passwordField int
	passwordHash  string

	timezones       []string
	timezoneQuery   string
	timezoneCursor  int
	timezoneOffset  int
	timezoneLoadErr error

	installing     bool
	installAt      int
	installLog     []string
	installLogPath string
	logNotice      string
	errorTail      []string
	istream        *isoInstallStream
	done           bool
	failed         bool
}

type isoNetworkMsg struct {
	online bool
	err    error
}

type isoNetworkConfiguredMsg struct{ err error }
type isoDisksMsg struct {
	disks []isoDisk
	err   error
}
type isoPasswordHashMsg struct {
	hash string
	err  error
}
type isoTimezonesMsg struct {
	zones []string
	err   error
}
type isoInstallLineMsg string
type isoInstallStepMsg int
type isoInstallDoneMsg struct {
	err       error
	notice    string
	errorTail []string
}

type isoInstallStream struct {
	ch       chan tea.Msg
	cmd      *exec.Cmd
	procDone chan struct{}
	stop     chan struct{}
}

func (s *isoInstallStream) wait() tea.Cmd { return func() tea.Msg { return <-s.ch } }

func (s *isoInstallStream) kill() {
	if s == nil || s.cmd == nil || s.cmd.Process == nil {
		return
	}
	close(s.stop)
	select {
	case <-s.procDone:
		return
	default:
	}
	if err := syscall.Kill(-s.cmd.Process.Pid, syscall.SIGTERM); err != nil {
		_ = s.cmd.Process.Signal(syscall.SIGTERM)
	}
	if s.procDone != nil {
		select {
		case <-s.procDone:
			return
		case <-time.After(3 * time.Second):
		}
	}
	_ = syscall.Kill(-s.cmd.Process.Pid, syscall.SIGKILL)
	<-s.procDone
}

func newISOModel(opts options) isoModel {
	_, err := os.Stat("/etc/ryoku/offline")
	return isoModelForProfile(opts, err == nil)
}

func isoModelForProfile(opts options, offline bool) isoModel {
	keep := map[string]bool{}
	for _, app := range optionalApps() {
		keep[app.ID] = true
	}
	m := isoModel{
		opts: opts,
		flow: isoFlow,
		picks: map[string]string{
			"partitioning":  "wipe",
			"filesystem":    "ext4",
			"kernel":        "default",
			"compositor":    "niri",
			"browser":       "chromium",
			"shell":         "fish",
			"configuration": "ryoku",
		},
		keep: keep,
		text: map[string]string{
			"username":     "user",
			"hostname":     "ryoku",
			"password":     "",
			"confirm":      "",
			"timezone":     "UTC",
			"locale":       "en_US.UTF-8",
			"keyboard":     "us",
			"import-path":  "",
			"import-host":  "",
			"disk-confirm": "",
		},
	}
	if offline {
		m.offline = true
		m.flow = offlineFlow
		m.picks["kernel"] = "latest"
		m.picks["browser"] = "firefox"
		m.text["username"] = "ryoku"
		m.keep = map[string]bool{"prompt": true, "fastfetch": true}
	}
	return m
}

func (m isoModel) Init() tea.Cmd {
	if m.offline {
		return isoLoadDisksCmd()
	}
	return tea.Batch(
		isoCheckNetworkCmd(),
		isoLoadDisksCmd(),
		isoLoadTimezonesCmd(),
	)
}

func isoCheckNetworkCmd() tea.Cmd {
	return func() tea.Msg {
		ctx, cancel := context.WithTimeout(
			context.Background(),
			30*time.Second,
		)
		defer cancel()

		var lastErr error

		for {
			cmd := exec.CommandContext(
				ctx,
				"curl",
				"-fsS",
				"--connect-timeout", "2",
				"--max-time", "4",
				"https://cache.nixos.org/nix-cache-info",
			)

			if err := cmd.Run(); err == nil {
				return isoNetworkMsg{online: true}
			} else {
				lastErr = err
			}

			if ctx.Err() != nil {
				break
			}

			select {
			case <-ctx.Done():
				return isoNetworkMsg{
					online: false,
					err:    lastErr,
				}
			case <-time.After(3 * time.Second):
			}
		}

		return isoNetworkMsg{
			online: false,
			err:    lastErr,
		}
	}
}

func isoLoadTimezonesCmd() tea.Cmd {
	return func() tea.Msg {
		zones, err := loadTimezones(os.Getenv("RYOKU_ZONEINFO_DIR"))

		return isoTimezonesMsg{
			zones: zones,
			err:   err,
		}
	}
}

func isoConfigureNetworkCmd() tea.Cmd {
	return tea.ExecProcess(exec.Command("nmtui-connect"), func(err error) tea.Msg {
		return isoNetworkConfiguredMsg{err: err}
	})
}

type lsblkDisk struct {
	Path  string          `json:"path"`
	Size  json.RawMessage `json:"size"`
	Model string          `json:"model"`
	Type  string          `json:"type"`
	RO    json.RawMessage `json:"ro"`
}

type lsblkRoot struct {
	Blockdevices []lsblkDisk `json:"blockdevices"`
}

func parseJSONInt(raw json.RawMessage) int64 {
	var n int64
	if err := json.Unmarshal(raw, &n); err == nil {
		return n
	}
	var s string
	if err := json.Unmarshal(raw, &s); err == nil {
		n, _ = strconv.ParseInt(s, 10, 64)
	}
	return n
}

func parseJSONBool(raw json.RawMessage) bool {
	var b bool
	if err := json.Unmarshal(raw, &b); err == nil {
		return b
	}
	var n int
	if err := json.Unmarshal(raw, &n); err == nil {
		return n != 0
	}
	return false
}

func canonicalWholeDisk(dev string) string {
	dev = strings.TrimSpace(dev)
	if !strings.HasPrefix(dev, "/dev/") {
		return ""
	}
	typeOut, err := exec.Command("lsblk", "-dnro", "TYPE", dev).Output()
	if err != nil {
		return ""
	}
	if strings.TrimSpace(string(typeOut)) == "disk" {
		if p, err := filepath.EvalSymlinks(dev); err == nil {
			return p
		}
		return dev
	}
	parent, err := exec.Command("lsblk", "-dnro", "PKNAME", dev).Output()
	if err != nil || strings.TrimSpace(string(parent)) == "" {
		return ""
	}
	return "/dev/" + strings.TrimSpace(string(parent))
}

func detectLiveDisk() string {
	for _, mountpoint := range []string{"/iso", "/nix/.ro-store", "/run/rootfsbase", "/"} {
		out, err := exec.Command("findmnt", "-nro", "SOURCE", mountpoint).Output()
		if err != nil {
			continue
		}
		if disk := canonicalWholeDisk(strings.TrimSpace(string(out))); disk != "" {
			return disk
		}
	}
	return ""
}

func isoLoadDisksCmd() tea.Cmd {
	return func() tea.Msg {
		out, err := exec.Command("lsblk", "-J", "-b", "-d", "-o", "PATH,SIZE,MODEL,TYPE,RO").Output()
		if err != nil {
			return isoDisksMsg{err: err}
		}
		var root lsblkRoot
		if err := json.Unmarshal(out, &root); err != nil {
			return isoDisksMsg{err: err}
		}
		live := detectLiveDisk()
		var disks []isoDisk
		for _, d := range root.Blockdevices {
			size := parseJSONInt(d.Size)
			if d.Type != "disk" || parseJSONBool(d.RO) || size < minISODiskBytes {
				continue
			}
			path := d.Path
			if p, err := filepath.EvalSymlinks(path); err == nil {
				path = p
			}
			if live != "" && path == live {
				continue
			}
			disks = append(disks, isoDisk{Path: path, Model: strings.TrimSpace(d.Model), Size: size})
		}
		return isoDisksMsg{disks: disks}
	}
}

func isoHashPasswordCmd(password string) tea.Cmd {
	return func() tea.Msg {
		cmd := exec.Command("mkpasswd", "-m", "yescrypt", "-s")
		cmd.Stdin = strings.NewReader(password)
		var stdout, stderr bytes.Buffer
		cmd.Stdout = &stdout
		cmd.Stderr = &stderr
		if err := cmd.Run(); err != nil {
			return isoPasswordHashMsg{err: fmt.Errorf("password hashing failed: %v: %s", err, strings.TrimSpace(stderr.String()))}
		}
		hash := strings.TrimSpace(stdout.String())
		if hash == "" || !strings.HasPrefix(hash, "$y$") {
			return isoPasswordHashMsg{err: fmt.Errorf("password hashing returned an invalid yescrypt hash")}
		}
		return isoPasswordHashMsg{hash: hash}
	}
}

func (m isoModel) current() isoStep {
	return m.flow[clamp(m.idx, 0, len(m.flow)-1)]
}

func (m *isoModel) gotoKey(key string) {
	for i, step := range m.flow {
		if step.key == key {
			m.idx = i
			m.cursor = 0
			return
		}
	}
}

func (m isoModel) afterStorage() string {
	if m.offline {
		return "username"
	}
	return "filesystem"
}

func (m *isoModel) next() {
	key := m.current().key
	if (key == "network" && m.opts.dryRun && m.syntheticDisk) || (key == "partitioning" && m.picks[key] == "wipe") {
		m.gotoKey(m.afterStorage())
		return
	}
	if key == "configuration" && m.picks["configuration"] == "ryoku" {
		m.gotoKey("review")
		return
	}
	if key == "import-host" {
		m.gotoKey("review")
		return
	}
	if key == "review" {
		m.gotoKey("confirm")
		return
	}
	if m.idx < len(m.flow)-1 {
		m.idx++
		m.cursor = 0
	}
}

func (m *isoModel) back() {
	key := m.current().key
	if key == "filesystem" && m.opts.dryRun && m.syntheticDisk {
		m.gotoKey("network")
		return
	}
	if key == m.afterStorage() && m.picks["partitioning"] == "wipe" {
		m.gotoKey("partitioning")
		return
	}
	if !m.offline && key == "review" && m.picks["configuration"] == "ryoku" {
		m.gotoKey("configuration")
		return
	}
	if key == "confirm" {
		m.gotoKey("review")
		return
	}
	if m.idx > 0 {
		m.idx--
		m.cursor = 0
	}
}

func isoChoices(key string) []choice {
	switch key {
	case "partitioning":
		return []choice{{"wipe", "Wipe entire disk", "Erase all partitions and create a new layout automatically."}, {"manual", "Manual partitioning", "Create or select GPT partitions. Keep other partitions intact."}}
	case "filesystem":
		return []choice{{"ext4", "ext4", "mature · simple · conservative default"}, {"btrfs", "Btrfs", "checksums · snapshots capable"}}
	case "kernel":
		return []choice{
			{"default", "NixOS default", "LTS-oriented default from the pinned nixpkgs"},
			{"latest", "Latest", "newest kernel package exposed by the pinned nixpkgs"},
			{"zen", "Zen", "desktop-focused tuning from linuxPackages_zen"},
		}
	case "compositor":
		return compositorChoices
	case "browser":
		return []choice{{"chromium", "Chromium", "Chromium engine · Ryoku NixOS default"}, {"firefox", "Firefox", "Gecko engine · Mozilla browser"}}
	case "shell":
		return []choice{{"fish", "Fish", "Ryoku default · friendly interactive shell"}, {"zsh", "Zsh", "Ryoku integration · user .zshrc remains user-owned"}}
	case "configuration":
		return []choice{
			{"ryoku", "Ryoku configuration", "recommended · installer owns the generated NixOS profile"},
			{"import", "Import existing NixOS flake", "ADVANCED · only adds the Ryoku flake input"},
		}
	}
	return nil
}

var (
	hostnameRE = regexp.MustCompile(`^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$|^[A-Za-z0-9]$`)
	usernameRE = regexp.MustCompile(`^[a-z_][a-z0-9_-]{0,31}$`)
	timezoneRE = regexp.MustCompile(`^[A-Za-z0-9_+.-]+(?:/[A-Za-z0-9_+.-]+)*$`)
	localeRE   = regexp.MustCompile(`^[A-Za-z0-9_.@-]+$`)
	keyboardRE = regexp.MustCompile(`^[A-Za-z0-9_,+-]+$`)
)

func (m isoModel) validateTextStep(key string) error {
	v := strings.TrimSpace(m.text[key])
	switch key {
	case "hostname":
		if !hostnameRE.MatchString(v) {
			return fmt.Errorf("hostname must contain only letters, digits and internal hyphens")
		}
	case "username":
		if !usernameRE.MatchString(v) {
			return fmt.Errorf("username must start with a lowercase letter or underscore")
		}
	case "timezone":
		if !timezoneRE.MatchString(v) || strings.Contains(v, "..") {
			return fmt.Errorf("invalid IANA timezone")
		}
	case "locale":
		if !localeRE.MatchString(v) {
			return fmt.Errorf("invalid locale")
		}
	case "keyboard":
		if !keyboardRE.MatchString(v) {
			return fmt.Errorf("invalid XKB keyboard layout")
		}
	case "import-path":
		if v == "" {
			return fmt.Errorf("enter the flake directory to import")
		}
		st, err := os.Stat(v)
		if err != nil || !st.IsDir() {
			return fmt.Errorf("import path is not a directory")
		}
		if _, err := os.Stat(filepath.Join(v, "flake.nix")); err != nil {
			return fmt.Errorf("import path does not contain flake.nix")
		}
	}
	return nil
}

func inputKey(k string) (string, bool) {
	if k == "space" || k == " " {
		return " ", true
	}
	if len([]rune(k)) == 1 {
		r := []rune(k)[0]
		if r >= 0x20 && r != 0x7f {
			return string(r), true
		}
	}
	return "", false
}

func appendInput(value, k string) string {
	if k == "backspace" {
		r := []rune(value)
		if len(r) > 0 {
			return string(r[:len(r)-1])
		}
		return value
	}
	if s, ok := inputKey(k); ok {
		return value + s
	}
	return value
}

func (m *isoModel) setChoiceCursor(key string) {
	if key == "root" || key == "boot" {
		m.cursor = 0
		for i, p := range m.candidates(key) {
			if p.Path == m.picks[key] {
				m.cursor = i
			}
		}
		return
	}
	choices := isoChoices(key)
	for i, c := range choices {
		if c.key == m.picks[key] {
			m.cursor = i
			return
		}
	}
	m.cursor = 0
}

func (m isoModel) selectedApps() []string {
	var out []string
	for _, app := range optionalApps() {
		if m.keep[app.ID] {
			out = append(out, app.ID)
		}
	}
	return out
}

func (m isoModel) selectedDisk() string {
	if len(m.disks) == 0 {
		return ""
	}
	i := clamp(m.cursor, 0, len(m.disks)-1)
	return m.disks[i].Path
}

func (m *isoModel) fixAppScroll() {
	visible := appRows(m.h)
	apps := optionalApps()
	m.appCursor = clamp(m.appCursor, 0, len(apps)-1)
	if m.appCursor < m.appOffset {
		m.appOffset = m.appCursor
	}
	if m.appCursor >= m.appOffset+visible {
		m.appOffset = m.appCursor - visible + 1
	}
}

func (m isoModel) backendArgs() []string {
	apps := m.selectedApps()
	appArg := "none"
	if len(apps) > 0 {
		appArg = strings.Join(apps, ",")
	}
	args := []string{
		"--iso", "--yes",
	}
	if m.opts.sourceExplicit {
		args = append(args, "--source", m.opts.source)
	}
	args = append(args,
		"--disk", m.picks["disk"],
		"--filesystem", m.picks["filesystem"],
		"--hostname", strings.TrimSpace(m.text["hostname"]),
		"--username", strings.TrimSpace(m.text["username"]),
		"--timezone", strings.TrimSpace(m.text["timezone"]),
		"--locale", strings.TrimSpace(m.text["locale"]),
		"--keyboard", strings.TrimSpace(m.text["keyboard"]),
		"--kernel", m.picks["kernel"],
		"--gpu", "auto",
		"--firmware", "auto",
		"--compositor", m.picks["compositor"],
		"--browser", m.picks["browser"],
		"--shell", m.picks["shell"],
		"--apps", appArg,
		"--config-mode", m.picks["configuration"],
	)
	if m.picks["partitioning"] == "manual" {
		args = append(args, "--partitioning", "manual", "--root-partition", m.picks["root"], "--boot-partition", m.picks["boot"], "--boot-action", m.picks["boot-action"], "--partition-snapshot", m.inventory.Snapshot, "--confirm-root", m.picks["root"])
	} else {
		args = append(args, "--confirm-disk", m.picks["disk"])
	}
	if m.picks["configuration"] == "import" {
		args = append(args, "--import-flake", strings.TrimSpace(m.text["import-path"]))
		if host := strings.TrimSpace(m.text["import-host"]); host != "" {
			args = append(args, "--import-host", host)
		}
	}
	if m.opts.dryRun {
		args = append(args, "--dry-run")
	}
	return args
}

func isoInstallStepIndex(id string) (int, bool) {
	order := []string{"lock", "validate", "partition", "filesystems", "configuration", "install", "finalize"}
	for i, step := range order {
		if step == id {
			return i, true
		}
	}
	return 0, false
}

var isoANSI = regexp.MustCompile("\\x1b\\[[0-9;?]*[ -/]*[@-~]")

func isoSanitizeLine(s string) string {
	s = strings.TrimRight(s, "\r")
	if i := strings.LastIndexByte(s, '\r'); i >= 0 {
		s = s[i+1:]
	}
	s = isoANSI.ReplaceAllString(s, "")
	return strings.Map(func(r rune) rune {
		if r == '\t' {
			return r
		}
		if r < 0x20 || r == 0x7f {
			return -1
		}
		return r
	}, s)
}

func (m *isoModel) startInstall() tea.Cmd {
	stream := &isoInstallStream{ch: make(chan tea.Msg, 128), procDone: make(chan struct{}), stop: make(chan struct{})}
	m.istream = stream
	log, err := openInstallLog(m.opts)
	if err != nil {
		return func() tea.Msg { return isoInstallDoneMsg{err: err} }
	}
	m.installLogPath = log.file.Name()
	cmd := exec.Command(backendPath(), m.backendArgs()...)
	cmd.Env = os.Environ()
	if m.picks["configuration"] == "ryoku" && !m.opts.dryRun {
		cmd.Env = append(cmd.Env, "RYOKU_INSTALL_PASSWORD_HASH="+m.passwordHash)
	}
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	cmd.WaitDelay = 3 * time.Second
	send := func(msg tea.Msg) {
		select {
		case stream.ch <- msg:
		case <-stream.stop:
		}
	}
	var errors []string
	out := &logOutput{screen: io.Discard, log: log, source: "stdout", onLine: func(line, display string) {
		if id, ok := strings.CutPrefix(line, "@@RYOKU_STEP "); ok {
			if idx, ok := isoInstallStepIndex(strings.TrimSpace(id)); ok {
				send(isoInstallStepMsg(idx))
				return
			}
		}
		if display != "" {
			send(isoInstallLineMsg(display))
		}
	}}
	errOut := &logOutput{screen: io.Discard, log: log, source: "stderr", onLine: func(_, display string) {
		if display == "" {
			return
		}
		errors = append(errors, display)
		if len(errors) > 8 {
			errors = errors[len(errors)-8:]
		}
		send(isoInstallLineMsg(display))
	}}
	cmd.Stdout, cmd.Stderr = out, errOut
	stream.cmd = cmd
	if err := cmd.Start(); err != nil {
		notice := log.finish(err)
		close(stream.procDone)
		return func() tea.Msg { return isoInstallDoneMsg{err: err, notice: notice} }
	}
	go func() {
		defer close(stream.procDone)
		err := cmd.Wait()
		if len(out.partial) > 0 {
			out.flush()
		}
		if len(errOut.partial) > 0 {
			errOut.flush()
		}
		send(isoInstallDoneMsg{err: err, notice: log.finish(err), errorTail: errors})
	}()
	return stream.wait()
}

func (m isoModel) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		m.w, m.h = msg.Width, msg.Height
		m.fixAppScroll()
		m.fixTimezoneScroll()
		return m, nil
	case isoNetworkMsg:
		m.netChecked = true
		m.netOnline = msg.online
		m.busy = false
		if msg.online {
			m.status = "Connected to cache.nixos.org over HTTPS"
			m.err = nil
		} else {
			m.status = "No working HTTPS connection"
			m.err = msg.err
		}
		return m, nil
	case isoNetworkConfiguredMsg:
		m.busy = true
		m.status = "Rechecking network…"
		if msg.err != nil {
			m.err = msg.err
		}
		return m, isoCheckNetworkCmd()
	case editorDoneMsg:
		m.gotoKey("root")
		m.editorErr = msg.err
		cmd := m.scanPartitions()
		return m, cmd
	case partitionsMsg:
		m.busy = false
		m.err = msg.err
		m.inventory = msg.inventory
		if m.err == nil && m.editorErr != nil {
			m.err = fmt.Errorf("partition editor failed: %v", m.editorErr)
		}
		m.editorErr = nil
		return m, nil
	case isoDisksMsg:
		m.diskLoading = false
		if m.opts.dryRun && (msg.err != nil || len(msg.disks) == 0) {
			m.syntheticDisk = true
			m.disks = nil
			m.picks["disk"] = dryRunDiskPath
			m.err = nil
			m.status = "No eligible disks found; using /dev/vda as a synthetic dry-run target"
			if m.current().key == "disk" {
				m.next()
				m.setChoiceCursor(m.current().key)
			}
		} else if msg.err != nil {
			m.err = msg.err
		} else {
			m.syntheticDisk = false
			m.disks = msg.disks
		}
		return m, nil
	case isoPasswordHashMsg:
		m.busy = false
		if msg.err != nil {
			m.err = msg.err
			return m, nil
		}
		m.passwordHash = msg.hash
		m.text["password"] = ""
		m.text["confirm"] = ""
		m.err = nil
		m.next()
		return m, nil
	case isoTimezonesMsg:
		m.timezones = msg.zones
		m.timezoneLoadErr = msg.err
		if msg.err == nil {
			m.timezoneCursor = 0
			for i, zone := range m.timezones {
				if zone == m.text["timezone"] {
					m.timezoneCursor = i
					break
				}
			}
			m.fixTimezoneScroll()
		}
		return m, nil
	case isoInstallLineMsg:
		m.installLog = append(m.installLog, string(msg))
		if len(m.installLog) > 300 {
			m.installLog = m.installLog[len(m.installLog)-300:]
		}
		return m, m.istream.wait()
	case isoInstallStepMsg:
		m.installAt = int(msg)
		return m, m.istream.wait()
	case isoInstallDoneMsg:
		m.installing = false
		m.text["disk-confirm"] = ""
		m.err = msg.err
		m.failed = msg.err != nil
		m.logNotice = msg.notice
		m.errorTail = msg.errorTail
		if msg.err == nil {
			m.done = true
			m.installAt = len(isoInstallSteps())
		}
		return m, nil
	case tea.KeyPressMsg:
		return m.onKey(msg.String())
	case tea.MouseWheelMsg:
		if msg.Button == tea.MouseWheelUp {
			return m.onKey("up")
		}
		if msg.Button == tea.MouseWheelDown {
			return m.onKey("down")
		}
	}
	return m, nil
}

func (m isoModel) onKey(k string) (tea.Model, tea.Cmd) {
	if k == "pgup" || k == "pgdown" {
		if k == "pgup" {
			m.page = max(0, m.page-1)
		} else {
			_, last := m.layout()
			m.page = min(last, m.page+1)
		}
		return m, nil
	}
	m.page = 0
	if k == "ctrl+c" {
		if m.installing {
			m.istream.kill()
		}
		return m, tea.Quit
	}
	if m.done || m.failed {
		if k == "enter" || k == "q" || k == "esc" {
			return m, tea.Quit
		}
		return m, nil
	}
	if m.installing {
		return m, nil
	}
	if m.busy {
		return m, nil
	}
	if k == "q" {
		switch m.current().key {
		case "password", "hostname", "username", "timezone", "locale", "keyboard", "import-path", "import-host", "confirm":
			// q is normal text while the user is typing into a field.
		default:
			return m, tea.Quit
		}
	}
	if k == "esc" {
		m.err = nil

		if m.current().key == "timezone" {
			m.timezoneQuery = ""
			m.timezoneCursor = 0
			m.timezoneOffset = 0
		}

		m.back()
		m.setChoiceCursor(m.current().key)
		return m, nil
	}

	key := m.current().key
	switch key {
	case "network":
		if !m.netChecked {
			return m, nil
		}
		if m.netOnline {
			if k == "enter" || k == "tab" {
				m.next()
			}
			return m, nil
		}
		if k == "up" || k == "k" {
			m.cursor = clamp(m.cursor-1, 0, 2)
		} else if k == "down" || k == "j" {
			m.cursor = clamp(m.cursor+1, 0, 2)
		} else if k == "enter" {
			switch m.cursor {
			case 0:
				m.busy = true
				m.status = "Opening NetworkManager…"
				return m, isoConfigureNetworkCmd()
			case 1:
				m.busy = true
				m.status = "Rechecking network…"
				return m, isoCheckNetworkCmd()
			case 2:
				return m, tea.Quit
			}
		}
		return m, nil
	case "root", "boot":
		return m.partitionKey(k)
	case "disk":
		if len(m.disks) == 0 {
			if k == "r" {
				m.diskLoading = true
				return m, isoLoadDisksCmd()
			}
			return m, nil
		}
		if k == "up" || k == "k" {
			m.cursor = clamp(m.cursor-1, 0, len(m.disks)-1)
		} else if k == "down" || k == "j" {
			m.cursor = clamp(m.cursor+1, 0, len(m.disks)-1)
		} else if k == "enter" || k == "tab" {
			if m.picks["disk"] != m.selectedDisk() {
				m.picks["partitioning"] = "wipe"
			}
			m.picks["disk"] = m.selectedDisk()
			m.next()
			m.setChoiceCursor(m.current().key)
		}
		return m, nil
	case "apps":
		apps := optionalApps()
		switch k {
		case "up", "k":
			m.appCursor = clamp(m.appCursor-1, 0, len(apps)-1)
		case "down", "j":
			m.appCursor = clamp(m.appCursor+1, 0, len(apps)-1)
		case "space", " ":
			m.keep[apps[m.appCursor].ID] = !m.keep[apps[m.appCursor].ID]
		case "a":
			for _, app := range apps {
				m.keep[app.ID] = true
			}
		case "n":
			for _, app := range apps {
				m.keep[app.ID] = false
			}
		case "enter", "tab":
			m.next()
			m.setChoiceCursor(m.current().key)
		}
		m.fixAppScroll()
		return m, nil
	case "password":
		if k == "tab" {
			m.passwordField = 1 - m.passwordField
			return m, nil
		}
		if k == "enter" {
			if m.passwordField == 0 {
				m.passwordField = 1
				return m, nil
			}
			if m.text["password"] == "" {
				m.err = fmt.Errorf("password cannot be empty")
				return m, nil
			}
			if m.text["password"] != m.text["confirm"] {
				m.err = fmt.Errorf("passwords do not match")
				return m, nil
			}
			m.busy = true
			m.err = nil
			return m, isoHashPasswordCmd(m.text["password"])
		}
		field := "password"
		if m.passwordField == 1 {
			field = "confirm"
		}
		m.text[field] = appendInput(m.text[field], k)
		return m, nil
	case "timezone":
		return m.onTimezoneKey(k)
	case "hostname", "username", "locale", "keyboard", "import-path", "import-host":
		if k == "enter" || k == "tab" {
			if err := m.validateTextStep(key); err != nil {
				m.err = err
				return m, nil
			}
			m.err = nil
			m.next()
			m.setChoiceCursor(m.current().key)
			return m, nil
		}
		m.text[key] = appendInput(m.text[key], k)
		return m, nil
	case "review":
		if k == "enter" {
			m.text["disk-confirm"] = ""
			m.next()
		}
		return m, nil
	case "confirm":
		if k == "enter" {
			if m.opts.dryRun || (m.confirmationTarget() != "" && m.text["disk-confirm"] == m.confirmationTarget()) {
				m.installing = true
				m.installAt = 0
				m.installLog = nil
				m.failed = false
				m.err = nil
				return m, m.startInstall()
			}
			m.err = fmt.Errorf("confirmation must exactly match %s", m.confirmationTarget())
			return m, nil
		}
		m.text["disk-confirm"] = appendInput(m.text["disk-confirm"], k)
		return m, nil
	}

	choices := isoChoices(key)
	if len(choices) > 0 {
		if k == "up" || k == "k" {
			m.cursor = clamp(m.cursor-1, 0, len(choices)-1)
		} else if k == "down" || k == "j" {
			m.cursor = clamp(m.cursor+1, 0, len(choices)-1)
		} else if k == "enter" || k == "tab" {
			m.picks[key] = choices[m.cursor].key
			m.next()
			if key == "partitioning" && m.picks[key] == "manual" {
				cmd := m.scanPartitions()
				return m, cmd
			}
			m.setChoiceCursor(m.current().key)
		}
	}
	return m, nil
}

func humanBytes(n int64) string {
	const gib = 1024 * 1024 * 1024
	if n <= 0 {
		return "0 GiB"
	}
	return fmt.Sprintf("%.1f GiB", float64(n)/gib)
}

func (m isoModel) networkBody() string {
	if !m.netChecked || m.busy {
		return fg(cSub, "Waiting for network; automatically retrying for up to 30 seconds…")
	}
	if m.netOnline {
		return bold(cGreen, checkGlyph()+"  Connected") + "\n\n" + fg(cSub, "The Nix cache is reachable over HTTPS. Press Enter to continue.")
	}
	items := []string{"Configure network", "Retry connection", "Quit installer"}
	var b strings.Builder
	b.WriteString(bold(cRed, "Cannot reach Nix cache over HTTPS") + "\n\n")
	for i, item := range items {
		prefix := "  "
		if i == m.cursor {
			prefix = bold(cBrand, "▌ ")
		}
		b.WriteString(prefix + fg(cText, item) + "\n")
	}
	b.WriteString("\n" + fg(cSub, "Network setup opens NetworkManager's nmtui and returns here automatically."))
	return b.String()
}

func (m isoModel) diskBody() string {
	if m.diskLoading {
		return fg(cSub, "Scanning writable disks …")
	}
	if len(m.disks) == 0 {
		return bold(cRed, "No eligible writable disks found") + "\n\n" + fg(cSub, fmt.Sprintf("Ryoku hides the live installer disk and disks smaller than %d GiB. Press R to rescan.", minISODiskGiB))
	}
	var b strings.Builder
	for i, disk := range m.disks {
		prefix := "  "
		name := fg(cText, disk.Path)
		if i == m.cursor {
			prefix = bold(cBrand, "▌ ")
			name = bold(cText, disk.Path)
		}
		model := disk.Model
		if model == "" {
			model = "Unknown disk"
		}
		b.WriteString(prefix + name + "  " + fg(cSub, humanBytes(disk.Size)+" · "+model) + "\n")
	}
	b.WriteString("\n" + bold(cYell, "Next, choose Wipe entire disk or Manual partitioning."))
	return b.String()
}

func masked(s string) string {
	if s == "" {
		return ""
	}
	return strings.Repeat("•", len([]rune(s)))
}

func inputLine(label, value string, active, secret bool) string {
	shown := value
	if secret {
		shown = masked(value)
	}
	cursor := "  "
	if active {
		cursor = bold(cBrand, "▌ ")
	}
	return cursor + fg(cSub, fmt.Sprintf("%-12s", label)) + fg(cText, shown) + fg(cDim, "_")
}

func (m isoModel) passwordBody() string {
	return inputLine("* Password", m.text["password"], m.passwordField == 0, true) + "\n\n" +
		inputLine("* Confirm", m.text["confirm"], m.passwordField == 1, true) + "\n\n" +
		fg(cSub, "Tab switches fields. Enter on Confirm hashes the password with yescrypt.")
}

func (m isoModel) textBody(key string) string {
	label := m.current().title
	if key == "import-host" {
		label = "Host"
	}
	return inputLine(label, m.text[key], true, false)
}

func (m isoModel) filteredTimezones() []string {
	return filterTimezones(m.timezones, m.timezoneQuery)
}

func (m isoModel) timezoneVisibleCount() int {
	switch {
	case m.h > 40:
		return 12
	case m.h > 32:
		return 9
	default:
		return 6
	}
}

func (m *isoModel) fixTimezoneScroll() {
	matches := m.filteredTimezones()

	if len(matches) == 0 {
		m.timezoneCursor = 0
		m.timezoneOffset = 0
		return
	}

	visible := m.timezoneVisibleCount()
	m.timezoneCursor = clamp(m.timezoneCursor, 0, len(matches)-1)

	if m.timezoneCursor < m.timezoneOffset {
		m.timezoneOffset = m.timezoneCursor
	}

	if m.timezoneCursor >= m.timezoneOffset+visible {
		m.timezoneOffset = m.timezoneCursor - visible + 1
	}

	maxOffset := len(matches) - visible
	if maxOffset < 0 {
		maxOffset = 0
	}

	m.timezoneOffset = clamp(m.timezoneOffset, 0, maxOffset)
}

func (m isoModel) onTimezoneKey(k string) (tea.Model, tea.Cmd) {
	matches := m.filteredTimezones()

	switch k {
	case "up":
		if len(matches) > 0 {
			m.timezoneCursor = clamp(
				m.timezoneCursor-1,
				0,
				len(matches)-1,
			)
		}

	case "down":
		if len(matches) > 0 {
			m.timezoneCursor = clamp(
				m.timezoneCursor+1,
				0,
				len(matches)-1,
			)
		}

	case "enter", "tab":
		if len(matches) == 0 {
			m.err = fmt.Errorf(
				"no timezones match %q",
				m.timezoneQuery,
			)
			return m, nil
		}

		m.text["timezone"] = matches[m.timezoneCursor]
		m.timezoneQuery = ""
		m.timezoneCursor = 0
		m.timezoneOffset = 0
		m.err = nil

		m.next()
		m.setChoiceCursor(m.current().key)

		return m, nil

	case "backspace":
		m.timezoneQuery = appendInput(m.timezoneQuery, k)
		m.timezoneCursor = 0
		m.timezoneOffset = 0
		m.err = nil

	default:
		if value, ok := inputKey(k); ok {
			m.timezoneQuery += value
			m.timezoneCursor = 0
			m.timezoneOffset = 0
			m.err = nil
		}
	}

	m.fixTimezoneScroll()

	return m, nil
}

func (m isoModel) timezoneBody() string {
	if m.timezoneLoadErr != nil {
		return bold(cRed, "Could not load timezone database") +
			"\n\n" + fg(cSub, m.timezoneLoadErr.Error()) +
			"\n\n" + fg(cSub, "Check RYOKU_ZONEINFO_DIR and rebuild the installer.")
	}

	if len(m.timezones) == 0 {
		return fg(cSub, "Loading timezone database…")
	}

	matches := m.filteredTimezones()

	var b strings.Builder

	b.WriteString(inputLine(
		"Search",
		m.timezoneQuery,
		true,
		false,
	) + "\n")

	b.WriteString(
		fg(cSub, fmt.Sprintf("%d matching timezones", len(matches))) +
			"\n\n",
	)

	if len(matches) == 0 {
		b.WriteString(bold(cYell, "No matching timezones found."))
	} else {
		visible := m.timezoneVisibleCount()

		start := clamp(
			m.timezoneOffset,
			0,
			max(0, len(matches)-visible),
		)

		end := clamp(start+visible, 0, len(matches))

		for i := start; i < end; i++ {
			prefix := "  "
			name := fg(cText, matches[i])

			if i == m.timezoneCursor {
				prefix = bold(cBrand, "▌ ")
				name = bold(cText, matches[i])
			}

			b.WriteString(prefix + name + "\n")
		}
	}

	b.WriteString(
		"\n" + fg(cSub, "Current selection: ") +
			bold(cText, m.text["timezone"]),
	)

	return b.String()
}

func (m isoModel) reviewBody() string {
	row := func(k, v string) string { return fg(cSub, fmt.Sprintf("%-13s", k)) + fg(cText, v) }
	apps := m.selectedApps()
	notice := bold(cRed, "ALL DATA ON "+m.picks["disk"]+" WILL BE ERASED.")
	if m.picks["partitioning"] == "manual" {
		notice = m.manualWarning()
	}
	if m.opts.dryRun {
		notice = bold(cYell, "Dry run   The disk and its files are preserved.")
	}
	lines := []string{notice, "",
		row("Disk", m.picks["disk"]),
		row("Filesystem", m.picks["filesystem"]),
		row("Hostname", strings.TrimSpace(m.text["hostname"])),
		row("Username", strings.TrimSpace(m.text["username"])),
		row("Timezone", strings.TrimSpace(m.text["timezone"])),
		row("Locale", strings.TrimSpace(m.text["locale"])),
		row("Keyboard", strings.TrimSpace(m.text["keyboard"])),
		row("Kernel", m.picks["kernel"]),
		row("Window mgr", m.picks["compositor"]),
		row("Browser", m.picks["browser"]),
		row("Shell", m.picks["shell"]),
		row("Apps", fmt.Sprintf("%d selected", len(apps))),
		row("Config", m.picks["configuration"]),
	}
	if m.picks["configuration"] == "import" {
		host := strings.TrimSpace(m.text["import-host"])
		if host == "" {
			host = "auto-detect single host"
		}
		lines = append(lines,
			row("Import", strings.TrimSpace(m.text["import-path"])),
			row("Import host", host), "",
			bold(cYell, "ADVANCED IMPORT: the imported flake owns users, kernel, desktop modules and system policy."),
			fg(cSub, "Ryoku only adds its flake input. The installer replaces root hardware-configuration.nix for this machine."),
			fg(cSub, "Earlier profile choices are shown for transparency but are not injected into the imported configuration."),
		)
	}
	return strings.Join(lines, "\n")
}

func (m isoModel) confirmBody() string {
	if m.opts.dryRun {
		return bold(cGreen, "Dry run confirmation") + "\n\n" + fg(cSub, "Press Enter to validate the complete backend plan. No disk will be touched.")
	}
	warning := bold(cRed, "ALL DATA ON "+m.picks["disk"]+" WILL BE ERASED.")
	if m.picks["partitioning"] == "manual" {
		warning = m.manualWarning()
	}
	return warning + "\n\n" +
		fg(cText, "Type exactly: ") + bold(cYell, m.confirmationTarget()) + "\n\n" +
		inputLine("Confirm", m.text["disk-confirm"], true, false) + "\n\n" +
		fg(cSub, "Press Esc to review your choices before starting.")
}

func isoInstallSteps() []string {
	return []string{"Resolve flake inputs", "Validate target config", "Partition disk", "Create filesystems", "Write configuration", "Install NixOS", "Finalize"}
}

func (m isoModel) installSteps() []string {
	steps := isoInstallSteps()
	if m.offline {
		steps[0], steps[1] = "Read bundled profile", "Verify offline system"
	}
	if m.picks["partitioning"] == "manual" {
		steps[2] = "Use selected partitions"
	}
	return steps
}

func (m isoModel) installScreen() (string, int) {
	// Keep the actions close to the output even on a tall framebuffer.
	w, h := panelWidth(m.w), min(m.h, 32)
	steps := m.installSteps()
	at := clamp(m.installAt, 0, len(steps)-1)
	status := fmt.Sprintf("Stage %d / %d", at+1, len(steps))
	heading := bold(cBrand, steps[at]) + "\n" + progressBar(at, len(steps), w)
	if m.opts.dryRun {
		status = "Preview"
		heading = bold(cBrand, "Preview configuration")
	}
	heading += "\n\n" + bold(cText, "Live output")
	location := sty().Width(w).Foreground(cSub).Render(logLocation(m.installLogPath, m.logNotice))
	// Reserve the frame, headings, and a blank line before the full log path.
	rows := max(1, h-6-lipgloss.Height(heading)-1-lipgloss.Height(location))
	log := m.installLog[max(0, len(m.installLog)-rows):]
	lines := make([]string, 0, len(log))
	for _, line := range log {
		line = ansi.Truncate(strings.ReplaceAll(line, "\t", "    "), w, "...")
		if len(line) >= 10 && line[2] == ':' && line[5] == ':' && line[8:10] == "  " {
			line = fg(cDim, line[:10]) + fg(cText, line[10:])
		} else {
			line = fg(cText, line)
		}
		lines = append(lines, line)
	}
	output := sty().Height(rows).Render(strings.Join(lines, "\n"))
	body := heading + "\n" + output + "\n\n" + location
	panel, pages := installerScreen(m.w, h, m.page, "Live ISO", status, body, m.footer(), "")
	return lipgloss.Place(m.w, m.h, lipgloss.Center, lipgloss.Center, panel), pages
}

func (m isoModel) failedBody() string {
	var b strings.Builder
	b.WriteString(bold(cRed, "Ryoku installation failed") + "\n\n")
	b.WriteString(fg(cText, fmt.Sprint(m.err)) + "\n\n")
	steps := m.installSteps()
	if m.installAt >= 0 && m.installAt < len(steps) {
		b.WriteString(fg(cSub, "Last stage: ") + fg(cText, steps[m.installAt]) + "\n")
	}
	if m.installLogPath != "" {
		b.WriteString(fg(cText, logLocation(m.installLogPath, m.logNotice)) + "\n")
	}
	b.WriteString("\n" + bold(cYell, "Do not confirm the disk again. The target may already be partitioned.") + "\n")
	b.WriteString(fg(cSub, "Leave the installer to inspect the log and recover from the live environment.") + "\n")
	if len(m.errorTail) > 0 {
		b.WriteString("\n" + bold(cText, "Last stderr output") + "\n" + strings.Join(m.errorTail, "\n"))
		return strings.TrimRight(b.String(), "\n")
	}
	if len(m.installLog) > 0 {
		b.WriteString("\n" + bold(cText, "Last output") + "\n")
		log := m.installLog
		if len(log) > 10 {
			log = log[len(log)-10:]
		}
		for _, line := range log {
			if len([]rune(line)) > 110 {
				line = string([]rune(line)[:110]) + "…"
			}
			b.WriteString(fg(cSub, line) + "\n")
		}
	}
	return strings.TrimRight(b.String(), "\n")
}

func (m isoModel) wizardBody() string {
	step := m.current()
	var body string
	switch step.key {
	case "network":
		body = m.networkBody()
	case "disk":
		body = m.diskBody()
	case "root", "boot":
		body = m.partitionBody(step.key)
	case "password":
		body = m.passwordBody()
	case "apps":
		body = appList(m.h, m.appCursor, m.appOffset, m.keep)
	case "timezone":
		body = m.timezoneBody()
	case "hostname", "username", "locale", "keyboard", "import-path", "import-host":
		body = m.textBody(step.key)
	case "review":
		body = m.reviewBody()
	case "confirm":
		body = m.confirmBody()
	default:
		body = choiceList(isoChoices(step.key), m.cursor)
	}
	content := bold(cBrand, step.title) + "\n" + fg(cSub, step.desc) + "\n\n" + body
	if m.err != nil {
		content += "\n\n" + bold(cRed, "! "+m.err.Error())
	}
	return content
}

func (m isoModel) footer() string {
	if m.installing {
		return keyHint("ctrl+c", "abort installation")
	}
	if m.done {
		return keyHint("enter", "close")
	}
	if m.failed {
		return keyHint("enter", "exit to live shell")
	}
	key := m.current().key
	switch key {
	case "root", "boot":
		return keyHint("↑↓", "move") + "   " + keyHint("enter", "select") + "   " + keyHint("r", "rescan") + "   " + keyHint("esc", "back")
	case "network":
		if m.netOnline {
			return keyHint("enter", "continue") + fg(cDim, "  ·  ") + keyHint("q", "quit")
		}
		return keyHint("↑↓", "move") + fg(cDim, "  ·  ") + keyHint("enter", "select")
	case "apps":
		return keyHint("↑↓", "move") + fg(cDim, "  ·  ") + keyHint("space", "toggle") + fg(cDim, "  ·  ") + keyHint("a/n", "all/none") + fg(cDim, "  ·  ") + keyHint("enter", "next")
	case "password":
		return keyHint("tab", "switch field") + fg(cDim, "  ·  ") + keyHint("enter", "continue") + fg(cDim, "  ·  ") + keyHint("esc", "back")
	case "timezone":
		return keyHint("type", "search") +
			fg(cDim, "  ·  ") +
			keyHint("↑↓", "browse") +
			fg(cDim, "  ·  ") +
			keyHint("enter", "select") +
			fg(cDim, "  ·  ") +
			keyHint("esc", "back")
	case "hostname", "username", "locale", "keyboard", "import-path", "import-host", "confirm":
		return keyHint("enter", "continue") + fg(cDim, "  ·  ") + keyHint("backspace", "edit") + fg(cDim, "  ·  ") + keyHint("esc", "back")
	case "review":
		return keyHint("enter", "final confirmation") + fg(cDim, "  ·  ") + keyHint("esc", "back")
	default:
		return keyHint("↑↓", "move") + fg(cDim, "  ·  ") + keyHint("enter", "select") + fg(cDim, "  ·  ") + keyHint("esc", "back")
	}
}

func (m isoModel) render() string {
	screen, _ := m.layout()
	return screen
}

func (m isoModel) layout() (string, int) {
	if m.w == 0 {
		return "", 0
	}
	if m.w < 76 || m.h < 24 {
		return lipgloss.Place(m.w, m.h, lipgloss.Center, lipgloss.Center, bold(cYell, "Terminal too small")+"\n"+fg(cSub, "Ryoku needs at least 76 × 24.")), 0
	}
	var body string
	if m.installing {
		return m.installScreen()
	} else if m.failed {
		body = m.failedBody()
	} else if m.done {
		title := "Ryoku is installed"
		if m.opts.dryRun {
			title = "Dry run complete"
		}
		body = lipgloss.JoinVertical(lipgloss.Center, logoBlock(true), "", bold(cGreen, checkGlyph()+"  "+title), "", fg(cSub, logLocation(m.installLogPath, m.logNotice)))
	} else {
		body = m.wizardBody()
	}
	rail := ""
	status := "Installation"
	if !m.failed && !m.done {
		section := 0
		switch m.current().key {
		case "username", "hostname", "password", "timezone":
			section = 1
		case "kernel", "compositor", "browser", "shell", "apps":
			section = 2
		case "configuration", "import-path", "import-host":
			section = 3
		case "review", "confirm":
			section = 4
		}
		rail = sectionRail([]string{"Network & storage", "Account & region", "Desktop & software", "Configuration", "Review & install"}, section)
		var current, total int
		if m.offline {
			offlineSection := 0
			switch m.current().key {
			case "username", "hostname", "password":
				offlineSection = 1
			case "compositor":
				offlineSection = 2
			case "review", "confirm":
				offlineSection = 3
			}
			rail = sectionRail([]string{"Disk", "Account", "Desktop", "Review & install"}, offlineSection)
		}
		for i, step := range m.flow {
			if (step.key == "import-path" || step.key == "import-host") && m.picks["configuration"] != "import" {
				continue
			}
			if (step.key == "root" || step.key == "boot") && m.picks["partitioning"] != "manual" {
				continue
			}
			if (step.key == "disk" || step.key == "partitioning") && m.opts.dryRun && m.syntheticDisk {
				continue
			}
			total++
			if i <= m.idx {
				current++
			}
		}
		status = fmt.Sprintf("Step %d / %d", current, total)
	}
	if m.offline {
		status = "Offline   " + status
	}
	if m.opts.dryRun {
		status = "Preview   " + status
	}
	return installerScreen(m.w, m.h, m.page, "Live ISO", status, body, m.footer(), rail)
}

func (m isoModel) View() tea.View { return installerView(m.render()) }
