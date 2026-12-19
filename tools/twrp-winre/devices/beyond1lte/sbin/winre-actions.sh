#!/sbin/sh
# SPDX-License-Identifier: BSD-2-Clause-Patent
#
# winre-actions.sh - the Troubleshoot actions of the Galaxy S10 (beyond1lte) WinRE
# recovery.
#
#   repair-volume   unmount /data, run fsck.ntfs (ntfs-3g's ntfsfix) on the Windows
#                   volume, remount. Only a volume that is NTFS is touched.
#   repair-boot     fsck.fat -a on the Windows boot partition (the ESP: FAT and
#                   holding \EFI\Microsoft\Boot\BCD). Never reformats.
#   clear-flag      remove \WINRUN.FLG from the ESP. The UEFI (BootLogDxe, the
#                   "boot pair", notes/beyond1-port.md 2026-11-16) leaves it before
#                   starting Windows; after a crash, a forced reset or a cold power
#                   on it sends the phone here once. Removing it makes the next
#                   restart go straight to Windows.
#   uefi-log        the last lines of \UEFILOG.TXT and its BootLog lines.
#   stay-on         create \S10EDIAG\stay.flg: the first failed start in a row goes
#                   back into Windows, only the second comes here (stay-s10.ps1 on).
#   stay-off        remove it: every unclean end comes here once (the default).
#   stay-toggle     on if it is off, off if it is on (the Advanced options tile).
#   slot-status     the dual boot slots (Samsung Dualboot, David42069 / ExtremeXT layout) and what each starts.
#   slot-switch     switch the slot exactly as their Slot Switcher zip (V5.1) does: swap the CONTENTS of
#                   boot / recovery / dtb / dtbo with their *_b twins (dd, each copy read back and compared), then
#                   swap the GPT names of every X / X_b pair (system vendor product odm cache efs userdata ...)
#                   with /sbin/s10slot (primary + backup GPT, CRCs, verified). Restart afterwards: the kernel
#                   keeps the old names until then.
#
# Every action prints a plain report that /sbin/winre-gui.sh streams onto the WinRE
# output page, and saves it to <storage>/WinRE/actions-latest.txt. Nothing here
# reformats or deletes user data.

set -u
. /sbin/s10woa-lib.sh

repair_volume() {
	echo "Repair Windows volume"
	echo "====================="
	echo ""
	dev=$(windows_volume) || { echo "No NTFS Windows volume found (userdata / userdata_b). Nothing was changed."; return 1; }
	echo "Windows volume: $dev"
	# /data may be the ntfs-3g FUSE mount (its source is not always the block
	# node), so /sdcard and /data are unmounted whenever they are mounted.
	for mp in /sdcard /data; do
		if grep -q " $mp " /proc/mounts 2>/dev/null; then
			umount "$mp" 2>/dev/null || umount -l "$mp" 2>/dev/null
		fi
	done
	if grep -q "^$dev " /proc/mounts 2>/dev/null; then
		echo "WARNING: the volume is still mounted; the check may refuse to run."
	fi
	echo ""
	echo "-- fsck.ntfs -------------------------------------------------"
	# ntfsfix: fixes fundamental inconsistencies, resets the journal and schedules
	# Windows' own chkdsk. It does not delete files.
	if command -v fsck.ntfs >/dev/null 2>&1; then
		fsck.ntfs "$dev" 2>&1
		rc=$?
		echo "fsck.ntfs exit code: $rc"
	else
		echo "fsck.ntfs is not present in this recovery."
		rc=127
	fi
	echo ""
	if [ "$rc" = "0" ]; then
		echo "Check complete. Windows will finish the repair on its next start."
	else
		echo "Check finished with warnings (code $rc). See the report above."
	fi
	return 0
}

repair_boot() {
	echo "Repair boot partition"
	echo "====================="
	echo ""
	command -v fsck.fat >/dev/null 2>&1 || { echo "fsck.fat is not present in this recovery."; return 1; }
	dev=$(mount_esp) || { echo "No Windows boot partition found (FAT with \\EFI\\Microsoft\\Boot\\BCD on cache / cache_b). Nothing was changed."; return 1; }
	echo "Boot partition (ESP): $dev"
	umount_esp
	echo ""
	echo "-- fsck.fat --------------------------------------------------"
	fsck.fat -a "$dev" 2>&1
	echo "fsck.fat exit code: $?"
	echo ""
	echo "Done. The boot partition was checked in place; nothing was reformatted."
	return 0
}

