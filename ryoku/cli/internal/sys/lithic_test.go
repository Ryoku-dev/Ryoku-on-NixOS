package sys

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestLithicPalettePriority(t *testing.T) {
	config, cache := t.TempDir(), t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", config)
	t.Setenv("XDG_CACHE_HOME", cache)
	write := func(root, file, text string) {
		t.Helper()
		dir := filepath.Join(root, "ryoku")
		if err := os.MkdirAll(dir, 0700); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, file), []byte(text), 0600); err != nil {
			t.Fatal(err)
		}
	}
	write(cache, "colors.json", `{"primary":"#123456","onSurfaceVariant":"#abcdef"}`)
	write(config, "shell.json", `{"themePalette":{"primary":"#654321","onSurfaceVariant":"not a color"}}`)
	s := LoadLithicStyle(true)
	if s.Accent != "#654321" || s.Muted != "#abcdef" {
		t.Fatalf("palette = %+v", s)
	}
	write(config, "theme.json", `{"followWallpaper":false}`)
	s = LoadLithicStyle(true)
	if s.Accent != "#654321" || s.Muted != "#a1a8a1" {
		t.Fatalf("fixed palette = %+v", s)
	}
	write(config, "shell.json", `{"themePalette":{"primary":"#nope!!"}}`)
	s = LoadLithicStyle(true)
	if s.Accent != "#b9d4bc" {
		t.Fatalf("invalid palette = %+v", s)
	}
}

func TestLithicPlainAndSafeText(t *testing.T) {
	s := LithicStyle{}
	var b bytes.Buffer
	s.Header(&b, "Hyperion\x1b[31m\n", "NixOS")
	s.Field(&b, "Channel", "unstable-dev\r")
	if strings.ContainsAny(b.String(), "\x1b\r") {
		t.Fatalf("control characters leaked: %q", b.String())
	}
	if !strings.Contains(b.String(), "unstable-dev") {
		t.Fatal(b.String())
	}
	if s.Paint("#123456", "test") != "test" {
		t.Fatal("plain text changed")
	}
	s.Color = true
	if s.Paint("#123456", "test") != "\x1b[38;2;18;52;86mtest\x1b[0m" {
		t.Fatal("incorrect truecolor")
	}
	if s.Paint("invalid", "test") != "test" {
		t.Fatal("invalid color used")
	}
}
