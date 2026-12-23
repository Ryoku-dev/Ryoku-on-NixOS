package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// Nix builds cannot create nested user namespaces. Check the actual packaged
// inputs here without cbGate, which would skip on missing dependencies.
func TestNixCardboxRuntime(t *testing.T) {
	t.Setenv("PATH", "{{bwrapBin}}")
	tools, err := cardboxFind()
	if err != nil {
		t.Fatal(err)
	}
	if tools.host != "{{host}}" {
		t.Fatal("missing packaged card host", tools.host)
	}
	j := cbJob(t, "render")
	j.Weston, j.QtDir, j.Host = tools.weston, tools.qtDir, tools.host
	for _, dir := range []string{j.Sock, j.Card, j.Out} {
		if err := os.Mkdir(dir, 0700); err != nil {
			t.Fatal(err)
		}
	}
	for _, args := range [][]string{cardboxWestonArgs(j), cardboxQmlArgs(j)} {
		loader := false
		for _, path := range cbBinds(args) {
			if path == "/usr" || path == "/nix" || path == "/nix/store" {
				t.Fatal("broad sandbox mount", path)
			}
			if _, err := os.Stat(path); err != nil {
				t.Error(err)
			}
			loader = loader || strings.HasPrefix(filepath.Base(path), "ld-linux-")
		}
		if !loader {
			t.Fatal("no dynamic loader in card sandbox")
		}
	}
	for _, mod := range cardboxModules {
		if _, err := os.Stat(filepath.Join("{{runtime}}/qml", mod)); err != nil {
			t.Error(err)
		}
	}
}
