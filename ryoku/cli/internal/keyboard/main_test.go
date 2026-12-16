package keyboard

import (
	"os"
	"testing"

	"ryoku-cli/internal/testenv"
)

// TestMain runs the package's tests off this machine (see testenv.Run).
func TestMain(m *testing.M) {
	os.Setenv("RYOKU_UPDATE_BACKEND", "pacman")
	os.Exit(testenv.Run(m))
}
