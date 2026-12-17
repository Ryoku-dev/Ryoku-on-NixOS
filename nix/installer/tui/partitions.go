package main

import (
	"encoding/json"
	"fmt"
	"os/exec"
	"strings"

	tea "charm.land/bubbletea/v2"
)

// Eligibility is computed by the backend again immediately before formatting.
type isoPartition struct {
	Path, Role, FS string
	Size           int64
}

type partitionInventory struct {
	Snapshot, Firmware string
	Partitions         []isoPartition
}

type partitionsMsg struct {
	inventory partitionInventory
	err       error
}
type editorDoneMsg struct{ err error }

func (m *isoModel) scanPartitions() tea.Cmd {
	m.inventory = partitionInventory{}
	m.cursor, m.busy, m.err = 0, true, nil
	delete(m.picks, "root")
	delete(m.picks, "boot")
	delete(m.picks, "boot-action")
	disk := m.picks["disk"]
	return func() tea.Msg {
		out, err := exec.Command(backendPath(), "--iso", "--list-partitions", "--disk", disk).Output()
		if err != nil {
			if e, ok := err.(*exec.ExitError); ok && len(e.Stderr) > 0 {
				err = fmt.Errorf("%s", strings.TrimSpace(string(e.Stderr)))
			}
			return partitionsMsg{err: err}
		}
		var inv partitionInventory
		if err := json.Unmarshal(out, &inv); err != nil {
			return partitionsMsg{err: err}
		}
		if inv.Snapshot == "" || (inv.Firmware != "uefi" && inv.Firmware != "bios") {
			return partitionsMsg{err: fmt.Errorf("invalid partition inventory")}
		}
		return partitionsMsg{inventory: inv}
	}
}

func (m isoModel) bootAction(p isoPartition) string {
	if m.inventory.Firmware == "bios" {
		return "bios"
	}
	if p.FS == "vfat" {
		return "reuse"
	}
	return "format"
}

func bootDescription(action string) string {
	switch action {
	case "reuse":
		return "Reuse FAT EFI partition · add boot files"
	case "format":
		return "Format blank EFI partition as FAT32"
	default:
		return "Install GRUB · BIOS boot partition and disk boot code"
	}
}

func (m isoModel) candidates(role string) []isoPartition {
	var out []isoPartition
	for _, p := range m.inventory.Partitions {
		if p.Role == role {
			out = append(out, p)
		}
	}
	return out
}

func (m isoModel) partitionKey(k string) (tea.Model, tea.Cmd) {
	key := m.current().key
	parts := m.candidates(key)
	switch k {
	case "r":
		m.gotoKey("root")
		cmd := m.scanPartitions()
		return m, cmd
	case "e":
		if m.opts.dryRun || m.inventory.Snapshot == "" {
			return m, nil
		}
		m.busy = true
		cmd := exec.Command(backendPath(), "--iso", "--edit-partitions", "--disk", m.picks["disk"], "--partition-snapshot", m.inventory.Snapshot)
		return m, tea.ExecProcess(cmd, func(err error) tea.Msg { return editorDoneMsg{err} })
	case "up", "k":
		m.cursor = max(0, m.cursor-1)
	case "down", "j":
		m.cursor = min(max(0, len(parts)-1), m.cursor+1)
	case "enter":
		if m.cursor >= len(parts) {
			return m, nil
		}
		part := parts[m.cursor]
		m.picks[key] = part.Path
		if key == "boot" {
			m.picks["boot-action"] = m.bootAction(part)
		}
		m.err = nil
		m.next()
		m.setChoiceCursor(m.current().key)
	}
	return m, nil
}

func (m isoModel) partitionBody(role string) string {
	if m.busy {
		return "Reading partition table…"
	}
	if m.inventory.Snapshot == "" {
		return "Press R to rescan or Esc to go back."
	}
	boot := "EFI System ≥ 512 MiB (1 GiB recommended)"
	if m.inventory.Firmware == "bios" {
		boot = "BIOS boot ≥ 1 MiB · GRUB writes disk boot code"
	}
	lines := []string{bold(cText, m.picks["disk"]+" · "+strings.ToUpper(m.inventory.Firmware)+" · GPT"),
		"Linux filesystem ≥ 38 GiB for /", boot, ""}
	if !m.opts.dryRun {
		lines = append(lines, bold(cBrand, "E   Open cfdisk to create or edit partitions"),
			bold(cYell, "Write saves changes immediately. Quit to return here."), "")
	}
	parts := m.candidates(role)
	if len(parts) == 0 {
		lines = append(lines, "No eligible partitions. Check the GPT types and sizes.")
	}
	start := max(0, m.cursor-2)
	for i := start; i < min(len(parts), start+4); i++ {
		p := parts[i]
		fs := p.FS
		if fs == "" {
			fs = "unformatted"
		}
		label := fmt.Sprintf("%s   %s   %s", p.Path, humanBytes(p.Size), fs)
		if i == m.cursor {
			label = bold(cBrand, currentGlyph()+"  "+label)
		} else {
			label = "   " + label
		}
		lines = append(lines, label)
	}
	if len(parts) > 4 {
		lines = append(lines, fmt.Sprintf("%d / %d", m.cursor+1, len(parts)))
	}
	if role == "boot" && len(parts) > 0 {
		lines = append(lines, bold(cYell, bootDescription(m.bootAction(parts[m.cursor]))))
	}
	return strings.Join(lines, "\n")
}

func (m isoModel) confirmationTarget() string {
	if m.picks["partitioning"] == "manual" {
		return m.picks["root"]
	}
	return m.picks["disk"]
}

func (m isoModel) manualWarning() string {
	return bold(cRed, "FORMAT "+m.picks["root"]+" AS "+strings.ToUpper(m.picks["filesystem"])) + "\n" +
		bold(cYell, m.picks["boot"]+" · "+bootDescription(m.picks["boot-action"]))
}
