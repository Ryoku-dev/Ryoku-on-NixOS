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
)

// Match the backend minimum checked before partitioning.
const minISODiskGiB = 40
const minISODiskBytes = int64(minISODiskGiB * 1024 * 1024 * 1024)
const dryRunDiskPath = "/dev/vda"

type isoStep struct {
	key   string
	short string // name in the step rail
	title string
	desc  string
}

var (
	timezoneStep  = isoStep{"timezone", "timezone", "Timezone", "Type to search for your city or region."}
	diskStep      = isoStep{"disk", "disk", "Target disk", "Choose the disk Ryoku goes on. Nothing is written yet."}
	storageStep   = isoStep{"partitioning", "storage", "Where should Ryoku go?", ""}
	rootStep      = isoStep{"root", "root", "Partition for Ryoku", ""}
	bootStep      = isoStep{"boot", "boot", "Boot partition", ""}
	hostnameStep  = isoStep{"hostname", "hostname", "Computer name", "The name of this PC on your network."}
	usernameStep  = isoStep{"username", "account", "Your account", "Your login name. This account is the administrator."}
	passwordStep  = isoStep{"password", "password", "Password", "Used to log in and for administrator tasks."}
	reviewStep    = isoStep{"review", "review", "Review", ""}
	confirmStep   = isoStep{"confirm", "confirm", "Last check", ""}
	desktopStep   = isoStep{"compositor", "desktop", "Window manager", "How windows are arranged. You can switch later in Ryoku."}
	desktopNoStep = isoStep{"compositor", "desktop", "Window manager", "How windows are arranged. All three are on this USB."}
)

// The same order as the Arch installer. A step that does not apply is skipped
// by stepActive.
var isoFlow = []isoStep{
	{"keyboard", "keyboard", "Keyboard layout", "Type to search. It applies here and on the installed system."},
	{"locale", "locale", "Language and formats", "Type to search. en_US.UTF-8 is a safe choice."},
	timezoneStep,
	{"network", "network", "Network", "Ryoku downloads what it needs from the NixOS cache."},
	{"kernel", "kernel", "Kernel", "You can change it later in /etc/nixos."},
	desktopStep,
	{"browser", "browser", "Web browser", "You can add others later."},
	{"shell", "shell", "Terminal shell", "What runs when you open a terminal."},
	{"apps", "apps", "Apps & tools", "Space keeps or removes an app."},
	{"configuration", "config", "Configuration", "Most people want Ryoku's own configuration."},
	{"import-path", "flake", "Your NixOS flake", "The folder that contains flake.nix."},
	{"import-host", "host", "Host in your flake", "Leave this empty if the flake has only one host."},
	diskStep, storageStep, rootStep, bootStep,
	{"filesystem", "filesystem", "Filesystem", "How files are stored on the Ryoku partition."},
	hostnameStep, usernameStep, passwordStep, reviewStep, confirmStep,
}

var offlineFlow = []isoStep{
	timezoneStep,
	{"kernel", "kernel", "Kernel", "Both are on this USB."},
	desktopNoStep,
	diskStep, storageStep, rootStep, bootStep,
	hostnameStep, usernameStep, passwordStep, reviewStep, confirmStep,
}

type isoDisk struct {
	Path  string
	Model string
	Size  int64
	Inv   partitionInventory
	Err   error // why the backend refuses this disk
}

