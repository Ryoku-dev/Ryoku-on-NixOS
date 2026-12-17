package main

import (
	"errors"
	"fmt"
	"image/color"
	"os"
	"os/exec"
	"strings"
	"syscall"

	tea "charm.land/bubbletea/v2"
	"charm.land/lipgloss/v2"
	"github.com/charmbracelet/colorprofile"
)

// Choose console slots explicitly. Quantizing the warm RGB grays to ANSI
// otherwise turns secondary text yellow and rules red on the Linux console.
var (
	profile = installerProfile()
	cBg     = installerColor("0", "232", "#060607")
	cText   = installerColor("15", "230", "#eae2d5")
	cSub    = installerColor("7", "248", "#ada498")
	cDim    = installerColor("8", "243", "#776f65")
	cBrand  = installerColor("11", "209", "#ec9164")
	cGreen  = installerColor("10", "108", "#88a57d")
	cYell   = installerColor("3", "179", "#c79a5b")
	cRed    = installerColor("9", "167", "#b24a38")
)

func installerProfile() colorprofile.Profile {
	p := colorprofile.Detect(os.Stdout, os.Environ())
	// A truecolor COLORTERM can survive a switch to a virtual console.
	if os.Getenv("TERM") == "linux" {
		return min(p, colorprofile.ANSI)
	}
	return p
}

func installerColor(console, indexed, rgb string) color.Color {
	return lipgloss.Complete(profile)(lipgloss.Color(console), lipgloss.Color(indexed), lipgloss.Color(rgb))
}

