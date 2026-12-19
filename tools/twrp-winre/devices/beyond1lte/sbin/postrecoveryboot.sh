#!/sbin/sh
# SPDX-License-Identifier: BSD-2-Clause-Patent
#
# postrecoveryboot.sh - TWRP runs this once per boot (main() in twrp.cpp). On the
# Galaxy S10 WinRE recovery it:
#   1. neutralises a custom theme (/sdcard/TWRP/theme/ui.zip overrides the theme
#      baked into this image and survives a reflash - see the star2lte notes in
#      tools/twrp-winre/overlay/sbin/postrecoveryboot.sh);
#   2. removes a stale openrecoveryscript (TWRP replays it at boot);
#   3. tells the home screen which system "Continue" starts (property
#      s10woa.next: Windows when the active slot's userdata is the NTFS Windows
#      volume, Android otherwise);
#   4. starts the install-status watcher.
# Best-effort; must never abort the boot.

LOG=/tmp/winre-selfheal.log
exec >>"$LOG" 2>&1
echo "=== winre self-heal (beyond1lte): $(date 2>/dev/null) ==="
. /sbin/s10woa-lib.sh

NEXT=$(active_system)
setprop s10woa.next "$NEXT"
echo "active slot starts: $NEXT"
# the home tile "Use another operating system" (slot switch): what the other slot starts
if [ -n "$(part userdata_b)" ]; then
	if [ "$NEXT" = Windows ]; then OTHER=Android; else OTHER=Windows; fi
	setprop s10woa.other "$OTHER"
	setprop s10woa.switch_desc "Switch the dual boot slot to $OTHER"
else
	setprop s10woa.other ""
	setprop s10woa.switch_desc "No second slot: this phone is single boot"
fi
echo "other slot: $(getprop s10woa.other)"

for zip in /data/media/0/TWRP/theme/ui.zip /data/media/TWRP/theme/ui.zip /sdcard/TWRP/theme/ui.zip; do
	[ -f "$zip" ] || continue
	echo "stale custom theme: $zip"
	mv -f "$zip" "$zip.disabled" 2>/dev/null || rm -f "$zip" 2>/dev/null
done
for stale in /cache/recovery/openrecoveryscript /data/cache/recovery/openrecoveryscript; do
	[ -f "$stale" ] && echo "removing stale ORS: $stale" && rm -f "$stale" 2>/dev/null
done
sync
echo "=== done ==="

if [ -x /sbin/winre-statuswatch.sh ]; then
	setsid /sbin/winre-statuswatch.sh </dev/null >/dev/null 2>&1 &
	echo "started /sbin/winre-statuswatch.sh (pid $!)"
fi
exit 0
