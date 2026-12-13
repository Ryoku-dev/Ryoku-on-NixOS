package main

import (
	"fmt"
	"os"

	"ryoku-cli/internal/sys"
	"ryoku-cli/internal/updater"
)

func nixUsage() {
	s := sys.Lithic()
	name := updater.ReleaseName()
	if name == "" {
		name = "Ryoku"
	}
	s.Header(os.Stdout, name, "Command reference · NixOS")
	fmt.Println("  ryoku <command> [options]")
	fmt.Println()
	for _, group := range []struct {
		name string
		rows [][2]string
	}{
		{"System", [][2]string{
			{"status", "Installed release and updates"},
			{"version", "Release identity (--raw, --branch)"},
			{"update", "Update the Ryoku flake input"},
			{"track", "Switch stable or unstable"},
			{"rollback", "NixOS recovery guidance"},
			{"doctor", "Check desktop and system health"},
		}},
		{"Desktop", [][2]string{
			{"wm", "Manage compositor settings"},
			{"reload", "Reload the desktop shell"},
			{"apps", "List Ryoku applications"},
			{"profile", "Manage the desktop profile"},
			{"bind", "Manage keybindings"},
			{"bar", "Manage bar modules"},
			{"plugin", "Manage shell plugins"},
		}},
		{"Advanced", [][2]string{
			{"owner", "Inspect configuration ownership"},
			{"materialize", "Apply the packaged configuration"},
			{"vault", "Manage configuration vault"},
			{"verify", "Inspect release drift"},
			{"debug", "Print diagnostics"},
			{"channel", "Inspect the effective channel"},
		}},
	} {
		fmt.Println("  " + s.Heading(group.name))
		for _, row := range group.rows {
			s.Command(os.Stdout, row[0], row[1])
		}
		fmt.Println()
	}
	fmt.Println(s.Quiet(sys.Wrap("Full command list: RYOKU_CLI_PLAIN=1 ryoku help", sys.TermWidth()-1, "  ")))
	fmt.Println()
}

func nixRollbackHelp() {
	s := sys.Lithic()
	name := updater.ReleaseName()
	if name == "" {
		name = "Ryoku"
	}
	s.Header(os.Stdout, name, "Rollback · NixOS generations")
	s.Field(os.Stdout, "List", "nixos-rebuild list-generations")
	s.Field(os.Stdout, "Restore", "sudo nixos-rebuild switch --rollback")
	fmt.Println()
	fmt.Println("  " + s.Warn("!") + "  NixOS generation rollback")
	fmt.Println(s.Quiet(sys.Wrap("To keep it across rebuilds, restore the matching flake configuration and lockfile.", sys.TermWidth()-1, "     ")))
	fmt.Println("     " + s.Quiet("No changes have been made."))
	fmt.Println()
}
