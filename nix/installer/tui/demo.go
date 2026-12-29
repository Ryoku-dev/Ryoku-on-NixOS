package main

import (
	"fmt"
	"maps"
)

type demo struct {
	name  string
	model isoModel
}

// demoDisk is a 500 GB laptop drive with Windows and a shrunk C: volume.
func demoDisk() isoDisk {
	const mib = int64(1 << 20)
	const gib = int64(1 << 30)
	return isoDisk{Path: "/dev/nvme0n1", Model: "Samsung SSD 980", Size: 466 * gib, Inv: partitionInventory{
		Snapshot: "demo", Firmware: "uefi", Table: "gpt", Size: 466 * gib, Windows: true,
		Partitions: []isoPartition{
			{Path: "/dev/nvme0n1p1", Kind: "EFI boot", FS: "vfat", Start: mib, Size: 100 * mib,
				RootReason: "type is not Linux filesystem", BootReason: "too small, needs 512 MiB"},
			{Path: "/dev/nvme0n1p2", Kind: "Windows reserved", Start: 101 * mib, Size: 16 * mib,
				RootReason: "type is not Linux filesystem", BootReason: "not an EFI System partition"},
			{Path: "/dev/nvme0n1p3", Kind: "Windows (NTFS)", FS: "ntfs", Label: "Windows", Start: 117 * mib, Size: 300 * gib,
				RootReason: "Windows, never formatted here", BootReason: "not an EFI System partition"},
			{Path: "/dev/nvme0n1p4", Kind: "Windows recovery", FS: "ntfs", Start: 465 * gib, Size: 700 * mib,
				RootReason: "Windows, never formatted here", BootReason: "not an EFI System partition"},
		},
		Free: []freeRegion{{Start: 301 * gib, Size: 164 * gib, Usable: true}},
	}}
}

func demoModels(offline bool) []demo {
	base := isoModelForProfile(options{iso: true, source: defaultOptions().source}, offline)
	base.w, base.h = 112, 40
	disk := demoDisk()
	full := demoDisk()
	full.Inv.Free, full.Inv.Alongside = nil, "Needs 40 GiB of unallocated space. The largest free area is 0 GiB."
	base.disks = []isoDisk{disk, {Path: "/dev/sda", Model: "WD Blue", Size: 1 << 40, Inv: partitionInventory{
		Snapshot: "blank", Firmware: "uefi", Size: 1 << 40}}}
	base.diskLoading, base.netChecked = false, true
	base.picks["disk"], base.inventory = disk.Path, disk.Inv
	base.lists = map[string][]choice{
		"keyboard": {{"us", "English (US)", "us"}, {"fr", "French", "fr"}, {"de", "German", "de"}},
		"locale":   {{"en_US.UTF-8", "en_US.UTF-8", ""}, {"fr_FR.UTF-8", "fr_FR.UTF-8", ""}},
		"timezone": {{"UTC", "UTC", ""}, {"Europe/Paris", "Europe/Paris", ""}},
	}
	prefix := "online: "
	if offline {
		prefix = "offline: "
	}
	var out []demo
	add := func(name string, change func(*isoModel)) {
		m := base
		m.picks, m.text = maps.Clone(base.picks), maps.Clone(base.text)
		change(&m)
		out = append(out, demo{prefix + name, m})
	}
	add("welcome", func(m *isoModel) {})
	if !offline {
		add("socials", func(m *isoModel) { m.social = true })
	}
	for _, step := range base.flow {
		add(step.key, func(m *isoModel) {
			if step.key == "root" || step.key == "boot" {
				m.picks["partitioning"] = "manual"
			}
			if step.key == "confirm" {
				m.picks["partitioning"] = "wipe"
			}
			if step.key == "review" {
				m.picks["partitioning"], m.region = "alongside", m.inventory.Free[0]
			}
			m.gotoKey(step.key)
		})
	}
	add("storage, erase", func(m *isoModel) { m.gotoKey("partitioning"); m.cursor = 2 })
	add("storage, no free space", func(m *isoModel) { m.inventory = full.Inv; m.gotoKey("partitioning"); m.cursor = 0 })
	add("install", func(m *isoModel) {
		m.installing, m.installAt, m.total, m.built = true, 5, 2164, 900
		m.shown, m.installLogPath = m.progress(), "/home/nixos/.local/state/ryoku/installer/ryoku-iso-20261229-120000-1.log"
		for i := range 20 {
			m.installLog = append(m.installLog, fmt.Sprintf("12:00:%02d  copying path '/nix/store/example-%d' from 'https://cache.nixos.org'...", i, i))
		}
	})
	add("done", func(m *isoModel) {
		m.done = true
		m.notes = []string{"Windows is still installed. Pick it in the boot menu when the PC starts."}
	})
	add("failed", func(m *isoModel) {
		m.failed, m.installAt, m.err = true, 1, fmt.Errorf("exit status 1")
		m.errorTail = []string{"ryoku-install: binary cache https://cache.nixos.org did not answer."}
	})
	return out
}