func sty() lipgloss.Style                 { return lipgloss.NewStyle() }
func fg(c color.Color, s string) string   { return sty().Foreground(c).Render(s) }
func bold(c color.Color, s string) string { return sty().Foreground(c).Bold(true).Render(s) }
func clamp(v, lo, hi int) int {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

var logo = strings.Split(strings.Trim(`
      ██
  ▄█████████▄
     ██     ██
    ██  ▄   ██
  ▄█▀    ▀██▀
`, "\n"), "\n")

var ascii bool

func initGlyphs() {
	t := os.Getenv("TERM")
	ascii = os.Getenv("RYOKU_ASCII") != "" || t == "dumb" || t == "vt100" || t == ""
}
func checkGlyph() string {
	if ascii {
		return "+"
	}
	return "✓"
}
func currentGlyph() string {
	if ascii {
		return ">"
	}
	return "▸"
}
func fullGlyph() string {
	if ascii {
		return "#"
	}
	return "█"
}
func emptyGlyph() string {
	if ascii {
		return "-"
	}
	return "░"
}
func border() lipgloss.Border {
	if ascii {
		return lipgloss.Border{Top: "-", Bottom: "-", Left: "|", Right: "|", TopLeft: "+", TopRight: "+", BottomLeft: "+", BottomRight: "+"}
	}
	return lipgloss.NormalBorder()
}

type choice struct{ key, label, detail string }
type step struct {
	key, title, desc string
	choices          []choice
}

var compositorChoices = []choice{
	{"niri", "niri", "scrollable tiling · clean columns"},
	{"hyprland", "Hyprland", "dynamic tiling · effects · broad plugin ecosystem"},
	{"umbriel", "Umbriel", "Hyperion · scrolling, tiling and stacking"},
}

var flow = []step{
	{key: "compositor", title: "Window manager", desc: "Choose the session Ryoku preselects. All Ryoku providers stay installed.", choices: compositorChoices},
	{key: "browser", title: "Web browser", desc: "Installed declaratively and used by Ryoku's browser role.", choices: []choice{
		{"chromium", "Chromium", "Chromium engine · current NixOS default"},
		{"firefox", "Firefox", "Gecko engine · Mozilla browser"},
	}},
	{key: "shell", title: "Interactive shell", desc: "Ryoku configures the integration; your own shell rc files remain yours.", choices: []choice{
		{"fish", "Fish", "Ryoku default · friendly interactive shell"},
		{"zsh", "Zsh", "Ryoku integration · ~/.zshrc remains user-owned"},
	}},
	{key: "apps", title: "Apps & tools", desc: "Space toggles a tool. Required desktop contracts cannot be removed here."},
	{key: "review", title: "Review", desc: "The backend builds the new generation before switching. Disks and boot layout are untouched."},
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
	w, h, page                        int
	state                             string
	idx, cursor, appCursor, appOffset int
	picks                             map[string]string
	keep                              map[string]bool
	opts                              options
	installAt                         int
	installLog                        []string
	logPath, logNotice                string
	err                               error
}

func newModel(opts options) model {
	keep := map[string]bool{}
	for _, a := range optionalApps() {
		keep[a.ID] = true
	}
	return model{state: "welcome", picks: map[string]string{"compositor": "niri", "browser": "chromium", "shell": "fish"}, keep: keep, opts: opts}
}
func (m model) Init() tea.Cmd { return nil }

func (m model) cur() step { return flow[clamp(m.idx, 0, len(flow)-1)] }
func (m *model) setCursorForStep() {
	if m.cur().key == "apps" {
		return
	}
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
	if m.opts.iso {
		args = append(args, "--iso")
	} else {
		args = append(args, "--yes")
	}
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
		m.fixAppScroll()
		return m, nil
	case installDoneMsg:
		m.installLog, m.logNotice = msg.tail, msg.notice
		m.err = msg.err
		if msg.err != nil {
			m.state = "failed"
		} else {
			m.state = "done"
			m.installAt = 5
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
		switch k {
		case "enter":
			m.state = "wizard"
		case "q", "esc":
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
			m.installAt = 0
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
			m.appCursor = clamp(m.appCursor-1, 0, len(apps)-1)
		case "down", "j":
			m.appCursor = clamp(m.appCursor+1, 0, len(apps)-1)
		case "space", " ":
			m.keep[apps[m.appCursor].ID] = !m.keep[apps[m.appCursor].ID]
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
		m.fixAppScroll()
		return m, nil
	}
	if s.key == "review" {
		if k == "enter" {
			m.state = "install"
			m.installAt = 0
			m.installLog = nil
			return m, m.startInstall()
		}
		return m, nil
	}
	switch k {
	case "up", "k":
		m.cursor = clamp(m.cursor-1, 0, len(s.choices)-1)
	case "down", "j":
		m.cursor = clamp(m.cursor+1, 0, len(s.choices)-1)
	case "enter", "tab":
		m.picks[s.key] = s.choices[m.cursor].key
		m.advance()
	}
	return m, nil
}

func (m *model) fixAppScroll() {
	visible := appRows(m.h)
	if m.appCursor < m.appOffset {
		m.appOffset = m.appCursor
	}
	if m.appCursor >= m.appOffset+visible {
		m.appOffset = m.appCursor - visible + 1
	}
}

func progressBar(cur, total, w int) string {
	if total <= 0 {
		total = 1
	}
	fill := clamp((cur+1)*w/total, 0, w)
	return fg(cBrand, strings.Repeat(fullGlyph(), fill)) + fg(cDim, strings.Repeat(emptyGlyph(), w-fill))
}
func keyHint(k, d string) string { return bold(cBrand, k) + " " + fg(cSub, d) }

// evenWidth widens the first gap in s when its width is odd. The logo art is an
// even number of cells wide, so an odd-width label can't be centered under it
// exactly (it lands half a cell off); an even-width one can.
func evenWidth(s string) string {
	if lipgloss.Width(s)%2 == 0 {
		return s
	}
	return strings.Replace(s, " ", "  ", 1)
}
func logoBlock(iso bool) string {
	// Strip the shared leading indent so the visible glyph is what gets centered.
	indent := -1
	for _, l := range logo {
		if strings.TrimSpace(l) == "" {
			continue
		}
		if n := len(l) - len(strings.TrimLeft(l, " ")); indent < 0 || n < indent {
			indent = n
		}
	}
	if indent < 0 {
		indent = 0
	}
	lines := make([]string, len(logo))
	for i, l := range logo {
		if len(l) >= indent {
			l = l[indent:]
		}
		lines[i] = bold(cBrand, l)
	}
	art := lipgloss.JoinVertical(lipgloss.Left, lines...)
	if !iso {
		return art
	}
	tag := fg(cDim, evenWidth("Ryoku NixOS installer"))
	return lipgloss.JoinVertical(lipgloss.Center, art, "", tag)
}

func panelWidth(w int) int { return clamp(w-4, 1, 112) }

// installerScreen keeps the title and actions visible even on a live console.
func installerScreen(w, h, page int, mode, status, body, actions, rail string) (string, int) {
	width := panelWidth(w)
	contentWidth := width
	if rail != "" && width >= 96 {
		contentWidth -= 23
	}
	title := sty().Bold(true).Foreground(cBrand).Reverse(true).Render(" RYOKU ") + "  " + bold(cText, mode)
	gap := max(1, width-lipgloss.Width(title)-lipgloss.Width(status))
	header := title + strings.Repeat(" ", gap) + fg(cSub, status)
	rule := fg(cDim, strings.Repeat(border().Top, width))
	lines := strings.Split(sty().Width(contentWidth).Render(body), "\n")
	height := max(1, h-6)
	lastPage := (len(lines) - 1) / height
	start := min(clamp(page, 0, lastPage)*height, max(0, len(lines)-height))
	if len(lines) > height {
		actions += "   " + keyHint("PgUp/Dn", "scroll")
	}
	content := strings.Join(lines[start:min(start+height, len(lines))], "\n")
	if contentWidth < width {
		content = lipgloss.JoinHorizontal(lipgloss.Top, sty().Width(23).Render(rail), content)
	}
	panel := lipgloss.JoinVertical(lipgloss.Left, header, rule, "",
		sty().Height(height).Render(content), rule, actions)
	return lipgloss.Place(w, h, lipgloss.Center, lipgloss.Center, panel), lastPage
}

func sectionRail(names []string, current int) string {
	rows := []string{bold(cText, "Installation"), ""}
	for i, name := range names {
		row := fg(cSub, "   "+name)
		if i < current {
			row = fg(cGreen, checkGlyph()+"  "+name)
		}
		if i == current {
			row = bold(cBrand, currentGlyph()+"  "+name)
		}
		rows = append(rows, row)
	}
	return strings.Join(rows, "\n")
}

func choiceList(choices []choice, cursor int) string {
	var rows []string
	for i, c := range choices {
		label := "   " + fg(cText, c.label)
		if i == cursor {
			label = bold(cBrand, currentGlyph()+"  "+c.label)
		}
		rows = append(rows, label+"\n   "+fg(cSub, c.detail))
	}
	return strings.Join(rows, "\n\n")
}

func appRows(h int) int { return clamp(h-16, 3, 14) }

func appList(h, cursor, offset int, keep map[string]bool) string {
	apps := optionalApps()
	end := min(offset+appRows(h), len(apps))
	var selected int
	for _, app := range apps {
		if keep[app.ID] {
			selected++
		}
	}
	rows := []string{fg(cSub, "Included   "+strings.Join(requiredApps(), ", ")), "",
		bold(cBrand, fmt.Sprintf("Optional   %d selected", selected)) +
			fg(cSub, fmt.Sprintf("    %d-%d of %d", offset+1, end, len(apps)))}
	for i := offset; i < end; i++ {
		mark := "[ ]"
		if keep[apps[i].ID] {
			mark = "[x]"
		}
		row := mark + " " + apps[i].Label
		if i == cursor {
			row = bold(cBrand, currentGlyph()+" "+row)
		} else {
			row = "  " + fg(cText, row)
		}
		rows = append(rows, row)
	}
	active := apps[cursor]
	return strings.Join(rows, "\n") + "\n\n" + fg(cSub, active.Category+"   "+active.Detail)
}

func (m model) reviewBody() string {
	row := func(k, v string) string { return fg(cSub, fmt.Sprintf("%-12s", k)) + fg(cText, v) }
	apps := m.selectedApps()
	av := "none"
	if len(apps) > 0 {
		av = fmt.Sprintf("%d selected", len(apps))
	}

	var lines []string
	if m.opts.iso {
		lines = []string{
			bold(cBrand, "Ready for full Ryoku installation"), "",
			row("source", m.opts.source), row("compositor", m.picks["compositor"]),
			row("browser", m.picks["browser"]), row("shell", m.picks["shell"]), row("apps", av), "",
			fg(cGreen, "✓ disk and filesystem selection happens next"),
			fg(cGreen, "✓ installs a flake-based NixOS target under /mnt"),
			bold(cYell, "! choose automatic wiping or manual partitioning on the next screens"),
		}
	} else {
		lines = []string{
			bold(cBrand, "Ready to configure Ryoku on NixOS"), "",
			row("flake", m.opts.flake), row("source", m.opts.source), row("compositor", m.picks["compositor"]),
			row("browser", m.picks["browser"]), row("shell", m.picks["shell"]), row("apps", av), "",
			fg(cGreen, "✓ builds the generation before switching"),
			fg(cGreen, "✓ backs up installer-managed Nix files"),
			fg(cGreen, "✓ leaves disks, boot layout and unrelated modules alone"),
		}
	}
	if m.opts.dryRun {
		lines = append(lines, "", bold(cYell, "DRY RUN · no files or disks will be changed"))
	}
	return strings.Join(lines, "\n")
}
func (m model) wizardBody() string {
	s := m.cur()
	desc := s.desc
	if m.opts.iso && s.key == "review" {
		desc = "Review Ryoku choices. Disk selection and destructive confirmation happen in the next stage."
	}
	var body string
	switch s.key {
	case "apps":
		body = appList(m.h, m.appCursor, m.appOffset, m.keep)
	case "review":
		body = m.reviewBody()
	default:
		body = choiceList(s.choices, m.cursor)
	}
	content := bold(cBrand, s.title) + "\n" + fg(cSub, desc) + "\n\n" + body
	return content
}
func installSteps() []string {
	return []string{"Prepare configuration", "Update flake lock", "Build NixOS generation", "Switch generation", "Materialize Ryoku"}
}
func (m model) installBody() string {
	steps := installSteps()
	var b strings.Builder
	b.WriteString(bold(cBrand, "Applying Ryoku") + "\n\n")
	for i, s := range steps {
		mark := fg(cDim, "·")
		if i < m.installAt {
			mark = fg(cGreen, checkGlyph())
		} else if i == m.installAt {
			mark = bold(cBrand, currentGlyph())
		}
		b.WriteString(fmt.Sprintf("%s  %s\n", mark, s))
	}
	b.WriteString("\n" + progressBar(clamp(m.installAt, 0, len(steps)-1), len(steps), 32) + "\n\n")
	log := m.installLog
	max := 8
	if m.h > 36 {
		max = 12
	}
	if len(log) > max {
		log = log[len(log)-max:]
	}
	for _, line := range log {
		if len(line) > 84 {
			line = line[:84] + "…"
		}
		b.WriteString(fg(cSub, line) + "\n")
	}

	return sty().Width(88).Border(border()).BorderForeground(cSub).Padding(1, 2).Render(strings.TrimRight(b.String(), "\n"))
}
func (m model) welcomeBody() string {
	return logoBlock(false) + "\n\n" + bold(cText, "Set up your Ryoku desktop") + "\n\n" +
		fg(cSub, "Choose your session, browser, shell and apps.") + "\n" +
		fg(cSub, "Review the flake changes before building your generation.") + "\n\n" +
		bold(cBrand, "Target   ") + fg(cText, m.opts.flake)
}
func (m model) render() string {
	screen, _ := m.layout()
	return screen
}

func (m model) layout() (string, int) {
	if m.w == 0 {
		return "", 0
	}
	if m.w < 72 || m.h < 22 {
		return lipgloss.Place(m.w, m.h, lipgloss.Center, lipgloss.Center, bold(cYell, "Terminal too small")+"\n"+fg(cSub, "Ryoku needs at least 72 × 22.")), 0
	}
	var body, foot string
	switch m.state {
	case "welcome":
		body = m.welcomeBody()
		foot = keyHint("enter", "continue") + fg(cDim, "    ") + keyHint("q", "quit")
	case "wizard":
		body = m.wizardBody()
		if m.cur().key == "apps" {
			foot = keyHint("↑↓/jk", "move") + fg(cDim, "  ·  ") + keyHint("space", "toggle") + fg(cDim, "  ·  ") + keyHint("a/n", "all/none") + fg(cDim, "  ·  ") + keyHint("enter", "next")
		} else if m.cur().key == "review" {
			action := "build & switch"
			if m.opts.dryRun {
				action = "preview changes"
			}
			if m.opts.iso {
				action = "continue to disk install"
			}
			foot = keyHint("enter", action) + fg(cDim, "  ·  ") + keyHint("esc", "back")
		} else {
			foot = keyHint("↑↓/jk", "move") + fg(cDim, "  ·  ") + keyHint("enter", "select") + fg(cDim, "  ·  ") + keyHint("esc", "back")
		}
	case "install":
		body = m.installBody()
		foot = keyHint("ctrl+c", "cancel")
	case "done":
		title := "Ryoku is ready"
		if m.opts.iso {
			title = "Ryoku is installed"
		}
		if m.opts.dryRun {
			title = "Dry run complete"
		}
		body = lipgloss.JoinVertical(lipgloss.Center, logoBlock(m.opts.iso), "", bold(cGreen, checkGlyph()+"  "+title), "", fg(cSub, "The installer backend completed successfully."))
		foot = keyHint("enter", "close")
	case "failed":
		body = lipgloss.JoinVertical(lipgloss.Center, logoBlock(m.opts.iso), "", bold(cRed, "Installation failed"), "", fg(cText, fmt.Sprint(m.err)))
		foot = keyHint("r", "retry") + fg(cDim, "    ") + keyHint("q", "quit")
	}
	if m.state == "done" || m.state == "failed" {
		body += "\n\n" + logLocation(m.logPath, m.logNotice)
		if len(m.installLog) > 0 {
			body += "\n\n" + strings.Join(m.installLog, "\n")
		}
	}
	rail := ""
	status := strings.ToUpper(m.state)
	if m.state == "wizard" {
		var names []string
		for _, step := range flow {
			names = append(names, step.title)
		}
		rail = sectionRail(names, m.idx)
		status = fmt.Sprintf("Step %d / %d", m.idx+1, len(flow))
	}
	if m.opts.dryRun {
		status = "Preview   " + status
	}
	return installerScreen(m.w, m.h, m.page, "Desktop setup", status, body, foot, rail)
}
func (m model) View() tea.View { return installerView(m.render()) }

func installerView(screen string) tea.View {
	v := tea.NewView(screen)
	v.AltScreen = true
	if profile > colorprofile.ANSI {
		v.BackgroundColor = cBg
		v.ForegroundColor = cText
	}
	v.WindowTitle = "Ryoku NixOS installer"
	return v
}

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
  --partitioning/--root-partition/--boot-partition/--boot-action/--partition-snapshot/--confirm-root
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
		case "--partitioning", "--root-partition", "--boot-partition", "--boot-action", "--partition-snapshot", "--confirm-root", "--compositor", "--browser", "--shell", "--apps", "--disk", "--filesystem", "--hostname", "--username", "--timezone", "--locale", "--keyboard", "--kernel", "--gpu", "--firmware", "--config-mode", "--import-flake", "--import-host", "--confirm-disk":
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
func snapshot(opts options) {
	m := newModel(opts)
	m.w, m.h = 112, 40
	fmt.Println("### welcome ###\n" + m.render())
	m.state = "wizard"
	for i := range flow {
		m.idx = i
		m.setCursorForStep()
		fmt.Printf("\n### %s ###\n%s\n", flow[i].key, m.render())
	}
	m.state = "install"
	m.installAt = 2
	m.installLog = []string{"Updating flake lock...", "evaluating NixOS configuration", "building Ryoku shell and compositor providers"}
	fmt.Println("\n### install ###\n" + m.render())
	m.state = "done"
	fmt.Println("\n### done ###\n" + m.render())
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
	var fm tea.Model
	if opts.iso {
		fm, err = tea.NewProgram(newISOModel(opts)).Run()
	} else {
		fm, err = tea.NewProgram(newModel(opts)).Run()
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "ryoku-install:", err)
		os.Exit(1)
	}
	var path string
	switch result := fm.(type) {
	case model:
		path, err = result.logPath, result.err
	case isoModel:
		path, err = result.installLogPath, result.err
	}
	if path != "" {
		fmt.Fprintln(os.Stderr, "Full log:", path)
	}
	if err != nil {
		os.Exit(1)
	}
}
