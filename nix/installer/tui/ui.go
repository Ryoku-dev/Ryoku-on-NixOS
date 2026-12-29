package main

import (
	"fmt"
	"image/color"
	"os"
	"strings"
	"time"

	tea "charm.land/bubbletea/v2"
	"charm.land/lipgloss/v2"
	"github.com/charmbracelet/colorprofile"
	"github.com/charmbracelet/x/ansi"
	"rsc.io/qr"
)

// The look follows installation/tui, the Arch installer: wordmark and progress
// on top, the step rail on the left, one card with the current question.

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
	cRed    = installerColor("9", "167", "#d4604c")
	cBlue   = installerColor("4", "110", "#809aba")
	cMauve  = installerColor("5", "139", "#b68ba4")
	cTeal   = installerColor("6", "109", "#83aaa5")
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
func dw(s string) int                     { return lipgloss.Width(s) }
func clamp(v, lo, hi int) int             { return max(lo, min(v, hi)) }
func wrap(c color.Color, s string, w int) string {
	return sty().Foreground(c).Width(w).Render(s)
}

func truncW(s string, w int) string {
	if w <= 0 {
		return ""
	}
	return ansi.Truncate(s, w, gMore)
}

func padTo(s string, w int) string { return s + strings.Repeat(" ", max(0, w-dw(s))) }

// The Linux console draws only its CP437 font, which has no check mark, dot
// spinner or round toggles. Those glyphs would all show as the same box there.
var (
	ascii    bool
	gCheck   = "✓"
	gPend    = "·"
	gCurrent = "▸"
	gSelect  = "▌ "
	gPrompt  = "❯ "
	gCaret   = "▏"
	gBad     = "✗"
	gWarn    = "⚠"
	gMore    = "…"
	gHide    = "•"
	gFull    = "█"
	gEmpty   = "░"
	gMove    = "↑↓"
	gSides   = "←→"
	spinner  = []string{"⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"}
)

func initGlyphs() {
	term := os.Getenv("TERM")
	ascii = os.Getenv("RYOKU_ASCII") != "" || term == "dumb" || term == "vt100" || term == ""
	if term == "linux" || ascii {
		gCheck, gCurrent, gPrompt, gCaret = "√", "►", "> ", "_"
		gBad, gWarn, gMore = "x", "!", ".."
		spinner = []string{"|", "/", "-", "\\"}
		smallRows[2] = strings.ReplaceAll(smallRows[2], "░", " ")
	}
	if ascii {
		gCheck, gPend, gCurrent, gSelect = "+", ".", ">", "> "
		gHide, gFull, gEmpty, gMove, gSides = "*", "#", "-", "up/down", "left/right"
	}
}

func border() lipgloss.Border {
	if ascii {
		return lipgloss.Border{Top: "-", Bottom: "-", Left: "|", Right: "|", TopLeft: "+", TopRight: "+", BottomLeft: "+", BottomRight: "+"}
	}
	return lipgloss.NormalBorder()
}

func borderDouble() lipgloss.Border {
	if ascii {
		return border()
	}
	return lipgloss.DoubleBorder()
}

// gradient runs from ember to gold, as on the Arch installer. Sixteen colours
// have no room for it, so the console gets the two nearest palette slots.
func gradient(t float64) color.Color {
	if profile <= colorprofile.ANSI {
		if t > 0.6 {
			return cYell
		}
		return cBrand
	}
	t = max(0, min(t, 1))
	mix := func(a, b int) int { return a + int(float64(b-a)*t) }
	return lipgloss.Color(fmt.Sprintf("#%02x%02x%02x", mix(0xF2, 0xFF), mix(0x56, 0xD2), mix(0x23, 0x4A)))
}

var smallRows = []string{
	"█▀▄ █ █ █▀█ █▄▀ █ █",
	"█▀▄ ▀█▀ █ █ █▀▄ █ █",
	"▀ ▀ ░█░ ▀▀▀ ▀ ▀ ▀▀▀",
}

var bigRows = []string{
	"████  █   █ █████ █  █  █   █",
	"█  █   █ █  █   █ █ █   █   █",
	"████    █   █   █ ██    █   █",
	"█ █     █   █   █ █ █   █   █",
	"█  █    █   █████ █  █  █████",
}

