package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strings"
	"syscall"

	tea "charm.land/bubbletea/v2"
)

type step struct {
	key, title, desc string
	choices          []choice
}

var compositorChoices = []choice{
	{"niri", "niri", "scrolls sideways, one row of columns"},
	{"hyprland", "Hyprland", "tiles windows, animations and plugins"},
	{"umbriel", "Umbriel", "scrolls, tiles or stacks windows"},
}

var flow = []step{
	{key: "compositor", title: "Window manager", desc: "How windows are arranged. You can switch later in Ryoku.", choices: compositorChoices},
	{key: "browser", title: "Web browser", desc: "The browser Ryoku opens links in.", choices: []choice{
		{"chromium", "Chromium", "Ryoku's default on NixOS"},
		{"firefox", "Firefox", "Mozilla's browser"},
	}},
	{key: "shell", title: "Terminal shell", desc: "What runs when you open a terminal. Your own shell files stay yours.", choices: []choice{
		{"fish", "Fish", "Ryoku's default"},
		{"zsh", "Zsh", "your .zshrc stays yours"},
	}},
	{key: "apps", title: "Apps & tools", desc: "Space keeps or removes an app."},
	{key: "review", title: "Review", desc: "The new system is built first and then switched to. Disks are not touched."},
}

type options struct {
	flake, source  string
	sourceExplicit bool
	dryRun         bool
	iso            bool
}

func defaultOptions() options {
	return options{flake: "/etc/nixos", source: envDefault("RYOKU_INSTALL_SOURCE", "github:Ryoku-dev/Ryoku-on-NixOS/main")}
}
func envDefault(k, d string) string {
	if v := strings.TrimSpace(os.Getenv(k)); v != "" {
		return v
	}
	return d
}

type model struct {
	clock
	w, h, page         int
	state              string
	social             bool
	idx, cursor        int
	picks              map[string]string
	keep               map[string]bool
	opts               options
	installLog         []string
	logPath, logNotice string
	err                error
}

func newModel(opts options) model {
	keep := map[string]bool{}
	for _, a := range optionalApps() {
		keep[a.ID] = true
	}
	return model{clock: clock{intro: 1}, state: "welcome", picks: map[string]string{"compositor": "niri", "browser": "chromium", "shell": "fish"}, keep: keep, opts: opts}
}
func (m model) Init() tea.Cmd { return tick() }

func (m model) cur() step { return flow[clamp(m.idx, 0, len(flow)-1)] }
func (m *model) setCursorForStep() {
	m.cursor = 0
	for i, c := range m.cur().choices {
		if c.key == m.picks[m.cur().key] {
			m.cursor = i
			break
		}
	}
}
func (m *model) advance() {
	if m.idx < len(flow)-1 {
		m.idx++
		m.setCursorForStep()
	}
}
func (m *model) back() {
	if m.idx > 0 {
		m.idx--
		m.setCursorForStep()
	} else {
		m.state = "welcome"
	}
}

type installDoneMsg struct {
	err    error
	tail   []string
	notice string
}

func backendPath() string { return envDefault("RYOKU_INSTALL_BACKEND", "ryoku-install-backend") }
func (m model) selectedApps() []string {
	var out []string
	for _, a := range optionalApps() {
		if m.keep[a.ID] {
			out = append(out, a.ID)
		}
	}
	return out
}
func (m *model) startInstall() tea.Cmd {
	apps := m.selectedApps()
	appArg := "none"
	if len(apps) > 0 {
		appArg = strings.Join(apps, ",")
	}
	args := []string{"--flake", m.opts.flake}
	if m.opts.sourceExplicit {
		args = append(args, "--source", m.opts.source)
	}
	args = append(args,
		"--compositor", m.picks["compositor"], "--browser", m.picks["browser"],
		"--shell", m.picks["shell"], "--apps", appArg,
	)
	args = append(args, "--yes")
	if m.opts.dryRun {
		args = append(args, "--dry-run")
	}
	log, err := openInstallLog(m.opts)
	m.logPath, m.logNotice = "", ""
	if err != nil {
		return func() tea.Msg { return installDoneMsg{err: err} }
	}
	m.logPath = log.file.Name()
	cmd := &loggedCommand{cmd: exec.Command(backendPath(), args...), log: log}
	return tea.Exec(cmd, func(err error) tea.Msg {
		notice := log.finish(err)
		return installDoneMsg{err: err, tail: log.tail, notice: notice}
	})
}

