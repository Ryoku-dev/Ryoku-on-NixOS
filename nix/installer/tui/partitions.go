package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"image/color"
	"os"
	"os/exec"
	"slices"
	"strings"

	tea "charm.land/bubbletea/v2"
)

// The backend decides what each partition is and what may be used, and checks
// it all again right before writing.
type isoPartition struct {
	Path, Role, FS, Label, Kind string
	RootReason, BootReason      string
	Start, Size                 int64
}

type freeRegion struct {
	Start, Size int64
	Usable      bool
}

type partitionInventory struct {
	Snapshot, Firmware, Table, DiskFS string
	Alongside                         string // why the free space cannot be used
	Size                              int64
	Windows, Bitlocker                bool
	Partitions                        []isoPartition
	Free                              []freeRegion
}

func (inv partitionInventory) known() bool { return inv.Snapshot != "" }

// populated treats a disk nobody could read as one that holds something.
func (inv partitionInventory) populated() bool {
	return !inv.known() || len(inv.Partitions) > 0 || inv.DiskFS != ""
}

func (inv partitionInventory) summary() string {
	if !inv.known() {
		return "contents unknown"
	}
	if !inv.populated() {
		return "empty"
	}
	var parts []string
	if inv.Windows {
		parts = append(parts, "Windows")
	}
	if n := len(inv.Partitions); n > 0 {
		parts = append(parts, plural(n, "partition"))
	} else {
		parts = append(parts, inv.DiskFS+" without partitions")
	}
	var free int64
	for _, region := range inv.Free {
		free += region.Size
	}
	if free > 0 {
		parts = append(parts, humanBytes(free)+" free")
	}
	return strings.Join(parts, " · ")
}

func plural(n int, word string) string {
	if n == 1 {
		return "1 " + word
	}
	return fmt.Sprintf("%d %ss", n, word)
}

type partitionsMsg struct {
	inventory partitionInventory
	err       error
}
type editorDoneMsg struct{ err error }

func scanDisk(disk string) (partitionInventory, error) {
	var inv partitionInventory
	out, err := exec.Command(backendPath(), "--iso", "--list-partitions", "--disk", disk).Output()
	if err != nil {
		var exit *exec.ExitError
		if errors.As(err, &exit) && len(exit.Stderr) > 0 {
			lines := strings.Split(strings.TrimSpace(string(exit.Stderr)), "\n")
			err = errors.New(strings.TrimPrefix(lines[len(lines)-1], "ryoku-install: "))
		}
		return inv, err
	}
	if err := json.Unmarshal(out, &inv); err != nil {
		return partitionInventory{}, err
	}
	if inv.Snapshot == "" || (inv.Firmware != "uefi" && inv.Firmware != "bios") {
		return partitionInventory{}, fmt.Errorf("invalid partition inventory")
	}
	return inv, nil
}

func (m *isoModel) scanPartitions() tea.Cmd {
	m.setInventory(partitionInventory{})
	m.cursor, m.busy, m.err = 0, true, nil
	disk := m.picks["disk"]
	return func() tea.Msg {
		inv, err := scanDisk(disk)
		return partitionsMsg{inventory: inv, err: err}
	}
}

// setInventory drops every choice made against an older layout.
func (m *isoModel) setInventory(inv partitionInventory) {
	m.inventory = inv
	m.region = freeRegion{}
	for _, key := range []string{"root", "boot", "boot-action"} {
		delete(m.picks, key)
	}
	if m.picks["partitioning"] != "manual" {
		delete(m.picks, "partitioning")
	}
}

// storageChoices never puts erasing first on a disk that holds something.
func (m isoModel) storageChoices() ([]choice, map[string]string) {
	inv, off := m.inventory, map[string]string{}
	if !inv.populated() {
		return []choice{
			{"wipe", "Use the whole disk", "it is empty, Ryoku sets it up"},
			{"manual", "Choose partitions myself", "create them in cfdisk"},
		}, off
	}
	beside := "your other system"
	if inv.Windows {
		beside = "Windows"
	}
	var items []choice
	for i, region := range inv.Free {
		if region.Usable {
			items = append(items, choice{fmt.Sprintf("free%d", i), "Install next to " + beside,
				humanBytes(region.Size) + " free, keeps the rest"})
		}
	}
	if len(items) == 0 {
		items = append(items, choice{"alongside", "Install next to " + beside, "not possible yet"})
		off["alongside"] = inv.Alongside
		if off["alongside"] == "" {
			off["alongside"] = "The disk could not be read. Press R to scan it again."
		} else if inv.Windows && inv.Table == "gpt" && inv.Firmware == "uefi" {
			off["alongside"] += " In Windows, open Disk Management, choose Shrink Volume and leave the new space unallocated."
		}
	}
	items = append(items,
		choice{"manual", "Choose partitions myself", "reuse or create them"},
		choice{"wipe", "Erase the whole disk", "deletes everything on it"})
	if inv.known() && inv.Table != "gpt" {
		off["manual"] = "Choosing partitions needs a GPT disk. This one uses an older layout."
	}
	return items, off
}

