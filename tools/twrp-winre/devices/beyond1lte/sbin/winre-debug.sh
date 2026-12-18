#!/sbin/sh
# SPDX-License-Identifier: BSD-2-Clause-Patent
#
# winre-debug.sh - one-tap diagnostic bundle for the Galaxy S10 WinRE recovery:
# the UEFI's own log and PRAM capture from the boot partition, the kernel and
# recovery logs, and the partition layout (dual boot slot names included).
# Written to <storage>/WinRE/debug-<time> so it survives the reboot and is
# reachable over MTP.

set -u
. /sbin/s10woa-lib.sh

STAMP=$(date +%Y%m%d-%H%M%S 2>/dev/null || echo unknown)
OUT="$(pick_outdir)/debug-$STAMP"
mkdir -p "$OUT" 2>/dev/null || { echo "Nowhere writable to collect into."; exit 1; }
echo "Collecting into $OUT"

grab() {
	label="$1"
	dest="$2"
	shift 2
	if "$@" > "$OUT/$dest" 2>&1; then
		echo "  ok      $label"
	else
		echo "  partial $label"
	fi
}

# --- UEFI ------------------------------------------------------------------
if dev=$(mount_esp); then
	for f in UEFILOG.TXT WINPRAM.BIN WINRUN.FLG S10EDIAG/stay.flg; do
		[ -f "$ESP_MNT/$f" ] && cp -f "$ESP_MNT/$f" "$OUT/esp-$(basename "$f")" 2>/dev/null && echo "  ok      ESP \\$f"
	done
	ls -laR "$ESP_MNT" > "$OUT/esp-listing.txt" 2>&1
	echo "  ok      ESP listing ($dev)"
	umount_esp
else
	echo "  absent  Windows boot partition (ESP)"
fi

# --- kernel / recovery -----------------------------------------------------
grab "dmesg"        dmesg.txt        dmesg
grab "last kmsg"    last-kmsg.txt    cat /proc/last_kmsg
grab "cmdline"      cmdline.txt      cat /proc/cmdline
grab "mounts"       mounts.txt       cat /proc/mounts
grab "recovery.log" recovery.log     cat /tmp/recovery.log
grab "winre status" winre-status.txt cat /tmp/s9woa/status
grab "statuswatch"  statuswatch.txt  cat /tmp/winre-statuswatch.log
grab "self-heal"    selfheal.txt     cat /tmp/winre-selfheal.log
if [ -d /sys/fs/pstore ]; then
	mkdir -p "$OUT/pstore"
	cp -f /sys/fs/pstore/* "$OUT/pstore/" 2>/dev/null
	echo "  ok      pstore"
fi

# --- storage topology ------------------------------------------------------
grab "partitions"   partitions.txt   cat /proc/partitions
grab "by-name"      by-name.txt      ls -la "$BYNAME"
grab "props"        getprop.txt      getprop
grab "active slot"  active.txt       active_system
# The GPT itself (primary header + entries: the first 6 blocks of sda): the dual
# boot slot names live there.
dd if=/dev/block/sda of="$OUT/gpt-sda.bin" bs=4096 count=6 2>/dev/null && echo "  ok      GPT (sda, 24 KiB)"

(cd "$(dirname "$OUT")" && ls -la "$(basename "$OUT")") > "$OUT/manifest.txt" 2>&1
echo ""
echo "Done. $(ls "$OUT" | wc -l | tr -d ' ') item(s) in:"
echo "$OUT"
