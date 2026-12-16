package main

import (
	"log"
	"os"
	"os/exec"
	"sort"
	"strings"
	"sync"
	"syscall"
	"time"
)

const runtimeReadyTimeout = 30 * time.Second

func nextRuntimeBackoff(delay time.Duration) time.Duration {
	return capDur(delay*2, 30*time.Second)
}

func runtimeEnv(item *shellItem, ready string) []string {
	env := shellItemEnvFrom(qsEnv(), item)
	filtered := env[:0]
	for _, value := range env {
		if strings.HasPrefix(value, "RYOKU_RUNTIME_MANAGED=") || strings.HasPrefix(value, "RYOKU_RUNTIME_READY_FILE=") {
			continue
		}
		filtered = append(filtered, value)
	}
	filtered = append(filtered, "RYOKU_RUNTIME_MANAGED=1")
	if ready == "" {
		return filtered
	}
	return append(filtered, "RYOKU_RUNTIME_READY_FILE="+ready)
}

func (d *daemon) installRuntime(item *shellItem, env []string) error {
	if item.Runtime.Install == "" {
		return nil
	}
	key := shellItemKey(item) + ":" + item.Runtime.Install
	d.runtimeInstallMu.Lock()
	if d.runtimeInstalled == nil {
		d.runtimeInstalled = map[string]bool{}
	}
	if d.runtimeInstalled[key] {
		d.runtimeInstallMu.Unlock()
		return nil
	}
	d.runtimeInstallMu.Unlock()
	if err := runItemScript(item.Runtime.Install, env); err != nil {
		return err
	}
	d.runtimeInstallMu.Lock()
	d.runtimeInstalled[key] = true
	d.runtimeInstallMu.Unlock()
	return nil
}

func (d *daemon) setRuntimeRun(run *desktopRun) {
	d.runtimeRunMu.Lock()
	d.runtimeRun = run
	runtimeIPCReadyFile.Store(run.ready)
	d.runtimeRunMu.Unlock()
}

func (d *daemon) clearRuntimeRun(run *desktopRun) {
	if run == nil {
		return
	}
	d.runtimeRunMu.Lock()
	if d.runtimeRun == run {
		d.runtimeRun = nil
		runtimeIPCReadyFile.Store("")
	}
	d.runtimeRunMu.Unlock()
}

func (d *daemon) markRuntimeRunIntentional() {
	d.runtimeRunMu.Lock()
	if d.runtimeRun != nil {
		d.runtimeRun.intentional.Store(true)
	}
	d.runtimeRunMu.Unlock()
}

// partRuntimeMaxFailures is how many quick exits in a row stop a part runtime.
const partRuntimeMaxFailures = 5

// partRuntimeSet supervises the [runtime] of every item in use for a part that
// sets requiresRuntime. The active item's runtime is the desktop itself
// (desktopCommand); a part's runs beside the shell, in its own process group.
type partRuntimeSet struct {
	mu   sync.Mutex
	runs map[string]*partRun
}

type partRun struct {
	item shellItem
	stop chan struct{}
}

// partRuntimeItems are the prepared items in use for a part that requires
// their runtime, other than the active item, sorted by key.
func partRuntimeItems(index *shellIndex) []*shellItem {
	if index == nil {
		return nil
	}
	items := []*shellItem{}
	for i := range index.Items {
		item := &index.Items[i]
		if item.RuntimeInUse && item.Prepared && item.ID != index.Active {
			items = append(items, item)
		}
	}
	sort.Slice(items, func(i, j int) bool { return shellItemKey(items[i]) < shellItemKey(items[j]) })
	return items
}

// reconcilePartRuntimes stops the part runtimes the index no longer wants and
// starts the new ones. An item is keyed with its dir, so an update restarts it.
func (d *daemon) reconcilePartRuntimes(index *shellIndex) {
	wanted := map[string]shellItem{}
	for _, item := range partRuntimeItems(index) {
		if item.Runtime.Start != "" {
			wanted[shellItemKey(item)+"\x00"+shellItemDir(item)] = *item
		}
	}
	set := &d.partRuntimes
	set.mu.Lock()
	defer set.mu.Unlock()
	for key, run := range set.runs {
		if _, keep := wanted[key]; !keep {
			close(run.stop)
			delete(set.runs, key)
		}
	}
	if set.runs == nil {
		set.runs = map[string]*partRun{}
	}
	for key, item := range wanted {
		if set.runs[key] == nil {
			run := &partRun{item: item, stop: make(chan struct{})}
			set.runs[key] = run
			go d.superviseItemRuntime(run)
		}
	}
}

// superviseItemRuntime runs a part item's check and install once, then keeps
// its start script running until the part is deselected or the daemon quits.
// A runtime that keeps exiting quickly is given up on.
func (d *daemon) superviseItemRuntime(run *partRun) {
	item := &run.item
	env := shellItemEnv(item)
	if item.Runtime.Check != "" {
		if err := runItemScript(item.Runtime.Check, env); err != nil {
			log.Printf("ryoku-shell: runtime check for %s: %v; not started", item.ID, err)
			return
		}
	}
	if err := d.installRuntime(item, env); err != nil {
		log.Printf("ryoku-shell: runtime install for %s: %v", item.ID, err)
		return
	}
	backoff := time.Second
	failures := 0
	for {
		select {
		case <-run.stop:
			return
		case <-d.quit:
			return
		default:
		}
		started := time.Now()
		if err := d.runItemRuntimeOnce(run); err != nil {
			log.Printf("ryoku-shell: runtime for %s: %v", item.ID, err)
		}
		if time.Since(started) > 30*time.Second {
			failures, backoff = 0, time.Second
		}
		failures++
		if failures >= partRuntimeMaxFailures {
			log.Printf("ryoku-shell: runtime for %s keeps failing; stopped", item.ID)
			return
		}
		select {
		case <-run.stop:
			return
		case <-d.quit:
			return
		case <-time.After(backoff):
		}
		backoff = nextRuntimeBackoff(backoff)
	}
}

// runItemRuntimeOnce starts the runtime and waits for it to exit, ending its
// whole process group when the part is deselected or the daemon quits.
func (d *daemon) runItemRuntimeOnce(run *partRun) error {
	cmd := exec.Command(run.item.Runtime.Start)
	cmd.Env = runtimeEnv(&run.item, "")
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	if logFile, err := os.Create(surfaceLog("runtime-" + run.item.ID)); err == nil {
		defer logFile.Close()
		cmd.Stdout, cmd.Stderr = logFile, logFile
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	exited := make(chan struct{})
	go func() {
		select {
		case <-exited:
		case <-run.stop:
			terminateDesktop(cmd, true, exited)
		case <-d.quit:
			terminateDesktop(cmd, true, exited)
		}
	}()
	err := cmd.Wait()
	close(exited)
	reapProcessGroup(cmd.Process.Pid)
	return err
}
