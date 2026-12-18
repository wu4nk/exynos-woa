# Galaxy S10 (SM-G973F) Windows installer — preview

The installer app of this repository, extended for the **Samsung Galaxy S10 (Exynos, beyond1lte)**.
It builds Windows 11 ARM64 on your PC, installs this project's WinRE-look recovery on the phone,
and writes Windows, the boot files and the UEFI through it.

> **Experimental.** Every S10 step is marked *Experimental* in the app (turn on **Run experimental
> steps** on the Install page). Windows itself runs on the S10 (see `driver_status_s10.md`), but this
> automated flow has not been run end to end on a phone yet. Back up anything you care about.
> The camera is **not** part of this release.

## Files

| File | What |
|---|---|
| `S10WoaInstaller-x64.zip` / `-ARM64.zip` | the app for your PC (unzip, run `S9WoaInstaller.exe` as administrator; logs stay in `data\`) |
| `beyond1lte-winre-recovery-s10-*.img` | the WinRE-look recovery for the S10, built from the official TWRP 3.7.0_9-1 with open fonts (the app builds the same thing itself from the official TWRP) |
| `SHA256SUMS` | checksums |

## What you need

* A Windows 10/11 PC (x64 or ARM64), administrator rights, ~40 GB free.
* The S10 with an **unlocked bootloader** (OEM unlocking, then the Download-mode unlock — this wipes the phone).
* adb and the Samsung USB driver (the app's Set up page installs or points you to them).
* A Windows 11 ARM64 ISO/ESD (or let the app download one).
* The official `twrp-3.7.0_9-1-beyond1lte.img` from twrp.me (the app re-skins it into the WinRE recovery).
* **Drivers and UEFI**: on the Set up page choose a *build folder*: the S10 kit folder after
  `set S10_INSTALLER=1` + `build-s10.cmd` (v1.23+, EWDK) with `out-gpu\` and the UEFI image
  (`beyond1lte-uefi-v*.img`) in it. `S10_INSTALLER=1` builds the UFS driver for both layouts.

## Single or dual boot

* **Single boot** (default): Windows replaces Android's data (userdata ≈ 114 GB), the ESP is `cache`.
* **Dual boot** (*Keep Android* switch on the Install page): for a phone already set up with
  David42069's Samsung Dualboot, **with the Windows slot active**. Windows goes to that slot only
  (userdata ≈ 28 GB); Android's slot is never written. Switch slots with your own Slot Switcher zip —
  the recovery's *Use another operating system* opens TWRP's Install page for it.

## The recovery

Continue (to the active slot's system) · Use another operating system · Troubleshoot: Repair Windows
volume, Repair boot partition, Clear boot flag (the UEFI's "back to recovery once" flag), Advanced:
UEFI log, Collect diagnostics, Command Prompt, Keep Windows after a crash, full TWRP, Download mode.

---

### Tóm tắt tiếng Việt

App cài Windows cho Galaxy S10 (bản thử nghiệm): bật **Run experimental steps** ở trang Install.
Cần PC Windows (quyền admin), S10 đã mở khoá bootloader, file ISO Windows 11 ARM64, TWRP chính thức
`twrp-3.7.0_9-1-beyond1lte.img`, và thư mục kit đã build bằng `set S10_INSTALLER=1` + `build-s10.cmd`
(có driver + `out-gpu\` + file UEFI). Máy đang dual boot thì bật **Keep Android (dual boot)** và để
slot Windows đang active. Camera chưa có trong bản này.
