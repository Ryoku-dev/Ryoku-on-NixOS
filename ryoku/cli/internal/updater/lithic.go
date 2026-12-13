package updater

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"

	"ryoku-cli/internal/sys"
)

func hasStatusDetail(args []string) bool {
	for _, arg := range args {
		if arg == "--verbose" || arg == "-v" || arg == "--raw" {
			return true
		}
	}
	return false
}

func printLithicStatus(w io.Writer, style sys.LithicStyle, r statusReport, name string) {
	if name == "" {
		name = "Ryoku"
	}
	style.Header(w, name, "NixOS edition")
	style.Field(w, "Version", orDash(r.Installed))
	style.Field(w, "Channel", orDash(r.Channel))
	style.Field(w, "Backend", "NixOS")
	style.Field(w, "Rollback", "NixOS generations")
	if r.CanUpdate {
		style.Field(w, "Update scope", "Ryoku flake input")
	}
	if r.Available {
		style.Field(w, "Available", orDash(r.Latest))
	}
	fmt.Fprintln(w)
	switch {
	case r.Available:
		fmt.Fprintln(w, "  "+style.Warn("↑")+"  Update available")
		fmt.Fprintln(w, "     "+style.Quiet("ryoku update"))
	case !r.CanUpdate:
		fmt.Fprintln(w, "  "+style.Quiet("·")+"  Local or unavailable update source")
	case r.RevisionVerified:
		fmt.Fprintln(w, "  "+style.Good("✓")+"  You're up to date")
	default:
		fmt.Fprintln(w, "  "+style.Warn("!")+"  Remote revision not verified")
	}
	fmt.Fprintln(w, "     "+style.Quiet("Details: ryoku status --verbose"))
	fmt.Fprintln(w)
}

func localNixChannel() string {
	root := os.Getenv("RYOKU_NIX_FLAKE")
	if root == "" {
		root = "/etc/nixos"
	}
	input := os.Getenv("RYOKU_NIX_INPUT")
	if input == "" {
		input = "ryoku"
	}
	var lock struct {
		Root  string `json:"root"`
		Nodes map[string]struct {
			Inputs   map[string]json.RawMessage `json:"inputs"`
			Original struct {
				Ref  string `json:"ref"`
				Type string `json:"type"`
			} `json:"original"`
		} `json:"nodes"`
	}
	b, err := os.ReadFile(filepath.Join(root, "flake.lock"))
	if err != nil || json.Unmarshal(b, &lock) != nil {
		return nixChannel()
	}
	var node string
	if json.Unmarshal(lock.Nodes[lock.Root].Inputs[input], &node) != nil {
		return nixChannel()
	}
	ref := lock.Nodes[node].Original.Ref
	if ref != "" {
		return ref
	}
	return nixChannel()
}

func printLithicVersion(w io.Writer, style sys.LithicStyle, name, version, channel string) {
	if name == "" {
		name = "Ryoku"
	}
	style.Header(w, strings.TrimSpace(name+" "+version), "NixOS · "+channel)
}

// Child commands retain their terminal, including any sudo prompt.
func nixLithic(operation string) func() {
	if !sys.LithicTerminal() || verboseLog || updateUI() == "hub" {
		return func() {}
	}
	style := sys.Lithic()
	name := ReleaseName()
	if name == "" {
		name = "Ryoku"
	}
	style.Header(os.Stdout, name, operation+" · NixOS")
	old, existed := os.LookupEnv("RYOKU_CLI_LITHIC")
	oldAccent, hadAccent := os.LookupEnv("RYOKU_CLI_ACCENT")
	_ = os.Setenv("RYOKU_CLI_LITHIC", "1")
	_ = os.Setenv("RYOKU_CLI_ACCENT", style.Accent)
	return func() {
		if existed {
			_ = os.Setenv("RYOKU_CLI_LITHIC", old)
		} else {
			_ = os.Unsetenv("RYOKU_CLI_LITHIC")
		}
		if hadAccent {
			_ = os.Setenv("RYOKU_CLI_ACCENT", oldAccent)
		} else {
			_ = os.Unsetenv("RYOKU_CLI_ACCENT")
		}
	}
}