// banner paints rows with the gradient. Columns past reveal stay dim.
func banner(rows []string, reveal float64, phase int) string {
	if ascii {
		rows = []string{"R Y O K U"}
	}
	out := make([]string, len(rows))
	for r, row := range rows {
		cells := []rune(row)
		var b strings.Builder
		for i, ch := range cells {
			c := cDim
			if float64(i) <= reveal*float64(len(cells)) {
				c = gradient(float64((i+phase)%len(cells)) / float64(len(cells)-1))
			}
			b.WriteString(fg(c, string(ch)))
		}
		out[r] = b.String()
	}
	return strings.Join(out, "\n")
}

func wordmark(phase int) string { return banner([]string{"R Y O K U"}, 1, phase) }

func bar(part float64, w int) string {
	fill := clamp(int(part*float64(w)+0.5), 0, w)
	return fg(cBrand, strings.Repeat(gFull, fill)) + fg(cDim, strings.Repeat(gEmpty, w-fill))
}

func keyHint(k, d string) string { return bold(cBrand, k) + " " + fg(cSub, d) }
func keys(hints ...string) string {
	return strings.Join(hints, fg(cDim, "  ·  "))
}

const tagline = "for the sake of power & beauty"

type tickMsg time.Time

func tick() tea.Cmd {
	return tea.Tick(100*time.Millisecond, func(t time.Time) tea.Msg { return tickMsg(t) })
}

// clock drives the opening animation, the shimmer and the spinner.
type clock struct {
	frame int
	intro float64 // 1 once the opening animation is over
}

func (c *clock) step() {
	c.frame++
	c.intro = min(1, c.intro+0.09)
}

// Repainting the wordmark ten times a second is too much for a serial line.
func (c clock) phase() int {
	if profile <= colorprofile.ANSI {
		return 0
	}
	return c.frame / 2
}

func (c clock) spin() string { return spinner[c.frame%len(spinner)] }

func (c clock) introScreen(w, h int) string {
	status := fg(cSub, "preparing installer"+strings.Repeat(".", c.frame/3%4))
	tag := ""
	if c.intro > 0.45 {
		tag = fg(cSub, tagline)
	}
	return lipgloss.Place(w, h, lipgloss.Center, lipgloss.Center, lipgloss.JoinVertical(lipgloss.Center,
		banner(bigRows, c.intro, c.phase()), "", tag, "", "", bar(c.intro, 34), "", status))
}

type railStep struct{ name, value string }

// screen is everything one frame needs. Only the body scrolls. Title, pin
// (buttons, inputs) and footer stay visible on the smallest console.
type screen struct {
	w, h, page, phase int
	tag               string // replaces the tagline, e.g. "Dry run"
	at, total         int    // progress under the wordmark; hidden when total is 0
	rail              []railStep
	title, body, pin  string
	foot              string
	wide, plain       bool // plain: the body draws its own card
	edge              color.Color
}

const (
	minW, minH = 60, 20
	railInner  = 18
	railW      = railInner + 4 + 2 // border, padding and gutter
)

func railFits(w int) bool { return w >= railW+46+6 }

// innerWidth is the text width of the card. Bodies are laid out to it.
func innerWidth(w int, rail, wide bool) int {
	limit := 72
	if wide {
		limit = 100
	}
	if rail && railFits(w) {
		w -= railW
	}
	return clamp(w-6, 24, limit)
}

// listRows is how many rows a picker may use before the header has to shrink.
func listRows(h int) int { return clamp(h-20, 5, 14) }

func (s screen) header(level int) string {
	progress := ""
	if s.total > 0 {
		progress = bar(float64(s.at)/float64(s.total), 28) + fg(cDim, fmt.Sprintf("  %d/%d", s.at, s.total))
	}
	tag := tagline
	if s.tag != "" {
		tag = s.tag
	}
	if level >= 2 {
		line := wordmark(s.phase)
		if s.tag != "" {
			line += "  " + fg(cSub, s.tag)
		}
		if progress != "" {
			line += "  " + progress
		}
		return truncW(line, s.w) + "\n"
	}
	rows := []string{banner(smallRows, 1, s.phase)}
	if level == 0 || s.tag != "" {
		rows = append(rows, fg(cSub, tag))
	}
	if progress != "" {
		rows = append(rows, progress)
	}
	if level == 0 && s.h >= 30 {
		rows = append([]string{""}, rows...)
	}
	return lipgloss.JoinVertical(lipgloss.Center, rows...) + "\n"
}