// storageMode splits a menu key into the backend's mode and the chosen region.
func (m isoModel) storageMode(key string) (string, freeRegion) {
	var i int
	if n, _ := fmt.Sscanf(key, "free%d", &i); n == 1 && i < len(m.inventory.Free) {
		return "alongside", m.inventory.Free[i]
	}
	return key, freeRegion{}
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
		return "keeps its files, adds Ryoku's"
	case "format":
		return "empty, will be formatted"
	default:
		return "GRUB goes here and into the disk's boot code"
	}
}

// partitionChoices lists every partition, with the reason when one is unusable.
func (m isoModel) partitionChoices(role string) ([]choice, map[string]string) {
	off := map[string]string{}
	var items []choice
	for _, p := range m.inventory.Partitions {
		reason := p.RootReason
		if role == "boot" {
			reason = p.BootReason
			if p.Path == m.picks["root"] {
				reason = "already chosen for Ryoku"
			}
		}
		detail := p.Kind
		if p.Label != "" {
			detail += " · " + p.Label
		}
		if reason != "" {
			off[p.Path] = p.Path + ": " + reason + "."
			detail = reason
		} else if role == "boot" {
			detail = bootDescription(m.bootAction(p))
		}
		items = append(items, choice{p.Path, fmt.Sprintf("%-15s %10s", strings.TrimPrefix(p.Path, "/dev/"), humanBytes(p.Size)), detail})
	}
	return items, off
}

func (m isoModel) partitionKey(k string) (tea.Model, tea.Cmd) {
	key := m.current().key
	switch k {
	case "r":
		m.gotoKey("root")
		cmd := m.scanPartitions()
		return m, cmd
	case "e":
		if m.opts.dryRun || !m.inventory.known() {
			return m, nil
		}
		m.busy = true
		cmd := exec.Command(backendPath(), "--iso", "--edit-partitions", "--disk", m.picks["disk"], "--partition-snapshot", m.inventory.Snapshot)
		cmd.Stdout = os.Stdout // the terminal itself, not consoleOutput
		return m, tea.ExecProcess(cmd, func(err error) tea.Msg { return editorDoneMsg{err} })
	}
	items, off := m.partitionChoices(key)
	cursor, picked := pickKey(k, items, m.cursor, off)
	m.cursor = cursor
	if picked {
		path := items[cursor].key
		m.picks[key] = path
		if key == "boot" {
			for _, p := range m.inventory.Partitions {
				if p.Path == path {
					m.picks["boot-action"] = m.bootAction(p)
				}
			}
		}
		m.err = nil
		m.next()
	}
	return m, nil
}

func (m isoModel) partitionBody(role string, w int) string {
	if m.busy {
		return fg(cSub, "Reading the partition table"+gMore)
	}
	if !m.inventory.known() {
		return fg(cSub, "Press R to scan the disk again.")
	}
	need := "Pick the partition Ryoku is installed on. It will be formatted. It needs the type Linux filesystem and at least 38 GiB."
	if role == "boot" {
		need = "Pick an EFI System partition of at least 512 MiB. Windows' own is usually too small. A second one next to it is fine."
		if m.inventory.Firmware == "bios" {
			need = "Pick a BIOS boot partition of at least 1 MiB."
		}
	}
	items, off := m.partitionChoices(role)
	usable := len(items) > len(off)
	body := wrap(cSub, need, w) + "\n\n"
	if len(items) > 0 {
		body += pickList(items, m.cursor, listRows(m.h), w, off)
	} else {
		body += fg(cYell, "This disk has no partitions yet.")
	}
	if !usable && !m.opts.dryRun {
		body += "\n\n" + wrap(cText, "Nothing here fits yet. Press E to create it in cfdisk: New, then Type, then Write. Quit brings you back.", w)
	}
	return body
}

// ---- disk map ---------------------------------------------------------------

type segment struct {
	name, kind string
	size       int64
	color      color.Color
	fate       string
	fateColor  color.Color
}

func kindColor(kind string) color.Color {
	switch {
	case strings.HasPrefix(kind, "Windows"):
		return cBlue
	case strings.HasPrefix(kind, "Linux"):
		return cMauve
	case strings.HasSuffix(kind, "boot"):
		return cTeal
	default:
		return cSub
	}
}

// diskSegments lists the disk in order, with what mode does to each part.
func (m isoModel) diskSegments(mode string, region freeRegion) []segment {
	type extent struct {
		start int64
		segment
	}
	var extents []extent
	for _, p := range m.inventory.Partitions {
		kind := p.Kind
		if p.Label != "" {
			kind += " · " + p.Label
		}
		s := segment{name: strings.TrimPrefix(p.Path, "/dev/"), kind: kind, size: p.Size, color: kindColor(p.Kind)}
		switch {
		case mode == "wipe":
			s.fate, s.fateColor = "erased", cRed
		case mode == "manual" && p.Path == m.picks["root"]:
			s.fate, s.fateColor = "formatted for Ryoku", cRed
			s.color = cBrand
		case mode == "manual" && p.Path == m.picks["boot"]:
			s.fate, s.fateColor = "Ryoku boot files", cYell
		case mode != "":
			s.fate, s.fateColor = "stays", cGreen
		}
		extents = append(extents, extent{p.Start, s})
	}
	for _, free := range m.inventory.Free {
		s := segment{name: "free space", size: free.Size, color: cDim}
		if mode == "alongside" && free == region {
			s.kind, s.color = "", cBrand
			s.fate, s.fateColor = "Ryoku goes here", cBrand
		}
		extents = append(extents, extent{free.Start, s})
	}
	slices.SortFunc(extents, func(a, b extent) int { return int(min(1, max(-1, a.start-b.start))) })
	out := make([]segment, len(extents))
	for i, e := range extents {
		out[i] = e.segment
	}
	return out
}

