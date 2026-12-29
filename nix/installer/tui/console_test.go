package main

import "testing"

func TestConsoleColoursDoNotLeak(t *testing.T) {
	for _, c := range []struct {
		name string
		in   []string
		want string
	}{
		{"bright then normal", []string{"\x1b[90m2 \x1b[37mZen"}, "\x1b[0;1;30m2 \x1b[0;37mZen"},
		{"bold off after the colour", []string{"\x1b[1;93m> \x1b[90;22m1"}, "\x1b[0;1;33m> \x1b[0;1;30m1"},
		{"black on a button", []string{"\x1b[1;30;103mNo\x1b[m"}, "\x1b[0;30;43mNo\x1b[0m"},
		{"cut between writes", []string{"a\x1b[9", "0mb\x1b", "[2Jc"}, "a\x1b[0;1;30mb\x1b[2Jc"},
		{"other sequences stay", []string{"\x1b[?25l\x1b[3;4H\x1b[>4;2m\x1b]0;title\a√"}, "\x1b[?25l\x1b[3;4H\x1b[>4;2m\x1b]0;title\a√"},
	} {
		o, got := newConsoleOutput(nil), ""
		for _, part := range c.in {
			got += string(o.convert([]byte(part)))
		}
		if got != c.want {
			t.Errorf("%s: got %q, want %q", c.name, got, c.want)
		}
	}
}