func (s screen) renderRail(rows int) string {
	lines := make([]string, 0, len(s.rail)+2)
	for i, step := range s.rail {
		switch {
		case i+1 < s.at:
			line := fg(cGreen, gCheck+" ") + fg(cText, step.name)
			if room := railInner - 3 - dw(step.name); step.value != "" && room > 2 {
				line += " " + fg(cDim, truncW(step.value, room))
			}
			lines = append(lines, line)
		case i+1 == s.at:
			lines = append(lines, bold(cBrand, gCurrent+" "+step.name))
		default:
			lines = append(lines, fg(cDim, gPend+" "+step.name))
		}
	}
	// Scroll a long rail around the current step.
	if rows = max(3, rows); len(lines) > rows {
		start := clamp(s.at-1-rows/2, 0, len(lines)-rows)
		end := start + rows
		more := len(lines) - end
		lines = lines[start:end]
		if start > 0 {
			lines[0] = fg(cDim, fmt.Sprintf("%d more above", start+1))
		}
		if more > 0 {
			lines[rows-1] = fg(cDim, fmt.Sprintf("%d more below", more+1))
		}
	}
	lines = append([]string{fg(cSub, "install steps"), ""}, lines...)
	return sty().Border(border()).BorderForeground(cDim).Padding(0, 1).Width(railInner + 4).
		Render(strings.Join(lines, "\n"))
}

func splitLines(s string) []string {
	if s == "" {
		return nil
	}
	return strings.Split(s, "\n")
}

func (s screen) render() (string, int) {
	if s.w == 0 {
		return "", 0
	}
	if s.w < minW || s.h < minH {
		message := []string{bold(cYell, "This screen is too small for the installer"), "",
			fg(cText, fmt.Sprintf("Ryoku needs at least %d x %d. This one is %d x %d.", minW, minH, s.w, s.h)), "",
			fg(cSub, "Make the window bigger or choose a smaller font.")}
		return fit(lipgloss.Place(s.w, s.h, lipgloss.Center, lipgloss.Center, strings.Join(message, "\n")), s.w, s.h), 0
	}
	rail := len(s.rail) > 0 && railFits(s.w)
	inner := innerWidth(s.w, len(s.rail) > 0, s.wide)
	head := splitLines(s.title)
	if s.title != "" {
		head = []string{bold(cBrand, s.title), ""}
	}
	body, pin := splitLines(s.body), splitLines(s.pin)
	if len(pin) > 0 {
		pin = append([]string{""}, pin...)
	}
	var header string
	var rows, frame, pad int
	for level := range 4 {
		header = s.header(level)
		frame, pad = 2, 2
		if level == 3 {
			pad = 0
		}
		if s.plain {
			frame, pad = 0, 0
		}
		rows = s.h - lipgloss.Height(header) - 2 - frame - pad - len(head) - len(pin)
		if len(body) <= rows {
			break
		}
	}
	rows = max(1, rows)
	last := (len(body) - 1) / rows
	foot := s.foot
	if last > 0 {
		page := clamp(s.page, 0, last)
		// Fill the last page instead of leaving most of it empty.
		start := min(page*rows, len(body)-rows)
		body = body[start : start+rows]
		foot = keys(keyHint("PgUp/PgDn", fmt.Sprintf("page %d/%d", page+1, last+1)), foot)
	}
	block := strings.Join(append(append(append([]string{}, head...), body...), pin...), "\n")
	if !s.plain {
		edge := s.edge
		if edge == nil {
			edge = cSub
		}
		block = sty().Border(border()).BorderForeground(edge).Padding(pad/2, 2).Render(sizeLines(block, inner))
	}
	height := s.h - lipgloss.Height(header) - 2
	if rail {
		block = lipgloss.JoinHorizontal(lipgloss.Top, s.renderRail(height-4), "  ", block)
	}
	return fit(lipgloss.JoinVertical(lipgloss.Left,
		lipgloss.PlaceHorizontal(s.w, lipgloss.Center, header),
		lipgloss.Place(s.w, height, lipgloss.Center, lipgloss.Center, fit(block, s.w, height)),
		"", lipgloss.PlaceHorizontal(s.w, lipgloss.Center, truncW(foot, s.w))), s.w, s.h), max(0, last)
}

// sizeLines makes every line exactly w cells, so one long row cannot widen the
// card and make the terminal wrap the whole frame.
func sizeLines(s string, w int) string {
	lines := strings.Split(s, "\n")
	for i, line := range lines {
		lines[i] = padTo(truncW(line, w), w)
	}
	return strings.Join(lines, "\n")
}

