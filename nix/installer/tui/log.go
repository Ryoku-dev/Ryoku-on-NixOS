package main

import (
	"bytes"
	"fmt"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
)

// Each attempt gets its own private file. The live environment or a read-only
// home may only have a writable temporary directory.
func openInstallLog(o options) (*installLog, error) {
	mode := "desktop"
	if o.iso {
		mode = "iso"
	}
	pattern := "ryoku-" + mode + "-" + time.Now().Format("20060102-150405") + "-*.log"
	state := os.Getenv("XDG_STATE_HOME")
	if !filepath.IsAbs(state) {
		if home, err := os.UserHomeDir(); err == nil {
			state = filepath.Join(home, ".local", "state")
		}
	}
	var file *os.File
	var err error
	if filepath.IsAbs(state) {
		dir := filepath.Join(state, "ryoku", "installer")
		if os.MkdirAll(dir, 0700) == nil {
			file, err = os.CreateTemp(dir, pattern)
		}
	}
	if file == nil {
		file, err = os.CreateTemp("", pattern)
	}
	if err != nil {
		return nil, fmt.Errorf("create installer log: %w", err)
	}
	log := &installLog{file: file, started: time.Now()}
	action := "installation"
	if o.dryRun {
		action = "dry run"
	}
	log.record("session", mode+" "+action+" started")
	return log, nil
}

type installLog struct {
	file    *os.File
	started time.Time
	mu      sync.Mutex
	err     error
	stage   string
	tail    []string
}

func (l *installLog) record(source, line string) string {
	clean := isoSanitizeLine(line)
	l.mu.Lock()
	defer l.mu.Unlock()
	if stage, ok := strings.CutPrefix(clean, "@@RYOKU_STEP "); ok {
		source, clean = "stage", stage
		l.stage = stage
	}
	now := time.Now()
	if l.err == nil {
		_, l.err = fmt.Fprintf(l.file, "%s [%s] %s\n", now.Format(time.RFC3339), source, clean)
	}
	if strings.TrimSpace(clean) != "" && clean != "@@RYOKU_DONE" {
		runes := []rune(clean)
		if len(runes) > 512 {
			clean = string(runes[:512]) + "…"
		}
		display := now.Format("15:04:05") + "  " + clean
		l.tail = append(l.tail, display)
		if len(l.tail) > 8 {
			l.tail = l.tail[len(l.tail)-8:]
		}
		return display
	}
	return ""
}

func (l *installLog) finish(runErr error) string {
	result := "Completed"
	if runErr != nil {
		result = "Failed: " + runErr.Error()
		if l.stage != "" {
			result += " (stage: " + l.stage + ")"
		}
	}
	l.record("session", fmt.Sprintf("%s after %s", result, time.Since(l.started).Round(time.Second)))
	closeErr := l.file.Close()
	if l.err != nil {
		return "Incomplete log: " + l.err.Error()
	}
	if closeErr != nil {
		return "Incomplete log: " + closeErr.Error()
	}
	return ""
}

// Deliver prompts immediately, even without a newline. Keep independent
// partial lines for stdout and stderr while they share one timestamped file.
type logOutput struct {
	screen      io.Writer
	log         *installLog
	source      string
	partial     []byte
	live        bool
	lineStarted bool
	onLine      func(line, display string)
}

func (o *logOutput) flush() {
	line := string(o.partial)
	display := o.log.record(o.source, line)
	if o.onLine != nil {
		o.onLine(line, display)
	}
	o.partial = o.partial[:0]
}

func (o *logOutput) Write(p []byte) (int, error) {
	written := 0
	for len(p) > 0 {
		chunk := p[:min(32*1024-len(o.partial), len(p))]
		newline := bytes.IndexByte(chunk, '\n')
		if newline >= 0 {
			chunk = chunk[:newline+1]
		}
		if o.live && !o.lineStarted {
			fmt.Fprintf(o.screen, "%s  ", time.Now().Format("15:04:05"))
		}
		n, err := o.screen.Write(chunk)
		written += n
		o.partial = append(o.partial, chunk[:n]...)
		if err != nil {
			return written, err
		}
		if n != len(chunk) {
			return written, io.ErrShortWrite
		}
		o.lineStarted = newline < 0
		if newline >= 0 {
			o.partial = o.partial[:len(o.partial)-1]
			o.flush()
		} else if len(o.partial) == 32*1024 {
			o.flush()
		}
		p = p[n:]
	}
	return written, nil
}

// The existing-system backend needs the foreground terminal for sudo and
// host selection. Bubble Tea releases the terminal while this command runs.
type loggedCommand struct {
	cmd    *exec.Cmd
	log    *installLog
	direct bool
}

func (c *loggedCommand) SetStdin(r io.Reader)  { c.cmd.Stdin = r }
func (c *loggedCommand) SetStdout(w io.Writer) { c.cmd.Stdout = w }
func (c *loggedCommand) SetStderr(w io.Writer) { c.cmd.Stderr = w }

func (c *loggedCommand) Run() error {
	fmt.Fprintln(c.cmd.Stderr, "Full log:", c.log.file.Name())
	out := &logOutput{screen: c.cmd.Stdout, log: c.log, source: "stdout", live: !c.direct}
	errOut := &logOutput{screen: c.cmd.Stderr, log: c.log, source: "stderr", live: !c.direct}
	c.cmd.Stdout, c.cmd.Stderr = out, errOut
	var err error
	if c.direct {
		err = runForeground(c.cmd)
	} else {
		err = c.cmd.Run()
	}
	if len(out.partial) > 0 {
		out.flush()
	}
	if len(errOut.partial) > 0 {
		errOut.flush()
	}
	return err
}

func logLocation(path, notice string) string {
	if path == "" {
		return notice
	}
	line := "Full log: " + path
	if notice != "" {
		line += "\n" + notice
	}
	return line
}

// A supervising CLI must pass termination requests to the backend so its
// transaction traps still run when a caller signals only the CLI PID.
func runForeground(cmd *exec.Cmd) error {
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, syscall.SIGTERM, syscall.SIGHUP, os.Interrupt)
	defer signal.Stop(signals)
	if err := cmd.Start(); err != nil {
		return err
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	for {
		select {
		case err := <-done:
			return err
		case sig := <-signals:
			_ = cmd.Process.Signal(sig)
		}
	}
}