func (m model) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		m.w, m.h = msg.Width, msg.Height
		return m, nil
	case tickMsg:
		m.step()
		return m, tick()
	case installDoneMsg:
		m.installLog, m.logNotice = msg.tail, msg.notice
		m.err = msg.err
		if msg.err != nil {
			m.state = "failed"
		} else {
			m.state = "done"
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

func (m model) onKey(k string) (tea.Model, tea.Cmd) {
	if m.intro < 1 {
		m.intro = 1
		return m, nil
	}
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
		return m, tea.Quit
	}
	switch m.state {
	case "welcome":
		switch {
		case k == "s" || m.social && k == "esc":
			m.social = !m.social
		case k == "enter" && !m.social:
			m.state = "wizard"
		case k == "q" || k == "esc":
			return m, tea.Quit
		}
		return m, nil
	case "install":
		return m, nil
	case "done":
		if k == "enter" || k == "q" || k == "esc" {
			return m, tea.Quit
		}
		return m, nil
	case "failed":
		if k == "r" {
			m.state = "install"
			m.err = nil
			m.installLog = nil
			return m, m.startInstall()
		}
		if k == "q" || k == "esc" {
			return m, tea.Quit
		}
		return m, nil
	}
	if k == "q" {
		return m, tea.Quit
	}
	if k == "esc" {
		m.back()
		return m, nil
	}
	s := m.cur()
	if s.key == "apps" {
		apps := optionalApps()
		switch k {
		case "up", "k":
			m.cursor = max(0, m.cursor-1)
		case "down", "j":
			m.cursor = min(len(apps)-1, m.cursor+1)
		case "space", " ":
			m.keep[apps[m.cursor].ID] = !m.keep[apps[m.cursor].ID]
		case "a":
			for _, a := range apps {
				m.keep[a.ID] = true
			}
		case "n":
			for _, a := range apps {
				m.keep[a.ID] = false
			}
		case "enter", "tab":
			m.advance()
		}
		return m, nil
	}
	if s.key == "review" {
		if k == "enter" {
			m.state = "install"
			m.installLog = nil
			return m, m.startInstall()
		}
		return m, nil
	}
	cursor, picked := pickKey(k, s.choices, m.cursor, nil)
	m.cursor = cursor
	if picked {
		m.picks[s.key] = s.choices[cursor].key
		m.advance()
	}
	return m, nil
}

func (m model) reviewBody(w int) string {
	apps := len(m.selectedApps())
	lines := []string{
		row("Flake", m.opts.flake, w), row("Ryoku", m.opts.source, w),
		row("Desktop", label(compositorChoices, m.picks["compositor"]), w),
		row("Browser", label(flow[1].choices, m.picks["browser"]), w),
		row("Shell", label(flow[2].choices, m.picks["shell"]), w),
		row("Apps", fmt.Sprintf("%d of %d optional", apps, len(optionalApps())), w), "",
		fg(cGreen, gCheck+" builds the new system before switching to it"),
		fg(cGreen, gCheck+" backs up the Nix files it changes"),
		fg(cGreen, gCheck+" leaves disks, boot setup and your other modules alone"),
	}
	if m.opts.dryRun {
		lines = append(lines, "", bold(cYell, "Dry run. No files will be changed."))
	}
	return strings.Join(lines, "\n")
}

func (m model) render() string {
	content, _ := m.layout()
	return content
}

func (m model) endScreen(tag string) (string, int) {
	w := clamp(m.w-10, 40, 90)
	edge, title, text, foot := cGreen, gCheck+"  Ryoku is ready", "The installer completed successfully.", keyHint("enter", "close")
	if m.opts.dryRun {
		title, text = gCheck+"  Dry run complete", "The preview completed successfully. No files were changed."
	}
	frame := borderDouble()
	if m.state == "failed" {
		edge, title, text, frame = cRed, gBad+"  Installation failed", fmt.Sprint(m.err), border()
		foot = keys(keyHint("r", "try again"), keyHint("q", "quit"))
	}
	card := bold(edge, title) + "\n\n" + wrap(cText, text, w) + "\n\n" + wrap(cSub, logLocation(m.logPath, m.logNotice), w)
	for i, line := range m.installLog {
		if i == 0 {
			card += "\n"
		}
		card += "\n" + fg(cDim, truncW(line, w))
	}
	return screen{w: m.w, h: m.h, page: m.page, phase: m.phase(), tag: tag, plain: true, foot: foot,
		body: sty().Border(frame).BorderForeground(edge).Padding(1, 3).Render(card)}.render()
}

