package updater

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"ryoku-cli/internal/sys"
)

func TestLithicStatusStates(t *testing.T) {
	for _, tc := range []struct {
		report       statusReport
		want, absent string
	}{
		{statusReport{Installed: "2.0.0", Channel: "unstable-dev", CanUpdate: true}, "No updates reported", "Update available"},
		{statusReport{Installed: "2.0.0", Latest: "2.0.1", Available: true, CanUpdate: true}, "2.0.1", "No updates reported"},
		{statusReport{Installed: "2.0.0"}, "Local or unavailable update source", "No updates reported"},
	} {
		var b bytes.Buffer
		printLithicStatus(&b, sys.LithicStyle{}, tc.report, "Hyperion")
		if !strings.Contains(b.String(), tc.want) || strings.Contains(b.String(), tc.absent) || strings.Contains(b.String(), "/nix/store") {
			t.Fatalf("status: %q", b.String())
		}
	}
}

func TestLithicVersionChannelIsLocal(t *testing.T) {
	root := t.TempDir()
	t.Setenv("RYOKU_NIX_FLAKE", root)
	t.Setenv("RYOKU_NIX_INPUT", "custom")
	t.Setenv("RYOKU_NIX_CHANNEL", "nix")
	if localNixChannel() != "nix" {
		t.Fatal("missing lock fallback")
	}
	data := `{"root":"root","nodes":{"root":{"inputs":{"custom":"ryoku_2"}},"ryoku_2":{"original":{"ref":"unstable-dev","type":"github"}}}}`
	if err := os.WriteFile(filepath.Join(root, "flake.lock"), []byte(data), 0600); err != nil {
		t.Fatal(err)
	}
	if localNixChannel() != "unstable-dev" {
		t.Fatal("wrong lock channel")
	}
}
