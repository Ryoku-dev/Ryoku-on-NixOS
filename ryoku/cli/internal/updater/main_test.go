package updater

import (
	"os"
	"testing"

	"ryoku-cli/internal/testenv"
)

// Every test in this package runs off this machine (see testenv.Run): the
// run-state, the answer and secret channels and the update log all live in its
// throwaway runtime and state dirs, and a test reaching the developer's real
// ones leaves the Hub showing a phantom update.
func TestMain(m *testing.M) {
	os.Setenv("RYOKU_UPDATE_UI", "")
	// Materialize also seeds the account: its sources stay off the machine too.
	share, err := os.MkdirTemp("", "ryoku-updater-share-")
	if err != nil {
		panic(err)
	}
<<<<<<< port (migration/single-branch)
	os.Setenv("XDG_RUNTIME_DIR", dir)
	os.Setenv("XDG_STATE_HOME", dir)
	os.Setenv("RYOKU_UPDATE_UI", "")

	// NixOS has its own update backend. Unit tests exercise the shared pacman
	// implementation unless a test explicitly overrides it.
	oldBackend, hadBackend := os.LookupEnv("RYOKU_UPDATE_BACKEND")
	os.Setenv("RYOKU_UPDATE_BACKEND", "pacman")

	// Materialize also seeds the account, and HOME is the developer's here
	os.Setenv("RYOKU_SHARE_ROOT", dir)
	os.Unsetenv("RYOKU_SYSTEM_RICES_DIR")
	accountRepo = func() string { return "" }
	code := m.Run()

	if hadBackend {
		os.Setenv("RYOKU_UPDATE_BACKEND", oldBackend)
	} else {
		os.Unsetenv("RYOKU_UPDATE_BACKEND")
	}
	os.RemoveAll(dir)
=======
	os.Setenv("RYOKU_SHARE_ROOT", share)
	os.Unsetenv("RYOKU_SYSTEM_RICES_DIR")
	accountRepo = func() string { return "" }
	// the real hook would run the installed ryoku-hub against the session
	reapplyIconTheme = func(string) error { return nil }
	code := testenv.Run(m)
	os.RemoveAll(share)
>>>>>>> upstream Ryoku 2.0.0 (0504f31)
	os.Exit(code)
}