func fit(s string, w, h int) string {
	lines := strings.Split(s, "\n")
	if len(lines) > h {
		lines = lines[:h]
	}
	for i, line := range lines {
		lines[i] = ansi.Truncate(line, w, "")
	}
	return strings.Join(lines, "\n")
}

type choice struct{ key, label, detail string }

// pickList draws the Arch picker: hint on the right, the highlighted row's full
// text below when it did not fit. off maps a key to why it cannot be chosen.
func pickList(items []choice, cursor, rows, w int, off map[string]string) string {
	if len(items) == 0 {
		return fg(cSub, "No matches.")
	}
	start := clamp(cursor-rows/2, 0, max(0, len(items)-rows))
	end := min(len(items), start+rows)
	var out []string
	below := ""
	for i := start; i < end; i++ {
		item := items[i]
		number := ""
		if len(items) <= 9 {
			number = fmt.Sprintf("%d ", i+1)
		}
		mark, label, hint := "  ", fg(cSub, item.label), cDim
		if off[item.key] != "" {
			label = fg(cDim, item.label)
		}
		if i == cursor {
			mark, label, hint = bold(cBrand, gSelect), bold(cText, item.label), cSub
			if off[item.key] != "" {
				label = fg(cSub, item.label)
			}
		}
		line := mark + fg(cDim, number) + label
		room := w - dw(line) - 2
		if item.detail != "" && dw(item.detail) <= room {
			line += strings.Repeat(" ", room+2-dw(item.detail)) + fg(hint, item.detail)
		} else if item.detail != "" {
			if room >= 12 {
				line += "  " + fg(hint, padLeft(truncW(item.detail, room), room))
			}
			if i == cursor {
				below = item.detail
			}
		}
		out = append(out, line)
	}
	if len(items) > rows {
		out = append(out, "", fg(cDim, fmt.Sprintf("%d/%d", cursor+1, len(items))))
	}
	if reason := off[items[clamp(cursor, 0, len(items)-1)].key]; reason != "" {
		out = append(out, "", wrap(cYell, reason, w))
	} else if below != "" {
		out = append(out, "", wrap(cSub, below, w))
	}
	return strings.Join(out, "\n")
}

func padLeft(s string, w int) string { return strings.Repeat(" ", max(0, w-dw(s))) + s }

// pickKey moves a list cursor. The second result is true on a valid selection.
func pickKey(k string, items []choice, cursor int, off map[string]string) (int, bool) {
	if len(items) == 0 {
		return 0, false
	}
	cursor = clamp(cursor, 0, len(items)-1)
	switch k {
	case "up", "k":
		return max(0, cursor-1), false
	case "down", "j":
		return min(len(items)-1, cursor+1), false
	case "enter", "tab":
		return cursor, off[items[cursor].key] == ""
	}
	if len(items) <= 9 && len(k) == 1 && k[0] >= '1' && int(k[0]-'1') < len(items) {
		n := int(k[0] - '1')
		return n, off[items[n].key] == ""
	}
	return cursor, false
}

func inputBox(value, placeholder string, secret bool) string {
	shown := value
	if secret {
		shown = strings.Repeat(gHide, len([]rune(value)))
	}
	if value == "" {
		return fg(cBrand, gPrompt) + fg(cBrand, gCaret) + fg(cDim, placeholder)
	}
	return fg(cBrand, gPrompt) + fg(cText, shown) + fg(cBrand, gCaret)
}

func yesNo(yes bool) string {
	on := sty().Padding(0, 3).Background(cBrand).Foreground(cBg).Bold(true)
	off := sty().Padding(0, 3).Foreground(cSub)
	if yes {
		return on.Render("Yes") + "  " + off.Render("No")
	}
	return off.Render("Yes") + "  " + on.Render("No")
}

func row(k, v string, w int) string {
	return fg(cSub, padTo(k, 12)) + fg(cText, truncW(v, w-12))
}

func appList(h, w, cursor int, keep map[string]bool) string {
	apps := optionalApps()
	rows := clamp(listRows(h)-2, 4, 12)
	start := clamp(cursor-rows/2, 0, max(0, len(apps)-rows))
	selected := 0
	for _, app := range apps {
		if keep[app.ID] {
			selected++
		}
	}
	out := []string{wrap(cDim, "Always included: "+strings.Join(requiredApps(), ", "), w), ""}
	for i := start; i < min(len(apps), start+rows); i++ {
		app := apps[i]
		mark := fg(cDim, "[ ]")
		if keep[app.ID] {
			mark = fg(cGreen, "[x]")
		}
		pointer, label := "  ", fg(cSub, app.Label)
		if i == cursor {
			pointer, label = bold(cBrand, gSelect), bold(cText, app.Label)
		}
		line := pointer + mark + " " + label
		detail := truncW(app.Detail, w-dw(line)-2)
		out = append(out, line+"  "+fg(cDim, padLeft(detail, w-dw(line)-2)))
	}
	out = append(out, "", fg(cDim, fmt.Sprintf("%d of %d selected", selected, len(apps))))
	return strings.Join(out, "\n")
}