func (m model) layout() (string, int) {
	tag := ""
	if m.opts.dryRun {
		tag = "Dry run"
	}
	switch {
	case m.w == 0:
		return "", 0
	case m.intro < 1:
		return m.introScreen(m.w, m.h), 0
	case m.state == "welcome":
		return welcomeScreen(m.w, m.h, m.page, m.clock, tag, "Set up your Ryoku desktop",
			[]string{"Choose your window manager, browser, shell and apps. You review everything before your system is built."},
			fg(cSub, "Flake  ")+fg(cText, m.opts.flake), m.social)
	case m.state == "done" || m.state == "failed":
		return m.endScreen(tag)
	case m.state == "install":
		return screen{w: m.w, h: m.h, phase: m.phase(), tag: tag, title: "Applying Ryoku", edge: cBrand,
			body: fg(cBrand, m.spin()) + fg(cSub, "  The backend is using the terminal"+gMore), foot: keyHint("ctrl+c", "cancel")}.render()
	}
	s := m.cur()
	var rail []railStep
	for _, step := range flow {
		rail = append(rail, railStep{map[string]string{"compositor": "desktop"}[step.key], m.picks[step.key]})
		if rail[len(rail)-1].name == "" {
			rail[len(rail)-1].name = step.key
		}
	}
	w := innerWidth(m.w, true, false)
	body := wrap(cSub, s.desc, w) + "\n\n"
	foot := keys(keyHint(gMove, "move"), keyHint("enter", "select"), keyHint("esc", "back"), keyHint("q", "quit"))
	switch s.key {
	case "apps":
		body += appList(m.h, w, m.cursor, m.keep)
		foot = keys(keyHint(gMove, "move"), keyHint("space", "keep/remove"), keyHint("a/n", "all/none"), keyHint("enter", "continue"), keyHint("esc", "back"))
	case "review":
		body += m.reviewBody(w)
		action := "build and switch"
		if m.opts.dryRun {
			action = "preview changes"
		}
		foot = keys(keyHint("enter", action), keyHint("esc", "back"))
	default:
		body += pickList(s.choices, m.cursor, 9, w, nil)
	}
	return screen{w: m.w, h: m.h, page: m.page, phase: m.phase(), tag: tag, at: m.idx + 1, total: len(flow), rail: rail,
		title: s.title, body: body, foot: foot}.render()
}

func (m model) View() tea.View { return installerView(m.render()) }

func usage() {
	fmt.Println(`Usage: ryoku-install [options]

Interactive options:
  --flake PATH[#HOST]   NixOS flake to configure (default: /etc/nixos)
  --source REF          Ryoku flake reference
  --iso                 Disk installation mode used by the Ryoku ISO
  --dry-run             Run the backend without writing files or disks
  snapshot              Print representative screens without installing

Automation / compatibility:
  --cli ...             Run ryoku-install-backend directly
  -y, --yes             Also selects the direct backend path
  --partitioning/--free-start/--free-size/--root-partition/--boot-partition/--boot-action/--partition-snapshot/--confirm-root
  --disk/--filesystem/--hostname/--username/--timezone/--locale/--keyboard/--kernel/--gpu/--firmware/--config-mode/--import-flake/--import-host/--confirm-disk
                        are accepted by the direct ISO backend
  --compositor/--browser/--shell/--apps are accepted by the direct backend`)
}

