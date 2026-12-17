package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

type barProviderFixture struct {
	cache  *Cache
	entry  ProductEntry
	scene  []byte
	server *httptest.Server
}

// barStyleByID finds a catalogue row without pinning the order of the shipped
// built-ins ahead of it.
func barStyleByID(items []Item, id string) *Item {
	for i := range items {
		if items[i].ID == id {
			return &items[i]
		}
	}
	return nil
}

func TestBuiltinBarStyleInheritsRegistryPresentation(t *testing.T) {
	item := builtinBarStyles()[0]
	item.ID = "chroma"
	item.Name = "Chroma"
	item.Installed = true
	item.Metadata = map[string]any{"scene": "Scene.qml", "core": true}

	entry := ProductEntry{
		ID: "chroma", Path: "barstyles/chroma", Author: "aethctl",
		Preview: "assets/preview.png", PreviewRaw: "assets/preview-raw.png",
		Screenshots: []string{"assets/detail.png"}, Accent: "#9bd8f5", Surface: "#10191f",
		Upstream: "https://example.invalid/chroma", Discord: "https://example.invalid/discord",
	}
	mergeBuiltinBarStylePresentation(&item, "https://store.example", entry)

	if item.Art != "https://store.example/barstyles/chroma/assets/preview.png" {
		t.Fatalf("art = %q", item.Art)
	}
	if item.ArtRaw != "https://store.example/barstyles/chroma/assets/preview-raw.png" {
		t.Fatalf("artRaw = %q", item.ArtRaw)
	}
	if len(item.Screenshots) != 1 || item.Screenshots[0] != "https://store.example/barstyles/chroma/assets/detail.png" {
		t.Fatalf("screenshots = %#v", item.Screenshots)
	}
	if item.Author != "aethctl" || item.Accent != "#9bd8f5" || item.Surface != "#10191f" {
		t.Fatalf("presentation metadata = %+v", item)
	}
	if !item.Installed || item.Metadata["core"] != true {
		t.Fatalf("builtin ownership was lost: %+v", item)
	}
}

func newBarProviderFixture(t *testing.T) barProviderFixture {
	t.Helper()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(t.TempDir(), "config"))
	t.Setenv("XDG_DATA_HOME", filepath.Join(t.TempDir(), "data"))
	t.Setenv("XDG_STATE_HOME", filepath.Join(t.TempDir(), "state"))
	previousPatch := barStyleShellPatch
	barStyleShellPatch = func(string) error { return errors.New("shell unavailable in test") }
	t.Cleanup(func() { barStyleShellPatch = previousPatch })
	t.Setenv("XDG_CACHE_HOME", filepath.Join(t.TempDir(), "cache"))

	scene := []byte("import QtQuick\nItem { property string marker: \"testbar-v1\" }\n")
	sceneHash := sha256.Sum256(scene)
	manifest := ProductManifest{
		Schema: 1, ID: "testbar", Category: "barstyles", Version: "1.0.0",
		Destination: "ryoku/barstyles/testbar",
		Shell:       &ShellManifest{Entry: "Scene.qml", FrameHost: "each", StandaloneBar: true},
		Files: []ProductFile{{
			Source: "Scene.qml", Destination: "Scene.qml", Mode: "0644",
			Size: int64(len(scene)), SHA256: fmt.Sprintf("%x", sceneHash), Install: true,
		}},
	}
	manifestRaw, err := json.Marshal(manifest)
	if err != nil {
		t.Fatal(err)
	}
	manifestDigest := sha256.Sum256(manifestRaw)
	entry := ProductEntry{
		ID: "testbar", Name: "Obi", Version: "1.0.0", Path: "barstyles/testbar",
		Author: "Ryoku Team", Summary: "Floating sash", Description: "A complete bar scene.",
		Tags: []string{"top"}, Accent: "#b86b5f", Surface: "#11100f",
		Preview: "assets/preview.webp", Screenshots: []string{}, Manifest: "manifest.json",
		ManifestSHA256: fmt.Sprintf("%x", manifestDigest),
	}
	registryRaw, err := json.Marshal(map[string]any{"schema": 1, "barstyles": []ProductEntry{entry}})
	if err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/barstyles/registry.json":
			_, _ = w.Write(registryRaw)
		case "/barstyles/testbar/manifest.json":
			_, _ = w.Write(manifestRaw)
		case "/barstyles/testbar/Scene.qml":
			_, _ = w.Write(scene)
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(server.Close)
	return barProviderFixture{
		entry: entry, scene: scene, server: server,
		cache: &Cache{client: server.Client(), base: server.URL, dir: t.TempDir(), memo: map[string]memoEntry{}},
	}
}