type link struct {
	name, url string
	color     color.Color
}

var links = []link{
	{"Discord", "https://discord.gg/8KjBmUEyKA", cBlue},
	{"YouTube", "https://www.youtube.com/@neur0_map", cRed},
	{"Reddit", "https://www.reddit.com/r/RyokuArch", cBrand},
	{"X", "https://x.com/neur0map", cText},
	{"Ko-fi", "https://ko-fi.com/ryokuarch", cYell},
}

const supportURL = "https://github.com/Ryoku-dev/Ryoku-on-NixOS/issues"

// qrCode draws two modules per cell, dark on light so phones can read it.
func qrCode(url string) string {
	code, err := qr.Encode(url, qr.L)
	if err != nil || ascii {
		return ""
	}
	light := sty().Foreground(lipgloss.Color("#000000")).Background(lipgloss.Color("#ffffff"))
	var out []string
	for y := -2; y < code.Size+2; y += 2 {
		var b strings.Builder
		for x := -2; x < code.Size+2; x++ {
			top, bottom := code.Black(x, y), code.Black(x, y+1)
			switch {
			case top && bottom:
				b.WriteString("█")
			case top:
				b.WriteString("▀")
			case bottom:
				b.WriteString("▄")
			default:
				b.WriteString(" ")
			}
		}
		out = append(out, light.Render(b.String()))
	}
	return strings.Join(out, "\n")
}

func welcomeScreen(w, h, page int, c clock, tag, heading string, lines []string, facts string, social bool) (string, int) {
	foot := keys(keyHint("enter", "continue"), keyHint("s", "socials & QR"), keyHint("q", "quit"))
	if social {
		var tiles []string
		var plain []string
		width := 0
		for _, l := range links {
			tile := lipgloss.JoinVertical(lipgloss.Center, bold(cText, l.name), "", qrCode(l.url))
			plain = append(plain, fg(l.color, padTo(l.name, 10))+fg(cText, l.url))
			if width += lipgloss.Width(tile) + 3; width < w && !ascii {
				tiles = append(tiles, tile, "   ")
			}
		}
		block := strings.Join(plain, "\n")
		if grid := lipgloss.JoinHorizontal(lipgloss.Top, tiles...); len(tiles) > 0 && lipgloss.Height(grid) < h-14 {
			block = lipgloss.JoinVertical(lipgloss.Center, strings.TrimRight(grid, " "), "", block)
		}
		return screen{w: w, h: h, page: page, phase: c.phase(), tag: "Join the Ryoku community", body: block, plain: true,
			foot: keyHint("s / esc", "back")}.render()
	}
	inner := clamp(w-10, 40, 66)
	card := bold(cBrand, heading) + "\n\n" + wrap(cText, strings.Join(lines, " "), inner)
	if facts != "" {
		card += "\n\n" + facts
	}
	block := sty().Border(border()).BorderForeground(cSub).Padding(1, 3).Render(card)
	if h >= 30 {
		var socials []string
		for _, l := range links {
			socials = append(socials, fg(l.color, l.name))
		}
		if tag == "" {
			tag = tagline
		}
		block = lipgloss.JoinVertical(lipgloss.Center, banner(bigRows, 1, c.phase()), "", fg(cSub, tag), "", "", block,
			"", strings.Join(socials, "      "))
		return fit(lipgloss.JoinVertical(lipgloss.Left,
			lipgloss.Place(w, h-2, lipgloss.Center, lipgloss.Center, block), "",
			lipgloss.PlaceHorizontal(w, lipgloss.Center, truncW(foot, w))), w, h), 0
	}
	return screen{w: w, h: h, page: page, phase: c.phase(), tag: tag, body: block, plain: true, foot: foot}.render()
}

func installerView(content string) tea.View {
	v := tea.NewView(content)
	v.AltScreen = true
	if profile > colorprofile.ANSI {
		v.BackgroundColor = cBg
		v.ForegroundColor = cText
	}
	v.WindowTitle = "Ryoku NixOS installer"
	return v
}
