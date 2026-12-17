package main

import (
	"errors"
	"path/filepath"
	"testing"
)

// the machine running the tests may follow any channel
func init() { onUnstable = func() bool { return false } }

func TestUnstableMachinesReadTheUnstableStore(t *testing.T) {
	setTransactionXDG(t)
	t.Setenv("RYOSTORE_REVAMPED_BASE", "")
	stable := newCatalogCache()
	onUnstable = func() bool { return true }
	defer func() { onUnstable = func() bool { return false } }()

	store := newCatalogCache()
	if store.base != unstableCatalogBase || store.fallback != defaultCatalogBase {
		t.Errorf("base %q, fallback %q", store.base, store.fallback)
	}
	if store.dir == stable.dir {
		t.Error("the two branches share a cache")
	}
	if officialStoreName() != "Ryostore (unstable)" || !officialSourceURL(unstableCatalogBase) {
		t.Error("the unstable branch is not shown as the official store")
	}
	t.Setenv("RYOSTORE_REVAMPED_BASE", "https://example.test/mine")
	if got := catalogBase(); got != "https://example.test/mine" {
		t.Errorf("an override lost to the channel: %q", got)
	}
}

func TestStoreChannelSelection(t *testing.T) {
	cases := []struct {
		name    string
		nixos   bool
		channel string
		err     error
		want    bool
	}{
		{"nixos rolling main", true, "", nil, true},
		{"stable Arch", false, "{\"channel\":\"main\",\"stable\":true}", nil, false},
		{"unstable Arch", false, "{\"channel\":\"unstable-dev\",\"stable\":false}", nil, true},
		{"unknown channel", false, "", errors.New("unavailable"), false},
		{"malformed channel", false, "invalid", nil, false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := usesUnstableStore(tc.nixos, func() ([]byte, error) {
				if tc.nixos {
					t.Fatal("NixOS should not depend on the CLI channel name")
				}
				return []byte(tc.channel), tc.err
			})
			if got != tc.want {
				t.Fatalf("unstable = %v, want %v", got, tc.want)
			}
		})
	}
}

func TestRollingStoreMigratesRetiredOfficialOverride(t *testing.T) {
	setTransactionXDG(t)
	t.Setenv("RYOSTORE_REVAMPED_BASE", "")
	onUnstable = func() bool { return true }
	defer func() { onUnstable = func() bool { return false } }()
	path := filepath.Join(configHome(), "ryoku", "ryostore-revamped-base")
	writeShellTestFile(t, path, "https://raw.githubusercontent.com/ryoku-dev/ryostore-revamped/main/\n", 0o644)
	if got := catalogBase(); got != unstableCatalogBase {
		t.Fatalf("legacy base = %q", got)
	}
	t.Setenv("RYOSTORE_REVAMPED_BASE", "https://raw.githubusercontent.com/Ryoku-dev/ryostore/main")
	if got := catalogBase(); got != defaultCatalogBase {
		t.Fatalf("explicit stable source = %q", got)
	}
	t.Setenv("RYOSTORE_REVAMPED_BASE", "https://raw.githubusercontent.com/someone/ryostore-revamped/main")
	if got := catalogBase(); got != "https://raw.githubusercontent.com/someone/ryostore-revamped/main" {
		t.Fatalf("custom source = %q", got)
	}
}
