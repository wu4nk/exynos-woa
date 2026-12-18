# WinRE-look TWRP for the Galaxy S10 (beyond1lte)

The star2lte WinRE recovery (../../README.md) rebuilt on the official
**TWRP 3.7.0_9-1 for beyond1lte** (dl.twrp.me, sha256 `21bc9fbc…6d7b5c`, checked
by the builder). Same reskin, art, gears and open fonts; the S10 gets its own
WinRE pages (`winre.xml`) and `/sbin` actions, because its UEFI has none of the
S9+'s MISC ticket / RWD1 / P3 records.

```
python build.py --device beyond1lte --open-fonts \
    --source twrp-3.7.0_9-1-beyond1lte.img --outdir work/s10
python validate.py work/s10/ui.zip --release
```

Output: `beyond1lte-winre-recovery-s10-<ver>.img` (flash to RECOVERY: TWRP
Install > Image > Recovery, or Odin AP with the image tarred as recovery.img).
The image must fit GPT entry 15 `recovery` (67,633,152 B; ~57.8 MB today).

## What differs from star2lte

* **Boot image header v1** (recovery DTBO after the second stage): bootimg.py
  parses and re-packs it (offset field 0x664 follows the new ramdisk size), and
  the cpio tail alignment (256 here, 512 on star2lte) is learned at parse.
* **Home**: Continue (to `%property.s10woa.next%` - Windows when the active
  slot's userdata is the NTFS Windows volume, else Android; set at boot by
  `postrecoveryboot.sh`), **Use another operating system** (TWRP's Install
  page, to flash the user's own dual boot Slot Switcher zip - not shipped),
  Troubleshoot, Turn off.
* **Troubleshoot**: Repair Windows volume (`fsck.ntfs`, only on a volume whose
  boot sector says NTFS), Repair boot partition (`fsck.fat -a` on the ESP: FAT
  and holding `\EFI\Microsoft\Boot\BCD`), **Clear boot flag** (removes
  `\WINRUN.FLG`, the UEFI's boot-pair flag that sends the phone here once after
  an unclean Windows end), Advanced options.
* **Advanced**: Read the UEFI log (`\UEFILOG.TXT`, copied with `WINPRAM.BIN`
  to /sdcard/WinRE), Collect diagnostics (ESP files, dmesg, recovery log, GPT),
  Command Prompt, More options: **Keep Windows after a crash**
  (`\S10EDIAG\stay.flg` on/off), Full TWRP, Download mode, Restart to recovery.
* Partitions are never chosen by name alone (dual boot renames them): see
  `sbin/s10woa-lib.sh`. No kernel modules.
* The "Installing Windows" screen and its watcher are the shared ones
  (`/tmp/s9woa/status`), so an installer drives it the same way.

Status: built and validated offline (round-trip, reskin counts, validate.py
--release 0 leftovers, script syntax, NTFS/FAT probes on test images).
**Not yet booted on a phone.**
