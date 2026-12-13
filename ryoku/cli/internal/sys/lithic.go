package sys

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

type LithicStyle struct {
	Color                     bool
	Accent, Muted, Error, Ink string
}

func LithicTerminal() bool {
	return StdoutIsTTY() && os.Getenv("TERM") != "dumb" && os.Getenv("RYOKU_CLI_PLAIN") != "1"
}

func readPaletteFile(path string, dst any) {
	f, err := os.Open(path)
	if err != nil {
		return
	}
	defer f.Close()
	_ = json.NewDecoder(io.LimitReader(f, 256<<10)).Decode(dst)
}

func paletteColor(s string) bool {
	if len(s) != 7 || s[0] != '#' {
		return false
	}
	_, err := strconv.ParseUint(s[1:], 16, 24)
	return err == nil
}

func LoadLithicStyle(color bool) LithicStyle {
	config, _ := os.UserConfigDir()
	cache, _ := os.UserCacheDir()
	var shell struct {
		ThemePalette map[string]string `json:"themePalette"`
	}
	var theme struct {
		FollowWallpaper *bool `json:"followWallpaper"`
	}
	wall := map[string]string{}
	if config != "" {
		readPaletteFile(filepath.Join(config, "ryoku", "shell.json"), &shell)
		readPaletteFile(filepath.Join(config, "ryoku", "theme.json"), &theme)
	}
	if cache != "" && (theme.FollowWallpaper == nil || *theme.FollowWallpaper) {
		readPaletteFile(filepath.Join(cache, "ryoku", "colors.json"), &wall)
	}
	role := func(key, fallback string) string {
		for _, candidate := range []string{shell.ThemePalette[key], wall[key]} {
			if paletteColor(candidate) {
				return candidate
			}
		}
		return fallback
	}
	return LithicStyle{Color: color, Accent: role("primary", "#b9d4bc"), Muted: role("onSurfaceVariant", "#a1a8a1"), Error: role("error", "#e06c75"), Ink: role("onSurface", "#e2e2e2")}
}

func Lithic() LithicStyle {
	_, noColor := os.LookupEnv("NO_COLOR")
	return LoadLithicStyle(LithicTerminal() && !noColor)
}

func (s LithicStyle) Paint(hex, text string) string {
	if !s.Color || !paletteColor(hex) || text == "" {
		return text
	}
	n, _ := strconv.ParseUint(hex[1:], 16, 24)
	return fmt.Sprintf("\x1b[38;2;%d;%d;%dm%s\x1b[0m", n>>16, (n>>8)&255, n&255, text)
}

func (s LithicStyle) Bold(text string) string {
	if !s.Color {
		return text
	}
	return "\x1b[1m" + text + "\x1b[0m"
}

func (s LithicStyle) Heading(text string) string { return s.Bold(s.Paint(s.Accent, text)) }
func (s LithicStyle) Quiet(text string) string {
	if !s.Color {
		return text
	}
	return s.Paint(s.Muted, "\x1b[2m"+text)
}
func (s LithicStyle) Good(text string) string { return s.Paint("#98c379", text) }
func (s LithicStyle) Warn(text string) string { return s.Paint("#e5b567", text) }
func (s LithicStyle) Bad(text string) string  { return s.Paint(s.Error, text) }

func CleanTerminalText(text string) string {
	return strings.Map(func(r rune) rune {
		if unicode.IsControl(r) || unicode.Is(unicode.Cf, r) {
			return -1
		}
		return r
	}, text)
}

func (s LithicStyle) Header(w io.Writer, name, detail string) {
	fmt.Fprintln(w)
	fmt.Fprintln(w, "  "+s.Heading("緑  "+CleanTerminalText(name)))
	if detail != "" {
		fmt.Fprintln(w, "      "+s.Quiet(CleanTerminalText(detail)))
	}
}

func (s LithicStyle) Field(w io.Writer, label, value string) {
	label, value = CleanTerminalText(label), CleanTerminalText(value)
	gap := max(1, 14-utf8.RuneCountInString(label))
	indent := "  " + strings.Repeat(" ", utf8.RuneCountInString(label)+gap)
	wrapped := Wrap(value, TermWidth()-1, indent)
	fmt.Fprintln(w, "  "+s.Quiet(label)+strings.Repeat(" ", gap)+s.Paint(s.Ink, strings.TrimPrefix(wrapped, indent)))
}

func (s LithicStyle) Command(w io.Writer, name, description string) {
	gap := max(1, 14-utf8.RuneCountInString(name))
	indent := "  " + strings.Repeat(" ", utf8.RuneCountInString(name)+gap)
	wrapped := Wrap(CleanTerminalText(description), TermWidth()-1, indent)
	fmt.Fprintln(w, "  "+s.Paint(s.Ink, CleanTerminalText(name))+strings.Repeat(" ", gap)+s.Quiet(strings.TrimPrefix(wrapped, indent)))
}

func (s LithicStyle) Step(w io.Writer, text string) {
	fmt.Fprintln(w, "  "+s.Paint(s.Accent, "›")+" "+CleanTerminalText(text))
}