func diskBar(segments []segment, w int) string {
	var total int64
	for _, s := range segments {
		total += s.size
	}
	if total == 0 || len(segments) > w {
		return fg(cDim, strings.Repeat(gEmpty, w))
	}
	// One cell each, then share out the rest, largest remainder first.
	widths, used := make([]int, len(segments)), 0
	spare := float64(w - len(segments))
	order := make([]int, len(segments))
	rest := make([]float64, len(segments))
	for i, s := range segments {
		part := spare * float64(s.size) / float64(total)
		widths[i], rest[i], order[i] = 1+int(part), part-float64(int(part)), i
		used += widths[i]
	}
	slices.SortStableFunc(order, func(a, b int) int {
		if rest[a] > rest[b] {
			return -1
		}
		return 1
	})
	for i := 0; used < w; i++ {
		widths[order[i%len(order)]]++
		used++
	}
	var b strings.Builder
	for i, s := range segments {
		cell := gFull
		if s.name == "free space" && s.fate == "" {
			cell = gEmpty
		}
		b.WriteString(fg(s.color, strings.Repeat(cell, widths[i])))
	}
	return b.String()
}

func (m isoModel) diskMap(mode string, region freeRegion, w int) string {
	segments := m.diskSegments(mode, region)
	if len(segments) == 0 {
		return fg(cDim, strings.Repeat(gEmpty, w)) + "\n" + fg(cSub, m.inventory.summary())
	}
	line := diskBar(segments, w)
	out := []string{line}
	if m.h >= 34 {
		out = append(out, line)
	}
	out = append(out, "")
	for _, s := range segments {
		text := fg(s.color, gFull+gFull) + " " + fg(cText, padTo(truncW(s.name, 14), 14)) + " " + fg(cSub, padLeft(humanBytes(s.size), 10)) + "  "
		fate := ""
		if s.fate != "" {
			fate = "  " + bold(s.fateColor, s.fate)
		}
		room := w - dw(text) - dw(fate)
		out = append(out, text+fg(cSub, padTo(truncW(s.kind, room), max(0, room)))+fate)
	}
	return strings.Join(out, "\n")
}

func (m isoModel) storageBody(w int) string {
	if m.busy {
		return fg(cSub, "Reading the disk"+gMore)
	}
	items, off := m.storageChoices()
	cursor := clamp(m.cursor, 0, len(items)-1)
	mode, region := m.storageMode(items[cursor].key)
	if off[items[cursor].key] != "" || mode == "manual" {
		mode = ""
	}
	body := fg(cText, m.picks["disk"]) + fg(cSub, "  "+humanBytes(m.inventory.Size)+"  "+m.inventory.summary()) + "\n"
	body += m.diskMap(mode, region, w) + "\n\n" + pickList(items, cursor, 9, w, off)
	if mode == "wipe" && m.inventory.populated() {
		warning := "Everything on this disk will be deleted."
		if m.inventory.Windows {
			warning = "This deletes Windows and all files on this disk."
		}
		body += "\n\n" + bold(cRed, gWarn+" "+warning)
	}
	return body
}

func (m isoModel) erases() bool { return m.picks["partitioning"] == "wipe" && m.inventory.populated() }

// needsTyping is true when data is about to be lost.
func (m isoModel) needsTyping() bool {
	return !m.opts.dryRun && (m.erases() || m.picks["partitioning"] == "manual")
}

func (m isoModel) confirmationTarget() string {
	if m.picks["partitioning"] == "manual" {
		return m.picks["root"]
	}
	return m.picks["disk"]
}

func (m isoModel) storageNotice(w int) string {
	switch {
	case m.opts.dryRun:
		return bold(cYell, "Dry run. The disk and its files are preserved.")
	case m.picks["partitioning"] == "alongside":
		return wrap(cGreen, "Ryoku uses only the free space. Your partitions and files stay.", w)
	case m.picks["partitioning"] == "manual":
		return sty().Foreground(cRed).Bold(true).Width(w).Render(gWarn + " " + m.picks["root"] + " will be formatted. Its files will be deleted.")
	case m.inventory.populated():
		text := "ALL DATA ON " + m.picks["disk"] + " WILL BE ERASED."
		if m.inventory.Windows {
			text += " THIS INCLUDES WINDOWS."
		}
		return sty().Foreground(cRed).Bold(true).Width(w).Render(gWarn + " " + text)
	default:
		return fg(cGreen, m.picks["disk"]+" is empty. Ryoku sets up the whole disk.")
	}
}