clear_flag() {
	echo "Clear boot flag"
	echo "==============="
	echo ""
	dev=$(mount_esp) || { echo "No Windows boot partition found. Nothing was changed."; return 1; }
	echo "Boot partition (ESP): $dev"
	if [ -f "$ESP_MNT/WINRUN.FLG" ]; then
		rm -f "$ESP_MNT/WINRUN.FLG" && echo "Removed \\WINRUN.FLG (left by a Windows start that did not end cleanly)."
	else
		echo "No \\WINRUN.FLG on the boot partition: nothing to clear."
	fi
	[ -f "$ESP_MNT/S10EDIAG/stay.flg" ] && echo "Keep Windows after a crash: ON (\\S10EDIAG\\stay.flg)" \
		|| echo "Keep Windows after a crash: off"
	umount_esp
	echo ""
	echo "The next restart goes to Windows."
	return 0
}

uefi_log() {
	echo "UEFI log"
	echo "========"
	echo ""
	dev=$(mount_esp) || { echo "No Windows boot partition found."; return 1; }
	f=$ESP_MNT/UEFILOG.TXT
	if [ ! -f "$f" ]; then
		echo "No \\UEFILOG.TXT on $dev."
		umount_esp
		return 0
	fi
	echo "$dev: UEFILOG.TXT, $(wc -c < "$f" | tr -d ' ') bytes"
	echo ""
	echo "-- boot pair ---------------------------------------------------"
	grep -a "BootLog" "$f" | tail -n 8
	echo ""
	echo "-- last lines --------------------------------------------------"
	tail -n 24 "$f" | tr -d '\r'
	cp -f "$f" "$OUT/UEFILOG.TXT" 2>/dev/null && echo "" && echo "Copied to $OUT/UEFILOG.TXT"
	[ -f "$ESP_MNT/WINPRAM.BIN" ] && cp -f "$ESP_MNT/WINPRAM.BIN" "$OUT/WINPRAM.BIN" 2>/dev/null && echo "Copied WINPRAM.BIN"
	umount_esp
	return 0
}

stay() {
	echo "Keep Windows after a crash"
	echo "=========================="
	echo ""
	dev=$(mount_esp) || { echo "No Windows boot partition found. Nothing was changed."; return 1; }
	echo "Boot partition (ESP): $dev"
	want=$1
	if [ "$want" = toggle ]; then
		if [ -f "$ESP_MNT/S10EDIAG/stay.flg" ]; then want=off; else want=on; fi
	fi
	if [ "$want" = on ]; then
		mkdir -p "$ESP_MNT/S10EDIAG" && : > "$ESP_MNT/S10EDIAG/stay.flg" && \
			echo "ON: after one failed start the phone goes back into Windows; two in a row bring it here."
	else
		rm -f "$ESP_MNT/S10EDIAG/stay.flg"
		echo "OFF: every Windows start that does not end cleanly brings the phone here once."
	fi
	umount_esp
	return 0
}

# ---------------------------------------------------------------- dual boot slots
disk_of() {
	b=$(part boot) || return 1
	[ -n "$b" ] || return 1
	echo "$b" | sed -r 's|p?[0-9]+$||'
}

slot_status() {
	echo "Dual boot slots"
	echo "==============="
	echo ""
	disk=$(disk_of) || { echo "No boot partition found."; return 1; }
	if [ ! -x /sbin/s10slot ]; then echo "/sbin/s10slot is missing from this recovery."; return 1; fi
	/sbin/s10slot status "$disk"
	echo ""
	a=$(part userdata); b=$(part userdata_b)
	if [ -z "$b" ]; then echo "No userdata_b: this phone is single boot."; return 0; fi
	if is_ntfs "$a"; then echo "Active slot starts: Windows   (the other slot: Android)"
	elif is_ntfs "$b"; then echo "Active slot starts: Android   (the other slot: Windows)"
	else echo "Neither userdata is NTFS: both slots are Android (or Windows is not installed)."; fi
}

# copies the first $3 sectors of 4096 B from $1 to $2 and compares them
copy_part() {
	dd if="$1" of="$2" bs=4096 count="$3" conv=fsync 2>/dev/null || return 1
	[ "$(dd if="$1" bs=4096 count="$3" 2>/dev/null | md5sum | cut -d' ' -f1)" = \
	  "$(dd if="$2" bs=4096 count="$3" 2>/dev/null | md5sum | cut -d' ' -f1)" ]
}
sectors() {
	f=/sys/class/block/$(basename "$1")/size
	if [ -r "$f" ]; then echo $(( $(cat "$f") / 8 )); else echo $(( $(blockdev --getsize64 "$1" 2>/dev/null || wc -c < "$1") / 4096 )); fi
}