type isoModel struct {
	clock
	w, h, page int
	opts       options
	offline    bool
	flow       []isoStep
	welcome    bool
	social     bool

	idx    int
	cursor int

	picks map[string]string
	keep  map[string]bool

	inventory     partitionInventory
	region        freeRegion
	editorErr     error
	disks         []isoDisk
	diskLoading   bool
	syntheticDisk bool
	netChecked    bool
	netOnline     bool
	busy          bool
	err           error

	text          map[string]string
	passwordField int
	passwordHash  string
	keyboardErr   error

	lists    map[string][]choice // keyboard, locale and timezone
	listErrs map[string]error
	query    string

	yes            bool
	installing     bool
	installAt      int
	started        time.Time
	total, built   int
	shown          float64
	notes          []string
	installLog     []string
	installLogPath string
	logNotice      string
	errorTail      []string
	istream        *isoInstallStream
	done           bool
	failed         bool
	after          string // reboot or poweroff, once the wizard has closed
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
type isoListsMsg struct {
	lists map[string][]choice
	errs  map[string]error
}
type isoKeyboardMsg struct{ err error }
type isoInstallLineMsg string
type isoInstallStepMsg int
type isoInstallTotalMsg int
type isoInstallNoteMsg string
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
		clock:       clock{intro: 1},
		opts:        opts,
		flow:        isoFlow,
		welcome:     true,
		diskLoading: true,
		picks: map[string]string{
			"filesystem":    "ext4",
			"kernel":        "default",
			"compositor":    "niri",
			"browser":       "chromium",
			"shell":         "fish",
			"configuration": "ryoku",
		},
		keep: keep,
		text: map[string]string{
			"username": "user",
			"hostname": "ryoku",
			"timezone": "UTC",
			"locale":   "en_US.UTF-8",
			"keyboard": "us",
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
	cmds := []tea.Cmd{tick(), isoLoadDisksCmd(), isoLoadListsCmd()}
	if !m.offline {
		cmds = append(cmds, isoCheckNetworkCmd())
	}
	return tea.Batch(cmds...)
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

func isoLoadListsCmd() tea.Cmd {
	return func() tea.Msg {
		msg := isoListsMsg{map[string][]choice{}, map[string]error{}}
		zones, err := loadTimezones(os.Getenv("RYOKU_ZONEINFO_DIR"))
		msg.errs["timezone"] = err
		for _, zone := range zones {
			msg.lists["timezone"] = append(msg.lists["timezone"], choice{zone, zone, ""})
		}
		msg.lists["keyboard"], msg.errs["keyboard"] = loadKeyboards(os.Getenv("RYOKU_XKB_RULES"))
		msg.lists["locale"], msg.errs["locale"] = loadLocales(os.Getenv("RYOKU_LOCALES"))
		return msg
	}
}

// Type the password on the layout that the login screen will use.
func isoApplyKeyboardCmd(layout string) tea.Cmd {
	if os.Getenv("TERM") != "linux" {
		return nil
	}
	return func() tea.Msg {
		keymap, err := exec.Command("ckbcomp", "-layout", layout).Output()
		if err != nil {
			return isoKeyboardMsg{err}
		}
		loadkeys, err := exec.LookPath("loadkeys")
		if err != nil {
			return isoKeyboardMsg{err}
		}
		cmd := exec.Command("/run/wrappers/bin/sudo", "-n", loadkeys, "-q", "-u")
		cmd.Stdin = bytes.NewReader(keymap)
		err = cmd.Run()
		return isoKeyboardMsg{err}
	}
}

func isoConfigureNetworkCmd() tea.Cmd {
	cmd := exec.Command("nmtui-connect")
	cmd.Stdout = os.Stdout // the terminal itself, not consoleOutput
	return tea.ExecProcess(cmd, func(err error) tea.Msg {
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
		for i := range disks {
			disks[i].Inv, disks[i].Err = scanDisk(disks[i].Path)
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
			m.enter(i)
			return
		}
	}
}

// enter opens a step with its cursor on the current choice.
func (m *isoModel) enter(i int) {
	m.idx, m.welcome, m.page, m.query, m.cursor = i, false, 0, "", 0
	key := m.current().key
	switch key {
	case "review":
		m.yes = false
	case "confirm":
		m.text["typed"] = ""
	case "disk":
		for i, disk := range m.disks {
			if disk.Path == m.picks["disk"] {
				m.cursor = i
			}
		}
	case "partitioning":
		m.cursor = -1
		items, off := m.storageChoices()
		for i, item := range items {
			mode, region := m.storageMode(item.key)
			chosen := mode == m.picks["partitioning"] && region == m.region
			// Erasing a disk that holds something is never the default.
			safe := off[item.key] == "" && (item.key != "wipe" || !m.inventory.populated())
			if chosen || (m.cursor < 0 && safe) {
				m.cursor = i
			}
		}
		m.cursor = max(0, m.cursor)
	case "root", "boot":
		items, off := m.partitionChoices(key)
		m.cursor = -1
		for i, item := range items {
			if item.key == m.picks[key] || (m.cursor < 0 && off[item.key] == "") {
				m.cursor = i
			}
		}
		m.cursor = max(0, m.cursor)
	default:
		for i, item := range append(m.lists[key], isoChoices(key, m.offline)...) {
			if item.key == m.picks[key] || item.key == m.text[key] && m.text[key] != "" {
				m.cursor = i
				break
			}
		}
	}
}

func (m isoModel) stepActive(key string) bool {
	switch key {
	case "disk", "partitioning":
		return !(m.opts.dryRun && m.syntheticDisk)
	case "root", "boot":
		return m.picks["partitioning"] == "manual"
	case "import-path", "import-host":
		return m.picks["configuration"] == "import"
	case "confirm":
		return m.needsTyping()
	}
	return true
}

func (m *isoModel) move(step int) bool {
	for i := m.idx + step; i >= 0 && i < len(m.flow); i += step {
		if m.stepActive(m.flow[i].key) {
			m.enter(i)
			return true
		}
	}
	return false
}

func (m *isoModel) next() { m.move(1) }

func (m *isoModel) back() {
	if !m.move(-1) {
		m.welcome = true
	}
}

func isoChoices(key string, offline bool) []choice {
	switch key {
	case "filesystem":
		return []choice{{"ext4", "ext4", "simple and proven"}, {"btrfs", "Btrfs", "checksums, can take snapshots"}}
	case "kernel":
		kernels := []choice{
			{"default", "NixOS default", "long-term support"},
			{"latest", "Latest", "newest hardware support"},
			{"zen", "Zen", "tuned for desktops and games"},
		}
		if offline {
			return kernels[1:]
		}
		return kernels
	case "compositor":
		return compositorChoices
	case "browser":
		return []choice{{"chromium", "Chromium", "Ryoku's default on NixOS"}, {"firefox", "Firefox", "Mozilla's browser"}}
	case "shell":
		return []choice{{"fish", "Fish", "Ryoku's default"}, {"zsh", "Zsh", "your .zshrc stays yours"}}
	case "configuration":
		return []choice{
			{"ryoku", "Ryoku's configuration", "recommended"},
			{"import", "Import my NixOS flake", "advanced, only adds the Ryoku input"},
		}
	}
	return nil
}

var (
	hostnameRE = regexp.MustCompile(`^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$|^[A-Za-z0-9]$`)
	usernameRE = regexp.MustCompile(`^[a-z_][a-z0-9_-]{0,31}$`)
	timezoneRE = regexp.MustCompile(`^[A-Za-z0-9_+.-]+(?:/[A-Za-z0-9_+.-]+)*$`)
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

func (m isoModel) selectedApps() []string {
	var out []string
	for _, app := range optionalApps() {
		if m.keep[app.ID] {
			out = append(out, app.ID)
		}
	}
	return out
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
	switch m.picks["partitioning"] {
	case "manual":
		args = append(args, "--partitioning", "manual", "--root-partition", m.picks["root"], "--boot-partition", m.picks["boot"], "--boot-action", m.picks["boot-action"], "--partition-snapshot", m.inventory.Snapshot, "--confirm-root", m.picks["root"])
	case "alongside":
		args = append(args, "--partitioning", "alongside", "--free-start", strconv.FormatInt(m.region.Start, 10),
			"--free-size", strconv.FormatInt(m.region.Size, 10), "--partition-snapshot", m.inventory.Snapshot)
	default:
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
	m.installing, m.failed, m.err = true, false, nil
	m.installAt, m.total, m.built, m.shown = 0, 0, 0, 0
	m.installLog, m.errorTail, m.notes, m.started = nil, nil, nil, time.Now()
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
		if count, ok := strings.CutPrefix(line, "@@RYOKU_TOTAL "); ok {
			total, _ := strconv.Atoi(strings.TrimSpace(count))
			send(isoInstallTotalMsg(total))
			return
		}
		if text, ok := strings.CutPrefix(line, "@@RYOKU_NOTE "); ok {
			send(isoInstallNoteMsg(isoSanitizeLine(text)))
			return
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
	case tickMsg:
		m.step()
		m.shown += (m.progress() - m.shown) * 0.2
		return m, tick()
	case isoNetworkMsg:
		m.netChecked, m.netOnline, m.busy = true, msg.online, false
		m.err = nil
	case isoNetworkConfiguredMsg:
		m.busy = true
		return m, isoCheckNetworkCmd()
	case isoKeyboardMsg:
		m.keyboardErr = msg.err
	case editorDoneMsg:
		m.gotoKey("root")
		m.editorErr = msg.err
		cmd := m.scanPartitions()
		return m, cmd
	case partitionsMsg:
		m.busy = false
		m.err = msg.err
		m.setInventory(msg.inventory)
		for i := range m.disks {
			if m.disks[i].Path == m.picks["disk"] {
				m.disks[i].Inv = msg.inventory
			}
		}
		if m.err == nil && m.editorErr != nil {
			m.err = fmt.Errorf("cfdisk failed: %v", m.editorErr)
		}
		m.editorErr = nil
		m.enter(m.idx)
	case isoDisksMsg:
		m.diskLoading = false
		m.err = msg.err
		m.disks = msg.disks
		m.syntheticDisk = m.opts.dryRun && len(m.disks) == 0
		if m.syntheticDisk {
			m.err = nil
			m.picks["disk"], m.picks["partitioning"] = dryRunDiskPath, "wipe"
			if m.current().key == "disk" {
				m.next()
			}
		}
	case isoPasswordHashMsg:
		m.busy = false
		if msg.err != nil {
			m.err = msg.err
			return m, nil
		}
		m.passwordHash = msg.hash
		m.text["password"], m.text["repeat"] = "", ""
		m.passwordField = 0
		m.err = nil
		m.next()
	case isoListsMsg:
		m.lists, m.listErrs = msg.lists, msg.errs
		if m.lists[m.current().key] != nil && m.query == "" {
			welcome := m.welcome
			m.enter(m.idx)
			m.welcome = welcome
		}
	case isoInstallLineMsg:
		line := string(msg)
		if m.installAt == 5 && (strings.Contains(line, "copying path '") || strings.Contains(line, "building '/nix/store/")) {
			m.built++
		}
		m.installLog = append(m.installLog, line)
		if len(m.installLog) > 300 {
			m.installLog = m.installLog[len(m.installLog)-300:]
		}
		return m, m.istream.wait()
	case isoInstallStepMsg:
		m.installAt = int(msg)
		return m, m.istream.wait()
	case isoInstallTotalMsg:
		m.total = int(msg)
		return m, m.istream.wait()
	case isoInstallNoteMsg:
		m.notes = append(m.notes, string(msg))
		return m, m.istream.wait()
	case isoInstallDoneMsg:
		m.installing = false
		m.page, m.cursor = 0, 0
		m.err = msg.err
		m.failed, m.done = msg.err != nil, msg.err == nil
		m.logNotice = msg.notice
		m.errorTail = msg.errorTail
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

// typing reports the steps where letters are text and not shortcuts.
func (m isoModel) typing() bool {
	switch m.current().key {
	case "keyboard", "locale", "timezone", "password", "hostname", "username", "import-path", "import-host", "confirm":
		return !m.welcome
	}
	return false
}

func (m isoModel) onKey(k string) (tea.Model, tea.Cmd) {
	if m.intro < 1 {
		m.intro = 1
		return m, nil
	}
	if k == "pgup" || k == "pgdown" {
		_, last := m.layout()
		if k == "pgup" {
			last = m.page - 1
		} else {
			last = min(last, m.page+1)
		}
		m.page = max(0, last)
		return m, nil
	}
	if k == "ctrl+c" {
		if m.installing {
			m.istream.kill()
		}
		return m, tea.Quit
	}
	if m.installing || m.busy {
		return m, nil
	}
	if m.done || m.failed {
		return m.endKey(k)
	}
	if k == "q" && !m.typing() {
		return m, tea.Quit
	}
	if m.welcome {
		switch {
		case k == "s" || m.social && k == "esc":
			m.social = !m.social
		case k == "enter" && !m.social:
			first := -1
			for i, step := range m.flow {
				if first < 0 && m.stepActive(step.key) {
					first = i
				}
			}
			m.enter(first)
		}
		return m, nil
	}
	m.page = 0
	key := m.current().key
	if k == "esc" {
		m.err = nil
		if m.query != "" {
			m.query, m.cursor = "", 0
			return m, nil
		}
		m.back()
		return m, nil
	}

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
		cursor, picked := pickKey(k, networkChoices, m.cursor, nil)
		m.cursor = cursor
		if picked {
			m.busy = networkChoices[cursor].key != "quit"
			switch networkChoices[cursor].key {
			case "setup":
				return m, isoConfigureNetworkCmd()
			case "retry":
				return m, isoCheckNetworkCmd()
			default:
				return m, tea.Quit
			}
		}
		return m, nil
	case "keyboard", "locale", "timezone":
		return m.listKey(key, k)
	case "disk":
		if k == "r" {
			m.diskLoading = true
			return m, isoLoadDisksCmd()
		}
		items, off := m.diskChoices()
		cursor, picked := pickKey(k, items, m.cursor, off)
		m.cursor = cursor
		if picked {
			disk := m.disks[cursor]
			if m.picks["disk"] != disk.Path || m.inventory.Snapshot != disk.Inv.Snapshot {
				delete(m.picks, "partitioning")
				m.picks["disk"] = disk.Path
				m.setInventory(disk.Inv)
			}
			m.next()
		}
		return m, nil
	case "partitioning":
		if k == "r" {
			cmd := m.scanPartitions()
			return m, cmd
		}
		items, off := m.storageChoices()
		cursor, picked := pickKey(k, items, m.cursor, off)
		m.cursor = cursor
		if picked {
			m.err = nil
			m.picks["partitioning"], m.region = m.storageMode(items[cursor].key)
			m.next()
		}
		return m, nil
	case "root", "boot":
		return m.partitionKey(k)
	case "apps":
		apps := optionalApps()
		switch k {
		case "up", "k":
			m.cursor = max(0, m.cursor-1)
		case "down", "j":
			m.cursor = min(len(apps)-1, m.cursor+1)
		case "space", " ":
			m.keep[apps[m.cursor].ID] = !m.keep[apps[m.cursor].ID]
		case "a", "n":
			for _, app := range apps {
				m.keep[app.ID] = k == "a"
			}
		case "enter", "tab":
			m.next()
		}
		return m, nil
	case "password":
		switch k {
		case "tab", "up", "down":
			m.passwordField = 1 - m.passwordField
			return m, nil
		case "enter":
			if m.text["password"] == "" {
				m.passwordField = 0
				m.err = fmt.Errorf("choose a password")
				return m, nil
			}
			if m.passwordField == 0 {
				m.passwordField, m.err = 1, nil
				return m, nil
			}
			if m.text["password"] != m.text["repeat"] {
				m.err = fmt.Errorf("the two passwords are different")
				return m, nil
			}
			m.busy = true
			m.err = nil
			return m, isoHashPasswordCmd(m.text["password"])
		}
		field := "password"
		if m.passwordField == 1 {
			field = "repeat"
		}
		m.text[field] = appendInput(m.text[field], k)
		return m, nil
	case "hostname", "username", "import-path", "import-host":
		if k == "enter" || k == "tab" {
			if m.err = m.validateTextStep(key); m.err == nil {
				m.next()
			}
			return m, nil
		}
		m.err = nil
		m.text[key] = appendInput(m.text[key], k)
		return m, nil
	case "review":
		switch k {
		case "left", "right", "h", "l", "tab":
			m.yes = !m.yes
		case "y":
			m.yes = true
		case "n":
			m.yes = false
		case "up", "k":
			m.page = max(0, m.page-1)
		case "enter":
			if !m.yes {
				m.back()
				return m, nil
			}
			if m.needsTyping() {
				m.next()
				return m, nil
			}
			cmd := m.startInstall()
			return m, cmd
		}
		return m, nil
	case "confirm":
		if k == "enter" {
			if target := m.confirmationTarget(); target == "" || m.text["typed"] != target {
				m.err = fmt.Errorf("type %s exactly", target)
				return m, nil
			}
			cmd := m.startInstall()
			return m, cmd
		}
		m.err = nil
		m.text["typed"] = appendInput(m.text["typed"], k)
		return m, nil
	}

	items := isoChoices(key, m.offline)
	cursor, picked := pickKey(k, items, m.cursor, nil)
	m.cursor = cursor
	if picked {
		m.picks[key] = items[cursor].key
		m.next()
	}
	return m, nil
}

var endChoices = []choice{
	{"reboot", "Restart now", "recommended"},
	{"poweroff", "Power off", ""},
	{"shell", "Exit to a shell", "look around first"},
}

// untouched is true when the install stopped before its first disk write.
func (m isoModel) untouched() bool { return m.installAt < 2 }

func (m isoModel) endKey(k string) (tea.Model, tea.Cmd) {
	if m.failed && m.untouched() && k == "r" {
		m.failed, m.err = false, nil
		m.gotoKey("review")
		return m, nil
	}
	if k == "q" || k == "esc" {
		return m, tea.Quit
	}
	if m.failed || m.opts.dryRun {
		if k == "enter" {
			return m, tea.Quit
		}
		return m, nil
	}
	cursor, picked := pickKey(k, endChoices, m.cursor, nil)
	m.cursor = cursor
	if picked {
		m.after = endChoices[cursor].key
		return m, tea.Quit
	}
	return m, nil
}

func (m isoModel) listItems(key string) []choice { return filterChoices(m.lists[key], m.query) }

func (m isoModel) listKey(key, k string) (tea.Model, tea.Cmd) {
	items := m.listItems(key)
	switch k {
	case "up":
		m.cursor = max(0, m.cursor-1)
	case "down":
		m.cursor = min(max(0, len(items)-1), m.cursor+1)
	case "enter", "tab":
		// With no list to pick from, keep the default and go on.
		if len(m.lists[key]) > 0 {
			if len(items) == 0 {
				m.err = fmt.Errorf("nothing matches %q", m.query)
				return m, nil
			}
			m.text[key] = items[clamp(m.cursor, 0, len(items)-1)].key
		}
		m.err = nil
		m.next()
		if key == "keyboard" {
			return m, isoApplyKeyboardCmd(m.text[key])
		}
	default:
		if query := appendInput(m.query, k); query != m.query {
			m.query, m.cursor, m.err = query, 0, nil
		}
	}
	return m, nil
}

func humanBytes(n int64) string {
	size, unit := float64(n)/(1<<20), "MiB"
	if size >= 1024 {
		size, unit = size/1024, "GiB"
	}
	if size >= 1024 {
		size, unit = size/1024, "TiB"
	}
	if size >= 10 || size == float64(int64(size)) {
		return fmt.Sprintf("%.0f %s", size, unit)
	}
	return fmt.Sprintf("%.1f %s", size, unit)
}

var networkChoices = []choice{
	{"setup", "Connect to Wi-Fi", "opens the network menu"},
	{"retry", "Try again", "for a cable you just plugged in"},
	{"quit", "Quit the installer", ""},
}

func (m isoModel) networkBody(w int) string {
	if !m.netChecked || m.busy {
		return fg(cBrand, m.spin()) + fg(cSub, "  Checking the connection. This can take 30 seconds.")
	}
	if m.netOnline {
		return bold(cGreen, gCheck+"  Connected") + "\n\n" + fg(cSub, "Press Enter to continue.")
	}
	return bold(cYell, gWarn+" The NixOS cache cannot be reached.") + "\n\n" +
		pickList(networkChoices, m.cursor, 3, w, nil)
}

func (m isoModel) diskChoices() ([]choice, map[string]string) {
	var items []choice
	off := map[string]string{}
	for _, disk := range m.disks {
		name := strings.TrimPrefix(disk.Path, "/dev/")
		if disk.Model != "" {
			name += "  " + disk.Model
		}
		holds, _, _ := strings.Cut(disk.Inv.summary(), " · ")
		detail := humanBytes(disk.Size) + " · " + holds
		if disk.Err != nil {
			detail = humanBytes(disk.Size) + " · not available"
			off[disk.Path] = disk.Err.Error()
		}
		items = append(items, choice{disk.Path, name, detail})
	}
	return items, off
}

func (m isoModel) diskBody(w int) string {
	if m.diskLoading {
		return fg(cBrand, m.spin()) + fg(cSub, "  Looking at your disks")
	}
	if len(m.disks) == 0 {
		return bold(cYell, gWarn+" No disk can be used.") + "\n\n" +
			wrap(cSub, fmt.Sprintf("Ryoku needs %d GiB. The USB you started from is hidden. If your disk is missing, look for a RAID, RST or VMD setting in the firmware and switch it to AHCI.", minISODiskGiB), w)
	}
	items, off := m.diskChoices()
	cursor := clamp(m.cursor, 0, len(items)-1)
	body := pickList(items, cursor, 6, w, off)
	if disk := m.disks[cursor]; disk.Inv.known() && disk.Inv.populated() {
		preview := m
		preview.inventory = disk.Inv
		body += "\n\n" + fg(cSub, "On this disk now: "+disk.Inv.summary()) + "\n" + preview.diskMap("", freeRegion{}, w)
	}
	return body
}

func (m isoModel) passwordPin() string {
	line := func(label, field string, active bool) string {
		name := fg(cSub, padTo(label, 10))
		if !active {
			return name + fg(cSub, "  "+strings.Repeat(gHide, len([]rune(m.text[field]))))
		}
		return name + inputBox(m.text[field], "", true)
	}
	return line("Password", "password", m.passwordField == 0) + "\n" + line("Repeat", "repeat", m.passwordField == 1)
}

func (m isoModel) listBody(key string, w int) string {
	if err := m.listErrs[key]; err != nil {
		return wrap(cYell, "The list could not be loaded: "+err.Error(), w) + "\n\n" + row("Default", m.text[key], w)
	}
	if len(m.lists[key]) == 0 {
		return fg(cSub, "Loading"+gMore)
	}
	return inputBox(m.query, "type to search", false) + "\n\n" +
		pickList(m.listItems(key), m.cursor, listRows(m.h)-1, w, nil)
}

func label(choices []choice, key string) string {
	for _, c := range choices {
		if c.key == key {
			return c.label
		}
	}
	return key
}

func (m isoModel) reviewBody(w int) string {
	pick := func(key string) string { return label(isoChoices(key, m.offline), m.picks[key]) }
	disk := m.picks["disk"]
	for _, d := range m.disks {
		if d.Path == disk && d.Model != "" {
			disk += " · " + d.Model
		}
	}
	lines := []string{m.storageNotice(w), ""}
	if m.inventory.known() && m.inventory.populated() {
		lines = append(lines, m.diskMap(m.picks["partitioning"], m.region, w), "")
	}
	lines = append(lines,
		row("Disk", disk, w),
		row("Filesystem", m.picks["filesystem"], w),
		row("Computer", strings.TrimSpace(m.text["hostname"]), w),
		row("Account", strings.TrimSpace(m.text["username"]), w),
		row("Timezone", m.text["timezone"], w),
		row("Language", m.text["locale"], w),
		row("Keyboard", m.text["keyboard"], w),
		row("Kernel", pick("kernel"), w),
		row("Desktop", pick("compositor"), w),
		row("Browser", pick("browser"), w),
		row("Shell", pick("shell"), w),
	)
	if m.offline {
		lines = append(lines, "", wrap(cSub, "Offline installs start in English with a US keyboard. Change both in /etc/nixos/install-values.nix, then run rebuild once online.", w))
	} else {
		lines = append(lines, row("Apps", fmt.Sprintf("%d of %d optional", len(m.selectedApps()), len(optionalApps())), w))
	}
	if m.picks["configuration"] == "import" {
		host := strings.TrimSpace(m.text["import-host"])
		if host == "" {
			host = "the only one"
		}
		lines = append(lines, row("Flake", strings.TrimSpace(m.text["import-path"]), w), row("Host", host, w), "",
			wrap(cYell, "Your flake decides users, kernel and desktop. Ryoku only adds its input and replaces hardware-configuration.nix. The account, kernel and app choices above are not used.", w))
	}
	return strings.Join(lines, "\n")
}

func (m isoModel) confirmBody(w int) string {
	body := m.storageNotice(w) + "\n\n"
	if m.inventory.known() {
		body += m.diskMap(m.picks["partitioning"], m.region, w) + "\n\n"
	}
	return body + fg(cText, "This cannot be undone. To start, type ") + bold(cYell, m.confirmationTarget())
}

func isoInstallSteps() []string {
	return []string{"Look up packages", "Check the configuration", "Prepare the disk", "Create filesystems", "Write the configuration", "Install Ryoku", "Finish up"}
}

func (m isoModel) installSteps() []string {
	steps := isoInstallSteps()
	if m.offline {
		steps[0], steps[1] = "Read the USB", "Check the files on the USB"
	}
	return steps
}

// progress follows the stages. Installing is most of the time, so that stage
// counts the packages the plan announced.
func (m isoModel) progress() float64 {
	starts := []float64{0, 0.04, 0.12, 0.14, 0.16, 0.18, 0.97, 1}
	at := clamp(m.installAt, 0, len(starts)-2)
	part := 0.0
	if at == 5 && m.total > 0 {
		part = min(1, float64(m.built)/float64(m.total))
	}
	return starts[at] + (starts[at+1]-starts[at])*part
}

func (m isoModel) installScreen() (string, int) {
	w := innerWidth(m.w, false, true)
	steps := m.installSteps()
	at := clamp(m.installAt, 0, len(steps)-1)
	title := "Installing Ryoku"
	if m.opts.dryRun {
		title = "Dry run. Nothing is written"
	}
	body := bar(m.shown, clamp(w-16, 20, 70)) + fg(cSub, fmt.Sprintf(" %3.0f%%", m.shown*100))
	if !m.started.IsZero() {
		elapsed := time.Since(m.started).Round(time.Second)
		body += fg(cDim, fmt.Sprintf("  %d:%02d", int(elapsed.Minutes()), int(elapsed.Seconds())%60))
	}
	body += "\n"
	if m.h >= 30 {
		body += "\n"
	}
	for i, name := range steps {
		if m.h < 24 && i != at {
			continue // only room for the current step
		}
		switch {
		case i < at:
			body += fg(cGreen, gCheck+" ") + fg(cSub, name) + "\n"
		case i == at:
			body += fg(cBrand, m.spin()+" ") + fg(cText, name)
			if i == 5 && m.total > 0 {
				body += fg(cDim, fmt.Sprintf("  %d of %d packages", min(m.built, m.total), m.total))
			}
			body += "\n"
		default:
			body += fg(cDim, gPend+" "+name) + "\n"
		}
	}
	body += fg(cDim, strings.Repeat(border().Top, w)) + "\n"
	rows := clamp(m.h-24, 4, 16)
	if m.h < 30 {
		rows = clamp(m.h-19, 3, 8)
	}
	tail := m.installLog[max(0, len(m.installLog)-rows):]
	for i := range rows {
		if i < len(tail) {
			body += fg(cDim, truncW(strings.ReplaceAll(tail[i], "\t", "    "), w))
		}
		body += "\n"
	}
	pin := ""
	if m.installLogPath != "" {
		pin = fg(cDim, truncW("log  "+m.installLogPath, w))
	}
	return screen{w: m.w, h: m.h, phase: m.phase(), tag: m.tag(), title: title, body: strings.TrimSuffix(body, "\n"), pin: pin,
		wide: true, edge: cBrand, foot: keyHint("ctrl+c", "stop the installation")}.render()
}

func (m isoModel) failedScreen() (string, int) {
	w := clamp(m.w-10, 40, 90)
	steps := m.installSteps()
	advice := "The disk was already being changed. Save the log before you try again. Restart the PC to run the installer from the beginning."
	foot := keys(keyHint("enter", "exit to a shell"))
	if m.untouched() {
		advice = "Nothing was written to your disk."
		foot = keys(keyHint("r", "back to review"), keyHint("enter", "exit to a shell"))
	} else if m.picks["partitioning"] == "alongside" {
		advice = "Ryoku only used the free space. Your other partitions were not formatted. To retry, start the installer again and choose the new Ryoku partitions yourself."
	}
	reason := fmt.Sprint(m.err)
	if len(m.errorTail) > 0 {
		if _, message, ok := strings.Cut(m.errorTail[len(m.errorTail)-1], "ryoku-install: "); ok {
			reason = message
		}
	}
	card := bold(cRed, gBad+"  Installation failed") + "\n\n" +
		row("Step", steps[clamp(m.installAt, 0, len(steps)-1)], w) + "\n" +
		wrap(cText, reason, w) + "\n\n" +
		wrap(cSub, logLocation(m.installLogPath, m.logNotice), w) + "\n\n" +
		wrap(cYell, advice, w)
	tail := m.errorTail
	if len(tail) == 0 {
		tail = m.installLog
	}
	if tail = tail[max(0, len(tail)-6):]; len(tail) > 0 {
		card += "\n"
		for _, line := range tail {
			card += "\n" + wrap(cDim, line, w)
		}
	}
	block := sty().Border(border()).BorderForeground(cRed).Padding(1, 3).Render(card)
	if code := qrCode(supportURL); m.h-lipgloss.Height(block) > lipgloss.Height(code)+12 {
		block = lipgloss.JoinVertical(lipgloss.Center, block, "", code)
	}
	block = lipgloss.JoinVertical(lipgloss.Center, block, "", fg(cSub, "Help: "+supportURL))
	return screen{w: m.w, h: m.h, page: m.page, phase: m.phase(), tag: m.tag(), body: block, plain: true, foot: foot}.render()
}

func (m isoModel) doneScreen() (string, int) {
	w := clamp(m.w-10, 40, 64)
	if m.opts.dryRun {
		card := bold(cGreen, gCheck+"  Dry run complete") + "\n\n" + fg(cText, "Nothing was installed.") + "\n\n" +
			wrap(cSub, logLocation(m.installLogPath, m.logNotice), w)
		return screen{w: m.w, h: m.h, phase: m.phase(), tag: m.tag(), plain: true, foot: keyHint("enter", "exit"),
			body: sty().Border(borderDouble()).BorderForeground(cGreen).Padding(1, 3).Render(card)}.render()
	}
	card := bold(cGreen, gCheck+"  Ryoku is installed") + "\n\n" +
		fg(cText, strings.TrimSpace(m.text["hostname"])+" · "+strings.TrimSpace(m.text["username"])+" · "+label(compositorChoices, m.picks["compositor"])) + "\n\n" +
		wrap(cSub, "Remove the USB when the PC restarts. Your configuration lives in /etc/nixos.", w)
	for _, note := range m.notes {
		card += "\n\n" + wrap(cYell, note, w)
	}
	block := lipgloss.JoinVertical(lipgloss.Center,
		sty().Border(borderDouble()).BorderForeground(cGreen).Padding(1, 3).Render(card), "",
		sty().Width(44).Render(pickList(endChoices, m.cursor, 3, 44, nil)))
	return screen{w: m.w, h: m.h, page: m.page, phase: m.phase(), tag: m.tag(), body: block, plain: true,
		foot: keys(keyHint(gMove, "choose"), keyHint("enter", "confirm"))}.render()
}

func (m isoModel) wizardBody(w int) (body, pin string) {
	step := m.current()
	if step.desc != "" {
		body = wrap(cSub, step.desc, w) + "\n\n"
	}
	switch step.key {
	case "network":
		body += m.networkBody(w)
	case "disk":
		body += m.diskBody(w)
	case "partitioning":
		body += m.storageBody(w)
	case "root", "boot":
		body += m.partitionBody(step.key, w)
	case "keyboard", "locale", "timezone":
		body += m.listBody(step.key, w)
	case "apps":
		body += appList(m.h, w, m.cursor, m.keep)
	case "password":
		pin = m.passwordPin()
		if m.keyboardErr != nil {
			body += wrap(cYell, gWarn+" This console could not switch to your layout. Its keys are still US, so choose a password that types the same on both.", w)
		}
	case "hostname", "username", "import-path", "import-host":
		pin = inputBox(m.text[step.key], "", false)
	case "review":
		body += m.reviewBody(w)
		pin = fg(cText, "Install with these choices?") + "\n" + yesNo(m.yes)
	case "confirm":
		body += m.confirmBody(w)
		pin = inputBox(m.text["typed"], m.confirmationTarget(), false)
	default:
		body += pickList(isoChoices(step.key, m.offline), m.cursor, 9, w, nil)
	}
	if m.err != nil {
		pin = strings.TrimPrefix(pin+"\n"+wrap(cRed, gWarn+" "+m.err.Error(), w), "\n")
	}
	return strings.TrimRight(body, "\n"), pin
}

func (m isoModel) footer() string {
	move, enter, back := keyHint(gMove, "move"), keyHint("enter", "select"), keyHint("esc", "back")
	switch m.current().key {
	case "root", "boot":
		return keys(move, enter, keyHint("e", "edit in cfdisk"), keyHint("r", "rescan"), back)
	case "disk", "partitioning":
		return keys(move, enter, keyHint("r", "rescan"), back)
	case "network":
		if m.netOnline {
			return keys(keyHint("enter", "continue"), back)
		}
	case "keyboard", "locale", "timezone":
		return keys(keyHint("type", "search"), move, enter, back)
	case "apps":
		return keys(move, keyHint("space", "keep/remove"), keyHint("a/n", "all/none"), keyHint("enter", "continue"), back)
	case "password":
		return keys(keyHint("tab", "other field"), keyHint("enter", "continue"), back)
	case "hostname", "username", "import-path", "import-host":
		return keys(keyHint("enter", "continue"), back)
	case "confirm":
		return keys(keyHint("enter", "start"), back)
	case "review":
		return keys(keyHint(gSides, "choose"), keyHint("enter", "confirm"), back)
	}
	return keys(move, enter, back, keyHint("q", "quit"))
}

func (m isoModel) tag() string {
	var parts []string
	if m.offline {
		parts = append(parts, "Offline installer")
	}
	if m.opts.dryRun {
		parts = append(parts, "Dry run")
	}
	return strings.Join(parts, " · ")
}

func (m isoModel) railSteps() (steps []railStep, at int) {
	for i, step := range m.flow {
		if !m.stepActive(step.key) {
			continue
		}
		value := m.text[step.key]
		if value == "" {
			value = m.picks[step.key]
		}
		if word := map[string]string{"alongside": "shared", "wipe": "erase"}[value]; word != "" {
			value = word
		}
		steps = append(steps, railStep{step.short, strings.TrimPrefix(value, "/dev/")})
		if i <= m.idx {
			at = len(steps)
		}
	}
	return steps, at
}

func (m isoModel) render() string {
	content, _ := m.layout()
	return content
}

func (m isoModel) layout() (string, int) {
	switch {
	case m.w == 0:
		return "", 0
	case m.intro < 1:
		return m.introScreen(m.w, m.h), 0
	case m.installing:
		return m.installScreen()
	case m.failed:
		return m.failedScreen()
	case m.done:
		return m.doneScreen()
	case m.welcome:
		lines := []string{"This installer puts Ryoku on NixOS on your PC. It can go next to Windows or take a whole disk.",
			"Nothing is written until you confirm on the review screen."}
		if m.offline {
			lines[1] = "Everything it needs is on this USB. " + lines[1]
		}
		return welcomeScreen(m.w, m.h, m.page, m.clock, m.tag(), "Thank you for installing Ryoku", lines, "", m.social)
	}
	steps, at := m.railSteps()
	body, pin := m.wizardBody(innerWidth(m.w, true, false))
	return screen{w: m.w, h: m.h, page: m.page, phase: m.phase(), tag: m.tag(), at: at, total: len(steps), rail: steps,
		title: m.current().title, body: body, pin: pin, foot: m.footer()}.render()
}

func (m isoModel) View() tea.View { return installerView(m.render()) }