func TestBarProviderUsesRegistryReceiptsAndDerivedIndex(t *testing.T) {
	fixture := newBarProviderFixture(t)
	config := filepath.Join(configHome(), "ryoku", "shell.json")
	if err := os.MkdirAll(filepath.Dir(config), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(config, []byte("{\"barStyle\":\"testbar\",\"keep\":true}\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	provider := barProvider{cache: fixture.cache, shellConfig: config}

	items, _, err := provider.Load(context.Background(), false)
	if err != nil {
		t.Fatal(err)
	}
	sumi := barStyleByID(items, "sumi")
	if len(items) != len(builtinBarStyles())+1 || sumi == nil || !sumi.Installed || !sumi.Active {
		t.Fatalf("initial items = %+v", items)
	}
	if orpheus := barStyleByID(items, "orpheus"); orpheus == nil || orpheus.Active {
		t.Fatalf("an uninstalled selection must not mark Orpheus active: %+v", orpheus)
	}
	if testbar := barStyleByID(items, "testbar"); testbar == nil || testbar.Installed || testbar.Active {
		t.Fatalf("initial external item = %+v", testbar)
	}

	if err := provider.Install(context.Background(), "testbar"); err != nil {
		t.Fatal(err)
	}
	dst, _, err := productDestination("barstyles", "testbar")
	if err != nil {
		t.Fatal(err)
	}
	installed, err := readReceipt("barstyles", "testbar")
	if err != nil {
		t.Fatal(err)
	}
	if err := verifyShellBundle(filepath.Join(dst, shellBundleName), installed, ""); err != nil {
		t.Fatal(err)
	}
	var rows []barStyleIndexRow
	if raw, err := os.ReadFile(barStyleIndexPath()); err != nil {
		t.Fatal(err)
	} else if err := json.Unmarshal(raw, &rows); err != nil {
		t.Fatal(err)
	}
	wantRow := barStyleIndexRow{ID: "testbar", Version: "1.0.0", Scene: "Scene.qml"}
	receipt, err := readReceipt("barstyles", "testbar")
	if err != nil {
		t.Fatal(err)
	}
	wantRow.View = barStyleViews.path("testbar", receipt)
	if len(rows) != 1 || rows[0] != wantRow {
		t.Fatalf("installed index = %+v", rows)
	}
	viewPath := filepath.Join(storeStateDir(), filepath.FromSlash(rows[0].View))
	if body, err := os.ReadFile(filepath.Join(viewPath, "Scene.qml")); err != nil || string(body) != string(fixture.scene) {
		t.Fatalf("versioned view scene = %q, err=%v", body, err)
	}

	items, _, err = provider.Load(context.Background(), false)
	if err != nil {
		t.Fatal(err)
	}
	if testbar := barStyleByID(items, "testbar"); testbar == nil || !testbar.Installed || !testbar.Active {
		t.Fatalf("installed item = %+v", testbar)
	}

	if err := provider.Remove(context.Background(), "testbar"); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(dst); !os.IsNotExist(err) {
		t.Fatalf("removed destination still exists: %v", err)
	}
	if raw, err := os.ReadFile(barStyleIndexPath()); err != nil {
		t.Fatal(err)
	} else if string(raw) != "[]\n" {
		t.Fatalf("removed index = %q", raw)
	}
	var shell map[string]any
	if raw, err := os.ReadFile(config); err != nil {
		t.Fatal(err)
	} else if err := json.Unmarshal(raw, &shell); err != nil {
		t.Fatal(err)
	}
	if shell["barStyle"] != shellFallbackID || shell["keep"] != true {
		t.Fatalf("fallback config = %#v", shell)
	}
}

func TestBarProviderKeepsReceiptOwnedStyleUsableOffline(t *testing.T) {
	fixture := newBarProviderFixture(t)
	config := filepath.Join(configHome(), "ryoku", "shell.json")
	if err := os.MkdirAll(filepath.Dir(config), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(config, []byte("{\"barStyle\":\"testbar\"}\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	provider := barProvider{cache: fixture.cache, shellConfig: config}
	if err := provider.Install(context.Background(), "testbar"); err != nil {
		t.Fatal(err)
	}

	fixture.server.Close()
	provider.cache = &Cache{
		client: fixture.server.Client(),
		base:   fixture.server.URL,
		dir:    t.TempDir(),
		memo:   map[string]memoEntry{},
	}
	items, state, err := provider.Load(context.Background(), false)
	if err != nil {
		t.Fatalf("offline load: %v", err)
	}
	if !state.Offline {
		t.Fatal("cold offline load was not marked offline")
	}
	if testbar := barStyleByID(items, "testbar"); len(items) != len(builtinBarStyles())+1 || testbar == nil || !testbar.Installed || !testbar.Active {
		t.Fatalf("offline items = %+v", items)
	}
	if err := provider.Remove(context.Background(), "testbar"); err != nil {
		t.Fatalf("offline remove: %v", err)
	}
	if raw, err := os.ReadFile(barStyleIndexPath()); err != nil || string(raw) != "[]\n" {
		t.Fatalf("offline removal index = %q, err=%v", raw, err)
	}
}

func TestBarProviderReadyRecoveryPublishesIndexAndFallback(t *testing.T) {
	fixture := newBarProviderFixture(t)
	config := filepath.Join(configHome(), "ryoku", "shell.json")
	if err := os.MkdirAll(filepath.Dir(config), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(config, []byte("{\"barStyle\":\"testbar\",\"keep\":true}\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	provider := barProvider{cache: fixture.cache, shellConfig: config}
	if err := provider.Install(context.Background(), "testbar"); err != nil {
		t.Fatal(err)
	}

	previousCheckpoint := productTransactionCheckpoint
	productTransactionCheckpoint = func(phase string) error {
		if phase == "ready" {
			return errProductTransactionInterrupted
		}
		return nil
	}
	if err := provider.Remove(context.Background(), "testbar"); !errors.Is(err, errProductTransactionInterrupted) {
		t.Fatalf("ready interruption = %v", err)
	}
	productTransactionCheckpoint = previousCheckpoint
	t.Cleanup(func() { productTransactionCheckpoint = previousCheckpoint })

	if err := recoverStoreTransactions(); err != nil {
		t.Fatal(err)
	}
	if raw, err := os.ReadFile(barStyleIndexPath()); err != nil || string(raw) != "[]\n" {
		t.Fatalf("recovered index = %q, err=%v", raw, err)
	}
	var shell map[string]any
	if raw, err := os.ReadFile(config); err != nil {
		t.Fatal(err)
	} else if err := json.Unmarshal(raw, &shell); err != nil {
		t.Fatal(err)
	}
	if shell["barStyle"] != shellFallbackID || shell["keep"] != true {
		t.Fatalf("recovered fallback = %#v", shell)
	}
}

func TestBarProviderLoadRecoversInterruptedTransaction(t *testing.T) {
	fixture := newBarProviderFixture(t)
	provider := barProvider{cache: fixture.cache, shellConfig: defaultShellConfigPath()}
	previousCheckpoint := productTransactionCheckpoint
	productTransactionCheckpoint = func(phase string) error {
		if phase == "install-published" {
			return errProductTransactionInterrupted
		}
		return nil
	}
	if err := provider.Install(context.Background(), "testbar"); !errors.Is(err, errProductTransactionInterrupted) {
		t.Fatalf("interrupted install = %v", err)
	}
	productTransactionCheckpoint = previousCheckpoint
	defer func() { productTransactionCheckpoint = previousCheckpoint }()

	items, _, err := provider.Load(context.Background(), false)
	if err != nil {
		t.Fatal(err)
	}
	if testbar := barStyleByID(items, "testbar"); len(items) != len(builtinBarStyles())+1 || testbar == nil || testbar.Installed {
		t.Fatalf("catalog after recovery = %+v", items)
	}
	destination, _, err := productDestination("barstyles", "testbar")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Lstat(destination); !os.IsNotExist(err) {
		t.Fatalf("interrupted destination remains: %v", err)
	}
	if raw, err := os.ReadFile(barStyleIndexPath()); err != nil || string(raw) != "[]\n" {
		t.Fatalf("recovered index = %q, err=%v", raw, err)
	}
}

func TestBarProviderIgnoresCatalogueDuplicateShima(t *testing.T) {
	fixture := newBarProviderFixture(t)
	runtimeDir := t.TempDir()
	if err := os.WriteFile(filepath.Join(runtimeDir, "ryoku-shima"), []byte("#!/bin/sh\n"), 0o700); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", runtimeDir)
	registryShima := fixture.entry
	registryShima.ID = "iris"
	registryShima.Name = "Nonfunctional metadata-only Shima"
	registryShima.Path = "barstyles/iris"
	registryShima.DownloadPaused = true
	fixture.server.Config.Handler = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/barstyles/registry.json" {
			_ = json.NewEncoder(w).Encode(map[string]any{
				"schema": 1, "barstyles": []ProductEntry{fixture.entry, registryShima},
			})
			return
		}
		http.NotFound(w, r)
	})
	provider := barProvider{cache: fixture.cache, shellConfig: defaultShellConfigPath()}
	items, _, err := provider.Load(context.Background(), true)
	if err != nil {
		t.Fatal(err)
	}
	count := 0
	for _, item := range items {
		if item.ID != "iris" {
			continue
		}
		count++
		if !item.Installed || item.Metadata["core"] != true || item.Name != "Shima" {
			t.Fatalf("registry replaced the native Shima: %+v", item)
		}
	}
	if count != 1 {
		t.Fatalf("expected one native Shima, got %d", count)
	}
	if err := provider.Install(context.Background(), "iris"); err == nil {
		t.Fatal("native Shima unexpectedly accepted a store install")
	}
	if err := provider.Remove(context.Background(), "iris"); err == nil {
		t.Fatal("native Shima unexpectedly accepted a store removal")
	}
}

func TestBarProviderRefusesBuiltinRemoval(t *testing.T) {
	if err := (barProvider{}).Remove(context.Background(), "sumi"); err == nil {
		t.Fatal("built-in Sumi was removable")
	}
}

func TestBarProviderRefusesOrpheusInstallAndRemoval(t *testing.T) {
	provider := barProvider{}
	if err := provider.Install(context.Background(), "orpheus"); err == nil {
		t.Fatal("built-in Orpheus was installable")
	}
	if err := provider.Remove(context.Background(), "orpheus"); err == nil {
		t.Fatal("built-in Orpheus was removable")
	}
}

func TestBarProviderDerivedStateRollsBackWithProduct(t *testing.T) {
	fixture := newBarProviderFixture(t)
	provider := barProvider{cache: fixture.cache, shellConfig: defaultShellConfigPath()}
	previousCheckpoint := productTransactionCheckpoint
	productTransactionCheckpoint = func(phase string) error {
		if phase == "derived-state" {
			return errors.New("injected derived-state failure")
		}
		return nil
	}
	defer func() { productTransactionCheckpoint = previousCheckpoint }()

	if err := provider.Install(context.Background(), "testbar"); err == nil {
		t.Fatal("install accepted derived-state failure")
	}
	if _, err := readReceipt("barstyles", "testbar"); !os.IsNotExist(err) {
		t.Fatalf("rolled-back receipt remains: %v", err)
	}
	if raw, err := os.ReadFile(barStyleIndexPath()); err != nil || string(raw) != "[]\n" {
		t.Fatalf("rolled-back index = %q, err=%v", raw, err)
	}
}

func TestBarProviderReadyRecoveryPreservesNewerSelection(t *testing.T) {
	fixture := newBarProviderFixture(t)
	provider := barProvider{cache: fixture.cache, shellConfig: defaultShellConfigPath()}
	ctx := context.Background()
	if err := provider.Install(ctx, "testbar"); err != nil {
		t.Fatal(err)
	}
	if err := setBarStyleSelection(provider.shellConfig, "testbar"); err != nil {
		t.Fatal(err)
	}

	previousCheckpoint := productTransactionCheckpoint
	productTransactionCheckpoint = func(phase string) error {
		if phase == "ready" {
			return errProductTransactionInterrupted
		}
		return nil
	}
	if err := provider.Remove(ctx, "testbar"); !errors.Is(err, errProductTransactionInterrupted) {
		t.Fatalf("interrupted removal error = %v", err)
	}
	productTransactionCheckpoint = previousCheckpoint
	defer func() { productTransactionCheckpoint = previousCheckpoint }()

	if err := atomicWrite(barStyleIndexPath(), []byte("[{\"id\":\"testbar\"}]\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := writeBarStyleSelection(provider.shellConfig, "nacre"); err != nil {
		t.Fatal(err)
	}
	if err := recoverStoreTransactions(); err != nil {
		t.Fatal(err)
	}
	if raw, err := os.ReadFile(barStyleIndexPath()); err != nil || string(raw) != "[]\n" {
		t.Fatalf("recovered index = %q, err=%v", raw, err)
	}
	if active := readBarStyleSelection(provider.shellConfig); active != "nacre" {
		t.Fatalf("recovered active style = %q", active)
	}
	var shell map[string]any
	if raw, err := os.ReadFile(provider.shellConfig); err != nil {
		t.Fatal(err)
	} else if err := json.Unmarshal(raw, &shell); err != nil {
		t.Fatal(err)
	}
	if _, present := shell[barStyleTransactionKey]; present {
		t.Fatalf("recovered settings retain transaction marker: %#v", shell)
	}
}

func TestBarProviderRemovalRollbackRestoresOwnedSelection(t *testing.T) {
	fixture := newBarProviderFixture(t)
	provider := barProvider{cache: fixture.cache, shellConfig: defaultShellConfigPath()}
	ctx := context.Background()
	if err := provider.Install(ctx, "testbar"); err != nil {
		t.Fatal(err)
	}
	if err := setBarStyleSelection(provider.shellConfig, "testbar"); err != nil {
		t.Fatal(err)
	}
	previousCheckpoint := productTransactionCheckpoint
	productTransactionCheckpoint = func(phase string) error {
		if phase == "derived-state" {
			return errors.New("injected derived-state failure")
		}
		return nil
	}
	defer func() { productTransactionCheckpoint = previousCheckpoint }()

	if err := provider.Remove(ctx, "testbar"); err == nil {
		t.Fatal("removal accepted derived-state failure")
	}
	if _, err := readReceipt("barstyles", "testbar"); err != nil {
		t.Fatalf("rolled-back receipt: %v", err)
	}
	if active := readBarStyleSelection(provider.shellConfig); active != "testbar" {
		t.Fatalf("rolled-back active style = %q", active)
	}
	var shell map[string]any
	if raw, err := os.ReadFile(provider.shellConfig); err != nil {
		t.Fatal(err)
	} else if err := json.Unmarshal(raw, &shell); err != nil {
		t.Fatal(err)
	}
	if _, present := shell[barStyleTransactionKey]; present {
		t.Fatalf("rolled-back settings retain transaction marker: %#v", shell)
	}
}

func TestBarStyleViewSnapshotIsImmutable(t *testing.T) {
	fixture := newBarProviderFixture(t)
	provider := barProvider{cache: fixture.cache, shellConfig: defaultShellConfigPath()}
	if err := provider.Install(context.Background(), "testbar"); err != nil {
		t.Fatal(err)
	}
	var rows []barStyleIndexRow
	if raw, err := os.ReadFile(barStyleIndexPath()); err != nil {
		t.Fatal(err)
	} else if err := json.Unmarshal(raw, &rows); err != nil {
		t.Fatal(err)
	}
	if len(rows) != 1 {
		t.Fatalf("installed index = %+v", rows)
	}
	viewScene := filepath.Join(storeStateDir(), filepath.FromSlash(rows[0].View), "Scene.qml")
	destination, _, err := productDestination("barstyles", "testbar")
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(destination, shellBundleName), []byte("mutated"), 0o644); err != nil {
		t.Fatal(err)
	}
	if raw, err := os.ReadFile(viewScene); err != nil || string(raw) != string(fixture.scene) {
		t.Fatalf("immutable view changed with destination: %q, err=%v", raw, err)
	}
}

func TestBarStyleViewRebuildsCorruptSnapshot(t *testing.T) {
	fixture := newBarProviderFixture(t)
	provider := barProvider{cache: fixture.cache, shellConfig: defaultShellConfigPath()}
	if err := provider.Install(context.Background(), "testbar"); err != nil {
		t.Fatal(err)
	}
	var rows []barStyleIndexRow
	if raw, err := os.ReadFile(barStyleIndexPath()); err != nil {
		t.Fatal(err)
	} else if err := json.Unmarshal(raw, &rows); err != nil {
		t.Fatal(err)
	}
	viewScene := filepath.Join(storeStateDir(), filepath.FromSlash(rows[0].View), "Scene.qml")
	if err := os.WriteFile(viewScene, make([]byte, len(fixture.scene)), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, _, err := provider.Load(context.Background(), false); err != nil {
		t.Fatal(err)
	}
	if raw, err := os.ReadFile(viewScene); err != nil || string(raw) != string(fixture.scene) {
		t.Fatalf("corrupt view was not rebuilt: %q, err=%v", raw, err)
	}
}

// The catalogue snapshot is only rebuilt on demand, so changed built-in text or
// resource tiers must invalidate it instead of leaving stale cards in the Hub.
func TestSnapshotStaleBuiltins(t *testing.T) {
	encode := func(items []Item) []byte {
		data, err := json.Marshal(Catalog{Items: items})
		if err != nil {
			t.Fatal(err)
		}
		return data
	}
	current := builtinBarStyles()
	if snapshotStaleBuiltins(encode(current)) {
		t.Error("a snapshot of the shipped built-ins reads as stale")
	}
	withoutChroma := make([]Item, 0, len(current))
	for _, item := range current {
		if item.ID != "chroma" {
			withoutChroma = append(withoutChroma, item)
		}
	}
	if !snapshotStaleBuiltins(encode(withoutChroma)) {
		t.Error("snapshot missing Chroma must be refreshed")
	}
	renamed := builtinBarStyles()
	for i := range renamed {
		if renamed[i].ID == "iris" {
			renamed[i].Name = "iRiS"
		}
	}
	if !snapshotStaleBuiltins(encode(renamed)) {
		t.Error("a snapshot naming a built-in differently must be rebuilt")
	}
	oldShimaCredits := builtinBarStyles()
	for i := range oldShimaCredits {
		if oldShimaCredits[i].ID == "iris" {
			oldShimaCredits[i].Author = "snowarch"
		}
	}
	if !snapshotStaleBuiltins(encode(oldShimaCredits)) {
		t.Error("a snapshot with previous Shima credits must be rebuilt")
	}
	retiered := builtinBarStyles()
	for i := range retiered {
		if retiered[i].ID == "orpheus" {
			retiered[i].Metadata["resourceTier"] = "heavy"
		}
	}
	if !snapshotStaleBuiltins(encode(retiered)) {
		t.Error("a snapshot with an old built-in resource tier must be rebuilt")
	}
	store := []Item{{ID: "nacre", Category: "barstyles", Name: "Nacre"}}
	if snapshotStaleBuiltins(encode(append(current, store...))) {
		t.Error("store styles must not make a snapshot stale")
	}
	if snapshotStaleBuiltins([]byte(`not json`)) {
		t.Error("an unreadable snapshot must not be treated as stale")
	}
}

func TestBarCatalogBuiltinWinsRegistryCollision(t *testing.T) {
	fixture := newBarProviderFixture(t)
	fixture.server.Config.Handler = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		entry := fixture.entry
		entry.ID = "chroma"
		entry.Path = "barstyles/chroma"
		json.NewEncoder(w).Encode(map[string]any{"schema": 1, "barstyles": []ProductEntry{entry}})
	})
	provider := barProvider{cache: fixture.cache, shellConfig: filepath.Join(configHome(), "ryoku", "shell.json")}
	items, _, err := provider.Load(context.Background(), false)
	if err != nil {
		t.Fatal(err)
	}
	count := 0
	for _, item := range items {
		if item.ID == "chroma" {
			count++
			if item.Metadata["core"] != true {
				t.Fatal("external copy replaced builtin")
			}
		}
	}
	if count != 1 {
		t.Fatalf("Chroma rows: %d", count)
	}
}

func TestChromaBuiltinProtection(t *testing.T) {
	provider := barProvider{}

	for _, action := range []struct {
		name string
		run  func(context.Context, string) error
	}{
		{"install", provider.Install},
		{"remove", provider.Remove},
	} {
		t.Run(action.name, func(t *testing.T) {
			if err := action.run(context.Background(), "chroma"); err == nil {
				t.Fatal("Chroma must remain a protected built-in")
			}
		})
	}
}

func TestSnapshotStaleBuiltinsIgnoresUnrelatedCatalogues(t *testing.T) {
	catalog := Catalog{
		Categories: []Category{{ID: "rices"}},
		Items:      []Item{{ID: "nord", Category: "rices"}},
	}

	data, err := json.Marshal(catalog)
	if err != nil {
		t.Fatal(err)
	}

	if snapshotStaleBuiltins(data) {
		t.Fatal("an unrelated catalogue must remain cacheable")
	}
}

func TestSnapshotStaleBuiltinsRefreshesMissingBarStyles(t *testing.T) {
	catalog := Catalog{
		Categories: []Category{{ID: "barstyles"}},
	}

	data, err := json.Marshal(catalog)
	if err != nil {
		t.Fatal(err)
	}

	if !snapshotStaleBuiltins(data) {
		t.Fatal("a bar-style catalogue missing built-ins must refresh")
	}
}