# progress for winre_slot_run (s10-0.4): percent, text, and the result winre_slot_done branches on
prog() { setprop s10woa.pct "$1"; setprop s10woa.pcttext "$1%"; setprop s10woa.step "$2"; }
fail() { setprop s10woa.step "$1"; setprop s10woa.slot_result fail; echo "$1"; return 1; }

slot_switch() {
	setprop s10woa.slot_result running
	prog 0 "Checking the partition table"
	slot_switch_steps || { [ "$(getprop s10woa.slot_result)" = fail ] || setprop s10woa.slot_result fail; return 1; }
	prog 100 "Done"
	setprop s10woa.slot_result ok
}

slot_switch_steps() {
	echo "Switch the dual boot slot"
	echo "========================="
	echo ""
	disk=$(disk_of) || { fail "No boot partition found. Nothing was changed."; return 1; }
	[ -x /sbin/s10slot ] || { fail "/sbin/s10slot is missing. Nothing was changed."; return 1; }
	[ -n "$(part userdata_b)" ] || { fail "No second slot: this phone is single boot. Nothing was changed."; return 1; }
	if is_ntfs "$(part userdata)"; then from=Windows; to=Android; else from=Android; to=Windows; fi
	echo "Disk: $disk   now: $from   after the switch: $to"
	echo ""
	echo "-- planned GPT renames ----------------------------------------"
	/sbin/s10slot switch "$disk" --dry-run || { fail "The partition table was refused. Nothing was changed."; return 1; }
	prog 5 "Partition table checked"
	echo ""
	echo "-- swapping boot / recovery / dtb / dtbo ----------------------"
	mkdir -p /tmp/s10slot
	i=0
	for n in boot recovery dtb dtbo; do
		base=$((5 + i * 20)); i=$((i + 1))
		a=$(part "$n"); b=$(part "${n}_b")
		if [ -z "$a" ] || [ -z "$b" ]; then echo "$n: no ${n}_b, skipped"; continue; fi
		sa=$(sectors "$a"); sb=$(sectors "$b"); c=$sa; [ "$sb" -lt "$c" ] && c=$sb
		prog $((base + 2)) "Saving $n"
		dd if="$a" of=/tmp/s10slot/$n.a bs=4096 count="$c" 2>/dev/null || { fail "$n: read failed - nothing renamed"; return 1; }
		prog $((base + 8)) "Copying the other slot's $n"
		if ! copy_part "$b" "$a" "$c"; then
			copy_part /tmp/s10slot/$n.a "$a" "$c"
			fail "$n: copy ${n}_b -> $n failed; $n restored, nothing renamed"; return 1
		fi
		prog $((base + 14)) "Moving $n to the other slot"
		if ! copy_part /tmp/s10slot/$n.a "$b" "$c"; then
			fail "$n: copy $n -> ${n}_b failed - see the report"; return 1
		fi
		rm -f /tmp/s10slot/$n.a
		echo "$n <-> ${n}_b swapped and verified ($c x 4 KiB)"
	done
	echo ""
	echo "-- GPT ---------------------------------------------------------"
	sync
	prog 88 "Renaming the slot partitions"
	/sbin/s10slot switch "$disk" || { fail "Renaming failed after boot / recovery / dtb / dtbo were swapped - see the report"; return 1; }
	setprop s10woa.next "$to"
	setprop s10woa.other "$from"
	echo ""
	echo "Done. The phone starts $to after a restart. Press Restart."
}

OUT=$(pick_outdir)
LOGFILE="$OUT/actions-latest.txt"

run() {
	case "$1" in
		repair-volume) repair_volume ;;
		repair-boot)   repair_boot ;;
		clear-flag)    clear_flag ;;
		uefi-log)      uefi_log ;;
		stay-on)       stay on ;;
		stay-off)      stay off ;;
		stay-toggle)   stay toggle ;;
		slot-status)   slot_status ;;
		slot-switch)   slot_switch ;;
		*) echo "usage: winre-actions.sh [repair-volume|repair-boot|clear-flag|uefi-log|stay-on|stay-off|stay-toggle|slot-status|slot-switch]"; return 2 ;;
	esac
}

run "${1:-}" 2>&1 | tee "$LOGFILE"
echo ""
echo "Saved: $LOGFILE"
