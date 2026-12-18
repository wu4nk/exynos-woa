#!/sbin/sh
# SPDX-License-Identifier: BSD-2-Clause-Patent
#
# s10woa-lib.sh - shared helpers for the Galaxy S10 (beyond1lte) WinRE recovery.
# Sourced by winre-actions.sh, winre-debug.sh and postrecoveryboot.sh.
#
# The S10 may be single boot (Windows owns userdata / cache) or dual boot with
# David42069's Samsung Dualboot (notes/beyond1-port.md 2026-11-15): there the
# active slot's partitions appear under the plain by-name names and the other
# slot's under *_b. So nothing here trusts a name alone: the Windows volume is
# the candidate whose first sector says NTFS, the boot partition (ESP) is the
# candidate that is FAT AND holds \EFI\Microsoft\Boot\BCD. A phone whose active
# slot is Android therefore never has its Android data or cache touched.

BYNAME=/dev/block/platform/13d60000.ufs/by-name
[ -d "$BYNAME" ] || BYNAME=/dev/block/by-name
ESP_MNT=/tmp/s10woa-esp

part() {
	[ -e "$BYNAME/$1" ] && { readlink -f "$BYNAME/$1" 2>/dev/null || echo "$BYNAME/$1"; }
}

# 8 bytes at offset 3 = "NTFS    " in an NTFS boot sector.
is_ntfs() {
	[ "$(dd if="$1" bs=1 skip=3 count=4 2>/dev/null)" = "NTFS" ]
}

# FAT12/16 put "FAT" at 0x36, FAT32 at 0x52.
is_fat() {
	a=$(dd if="$1" bs=1 skip=54 count=3 2>/dev/null)
	b=$(dd if="$1" bs=1 skip=82 count=3 2>/dev/null)
	[ "$a" = "FAT" ] || [ "$b" = "FAT" ]
}

# The Windows volume: userdata or userdata_b, whichever is NTFS.
windows_volume() {
	for n in userdata userdata_b USERDATA; do
		d=$(part "$n") || continue
		[ -n "$d" ] && is_ntfs "$d" && { echo "$d"; return 0; }
	done
	return 1
}

# Mounts the ESP (cache or cache_b, FAT with \EFI\Microsoft\Boot\BCD) on
# $ESP_MNT and prints its device; returns non-zero if there is none.
mount_esp() {
	if grep -q " $ESP_MNT " /proc/mounts 2>/dev/null; then
		grep " $ESP_MNT " /proc/mounts | awk '{print $1}'
		return 0
	fi
	mkdir -p "$ESP_MNT"
	for n in cache cache_b CACHE; do
		d=$(part "$n") || continue
		[ -n "$d" ] && is_fat "$d" || continue
		for mp in /cache; do
			[ "$(grep " $mp " /proc/mounts 2>/dev/null | awk '{print $1}')" = "$d" ] && umount "$mp" 2>/dev/null
		done
		mount -t vfat -o rw "$d" "$ESP_MNT" 2>/dev/null || continue
		if [ -f "$ESP_MNT/EFI/Microsoft/Boot/BCD" ] || [ -f "$ESP_MNT/efi/microsoft/boot/bcd" ]; then
			echo "$d"
			return 0
		fi
		umount "$ESP_MNT" 2>/dev/null
	done
	return 1
}

umount_esp() {
	sync
	umount "$ESP_MNT" 2>/dev/null
}

# Which system "Continue" will start: Windows when the ACTIVE slot's userdata
# (the plain name) is the NTFS Windows volume.
active_system() {
	d=$(part userdata)
	if [ -n "$d" ] && is_ntfs "$d"; then echo Windows; else echo Android; fi
}

pick_outdir() {
	grep -q ' /sdcard ' /proc/mounts 2>/dev/null || mount /sdcard >/dev/null 2>&1
	grep -q ' /data ' /proc/mounts 2>/dev/null || mount /data >/dev/null 2>&1
	for base in /sdcard /data/media/0 /data/media /external_sd /tmp; do
		[ -d "$base" ] || continue
		if mkdir -p "$base/WinRE" 2>/dev/null && touch "$base/WinRE/.w" 2>/dev/null; then
			rm -f "$base/WinRE/.w"
			echo "$base/WinRE"
			return 0
		fi
	done
	mkdir -p /tmp/WinRE 2>/dev/null
	echo /tmp/WinRE
}
