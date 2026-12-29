package main

import (
	"bytes"
	"os"
	"strconv"
	"strings"
)

// consoleOutput writes to the Linux console. There a bright foreground (90-97)
// also turns bold on, and a later normal colour keeps it: grey text turns
// white, black text on a button turns grey. Colours are sent whole instead,
// starting from a reset, so nothing carries over between them.
type consoleOutput struct {
	*os.File
	style consoleStyle
	held  []byte // start of a sequence that the last write cut off
}

type consoleStyle struct {
	bold   bool
	fg, bg int // 0-15, or -1 for the default
}

func newConsoleOutput(f *os.File) *consoleOutput {
	return &consoleOutput{File: f, style: consoleStyle{fg: -1, bg: -1}}
}

func (o *consoleOutput) Write(p []byte) (int, error) {
	if _, err := o.File.Write(o.convert(p)); err != nil {
		return 0, err
	}
	return len(p), nil
}

func (o *consoleOutput) convert(p []byte) []byte {
	in := append(o.held, p...)
	o.held = nil
	out := make([]byte, 0, len(in)+len(in)/4)
	for len(in) > 0 {
		at := bytes.IndexByte(in, '\x1b')
		if at < 0 {
			return append(out, in...)
		}
		out, in = append(out, in[:at]...), in[at:]
		if len(in) == 1 {
			o.held = []byte{'\x1b'}
			return out
		}
		if in[1] != '[' {
			out, in = append(out, in[:2]...), in[2:]
			continue
		}
		end := 2
		for end < len(in) && in[end] < 0x40 {
			end++
		}
		if end == len(in) {
			o.held = append([]byte(nil), in...)
			return out
		}
		params := string(in[2:end])
		if in[end] == 'm' && strings.Trim(params, "0123456789;") == "" {
			out = append(out, o.style.apply(params)...)
		} else {
			out = append(out, in[:end+1]...)
		}
		in = in[end+1:]
	}
	return out
}

func (s *consoleStyle) apply(params string) string {
	for _, param := range strings.Split(params, ";") {
		n, _ := strconv.Atoi(param)
		switch {
		case n == 0:
			*s = consoleStyle{fg: -1, bg: -1}
		case n == 1 || n == 22:
			s.bold = n == 1
		case n >= 30 && n <= 37:
			s.fg = n - 30
		case n == 39:
			s.fg = -1
		case n >= 90 && n <= 97:
			s.fg = n - 90 + 8
		case n >= 40 && n <= 47:
			s.bg = n - 40
		case n == 49:
			s.bg = -1
		case n >= 100 && n <= 107:
			s.bg = n - 100 + 8
		}
	}
	out := "\x1b[0"
	// Bold only means "bright" here, so it would change a normal colour.
	if s.fg >= 8 || (s.fg < 0 && s.bold) {
		out += ";1"
	}
	if s.fg >= 0 {
		out += ";" + strconv.Itoa(30+s.fg%8)
	}
	if s.bg >= 0 {
		out += ";" + strconv.Itoa(40+s.bg%8)
	}
	return out + "m"
}