func parseOptions(args []string) (options, bool, []string, error) {
	o := defaultOptions()
	direct := false
	var backendArgs []string
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch a {
		case "--cli":
			direct = true
		case "--iso":
			o.iso = true
			backendArgs = append(backendArgs, a)
		case "-y", "--yes":
			direct = true
			backendArgs = append(backendArgs, a)
		case "--flake", "--source":
			if i+1 >= len(args) {
				return o, false, nil, fmt.Errorf("%s requires a value", a)
			}
			v := args[i+1]
			i++
			backendArgs = append(backendArgs, a, v)
			if a == "--flake" {
				o.flake = v
			} else {
				o.source = v
				o.sourceExplicit = true
			}
		case "--dry-run":
			o.dryRun = true
			backendArgs = append(backendArgs, a)
		case "--list-partitions":
			direct = true
			backendArgs = append(backendArgs, a)
		case "--partitioning", "--free-start", "--free-size", "--root-partition", "--boot-partition", "--boot-action", "--partition-snapshot", "--confirm-root", "--compositor", "--browser", "--shell", "--apps", "--disk", "--filesystem", "--hostname", "--username", "--timezone", "--locale", "--keyboard", "--kernel", "--gpu", "--firmware", "--config-mode", "--import-flake", "--import-host", "--confirm-disk":
			if i+1 >= len(args) {
				return o, false, nil, fmt.Errorf("%s requires a value", a)
			}
			direct = true
			v := args[i+1]
			i++
			backendArgs = append(backendArgs, a, v)
		case "-h", "--help":
			usage()
			os.Exit(0)
		default:
			return o, false, nil, fmt.Errorf("unknown option %s", a)
		}
	}
	return o, direct, backendArgs, nil
}
func execBackend(args []string, opts options) error {
	log, err := openInstallLog(opts)
	if err != nil {
		return err
	}
	cmd := &loggedCommand{cmd: exec.Command(backendPath(), args...), log: log, direct: true}
	cmd.SetStdin(os.Stdin)
	cmd.SetStdout(os.Stdout)
	cmd.SetStderr(os.Stderr)
	err = cmd.Run()
	if notice := log.finish(err); notice != "" {
		fmt.Fprintln(os.Stderr, notice)
	}
	fmt.Fprintln(os.Stderr, "Full log:", log.file.Name())
	return err
}

// snapshot prints representative screens, to look at the design without a disk.
func snapshot(opts options) {
	m := newModel(opts)
	m.w, m.h = 112, 40
	show := func(name, content string) { fmt.Printf("### %s ###\n%s\n\n", name, content) }
	show("desktop: welcome", m.render())
	m.state = "wizard"
	for i := range flow {
		m.idx = i
		m.setCursorForStep()
		show("desktop: "+flow[i].key, m.render())
	}
	for _, offline := range []bool{false, true} {
		for _, demo := range demoModels(offline) {
			show(demo.name, demo.model.render())
		}
	}
}

func main() {
	initGlyphs()
	if len(os.Args) > 1 && os.Args[1] == "snapshot" {
		snapshot(defaultOptions())
		return
	}
	opts, direct, args, err := parseOptions(os.Args[1:])
	if err != nil {
		fmt.Fprintln(os.Stderr, "ryoku-install:", err)
		os.Exit(2)
	}
	if direct {
		if err := execBackend(args, opts); err != nil {
			fmt.Fprintln(os.Stderr, "ryoku-install:", err)
			var exit *exec.ExitError
			if errors.As(err, &exit) {
				if status, ok := exit.Sys().(syscall.WaitStatus); ok && status.Signaled() {
					os.Exit(128 + int(status.Signal()))
				}
				os.Exit(exit.ExitCode())
			}
			os.Exit(1)
		}
		return
	}
	if os.Getenv("TERM") == "dumb" {
		fmt.Fprintln(os.Stderr, "ryoku-install: TERM=dumb; use --cli for the non-interactive backend")
		os.Exit(2)
	}
	var output []tea.ProgramOption
	if os.Getenv("TERM") == "linux" {
		output = append(output, tea.WithOutput(newConsoleOutput(os.Stdout)))
	}
	var fm tea.Model
	if opts.iso {
		m := newISOModel(opts)
		m.intro = 0
		fm, err = tea.NewProgram(m, output...).Run()
	} else {
		m := newModel(opts)
		m.intro = 0
		fm, err = tea.NewProgram(m, output...).Run()
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "ryoku-install:", err)
		os.Exit(1)
	}
	var path, after string
	switch result := fm.(type) {
	case model:
		path, err = result.logPath, result.err
	case isoModel:
		path, err, after = result.installLogPath, result.err, result.after
	}
	if path != "" {
		fmt.Fprintln(os.Stderr, "Full log:", path)
	}
	if err != nil {
		os.Exit(1)
	}
	if after == "reboot" || after == "poweroff" {
		cmd := exec.Command("/run/wrappers/bin/sudo", "-n", "systemctl", after)
		if out, err := cmd.CombinedOutput(); err != nil {
			fmt.Fprintf(os.Stderr, "Could not %s: %v %s\n", after, err, out)
			os.Exit(1)
		}
	}
}
