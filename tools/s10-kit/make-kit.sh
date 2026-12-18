#!/usr/bin/env bash
# make-kit.sh — assemble the Galaxy S10 Windows kit zip (z3s-kit layout).
#   tools/s10-kit/make-kit.sh <kit-version> <uefi.img> [out-dir]
# Contents: this folder's scripts + the three driver source trees (+ drivers/include)
# + the UEFI image. Driver binaries are NOT included: build-s10.cmd builds them in EWDK.
set -euo pipefail
VER="${1:?usage: $0 <kit-version> <uefi.img> [out-dir]}"
UEFI="${2:?usage: $0 <kit-version> <uefi.img> [out-dir]}"
OUTDIR="${3:-$PWD}"
KIT="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$KIT/../.." && pwd)"
case "$(basename "$UEFI")" in beyond1lte-uefi-v*.img) ;; *) echo "UEFI must be named beyond1lte-uefi-v*.img"; exit 1;; esac
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
D="$TMP/s10-woa-kit-v$VER"
mkdir -p "$D"
cp "$KIT"/{README.md,build-s10.cmd,make-windows.ps1,set-esp-type.ps1,z3s-disk.cs,new-cert.ps1,get-wifi-fw.cmd,get-wifi-fw.sh,install-in-windows.ps1,power-s10.ps1,update-ufs.ps1,collect-logs.ps1,push-to-windows.cmd,get-logs-twrp.cmd,s10-log.cmd,kit-watch.ps1,auto-install.ps1,gpu-s10.ps1,umd-test.ps1,gpu-watch.ps1,gpu-fill.ps1,twrp-log.sh,s10-wddm-inf.ps1,gpu-validate.ps1,drag-probe.ps1,video-s10.ps1,panel-s10.ps1,touch-rescue.cmd,vibra-s10.ps1,cam-s10.ps1,mic-s10.ps1,stay-s10.ps1,camera-s10.ps1,charge-s10.ps1,camprobe-s10.ps1,perf-s10.ps1,lite-s10.ps1} "$D/"
cp "$KIT/../S10eSpeakerTrim/S10eSpeakerTrim.cs" "$D/"
mkdir -p "$D/setup" && cp "$KIT/setup/SetupComplete.cmd" "$KIT/setup/S10-install-once.cmd" "$D/setup/"
cp "$UEFI" "$D/"
for d in Exynos9820Hsi2c Exynos9820Ufs S10Touch S10eBattery Exynos9820Wlan Exynos9820WlanCx Exynos9820Audio Exynos9820Bt S10eDiag S10ePower S10eCam S10eCamera S10eIsp S10eIspDma Exynos9820Mfc MaliG76Wddm MaliG76Wddm-legacy MaliG76Probe include; do
  (cd "$REPO/drivers" && git ls-files -z "$d" | xargs -0 -I{} cp --parents {} "$D/")
done
# S10eIsp 0.3 builds tools/isp-host in: its core goes next to the project (S10eIsp.vcxproj looks in isphost\ first)
mkdir -p "$D/S10eIsp/isphost" && cp "$REPO"/tools/isp-host/{isphost.c,isphost.h,isp_compat.h,plat_win.c,plat_posix.h,mmio_plain.c,mmio_trap.h,test_front.c} "$D/S10eIsp/isphost/"
# v2.0: the Linux-built user-mode driver (tools/mesa-build/linux-build-g76.sh collect) goes into umd\ when
# UMD_DIR points at its out-umd folder; build-s10.cmd puts it into the MaliG76Wddm package.
# v2.2: UMD_DIR may list several out folders (out-umd out-x86 out-gl, colon separated): every maliumd.dll /
# maliumd32.dll / maligl.dll found goes in, with one SHA256SUMS for all.
if [ -n "${UMD_DIR:-}" ]; then
  mkdir -p "$D/umd"
  IFS=: read -ra UDIRS <<< "$UMD_DIR"
  for u in "${UDIRS[@]}"; do for f in maliumd.dll maliumd32.dll maligl.dll; do [ -f "$u/$f" ] && cp "$u/$f" "$D/umd/"; done; done
  ( cd "$D/umd" && sha256sum *.dll > SHA256SUMS )
fi
# v2.5: extra Windows tools (TOOLS_DIR: kmdstats.exe for gpu-watch v1.4) into tools\
if [ -n "${TOOLS_DIR:-}" ]; then mkdir -p "$D/tools" && cp "$TOOLS_DIR"/*.exe "$D/tools/"; fi
# v2.6: VALIDATE_DIR = tools/mesa-build/build-validate-tools.sh output (gpu-validate.ps1 tools -> tools\validate\,
# its video\ subfolder -> tools\video\ for video-s10.ps1); MEDIA_DIR = tools/mfc/mkclips-s10.sh output -> video\
# (test clips + libavcodec reference hashes + mfc_test.h264, which build-s10.cmd puts into the Exynos9820Mfc package).
if [ -n "${VALIDATE_DIR:-}" ]; then
  mkdir -p "$D/tools/validate" "$D/tools/video"
  cp -r "$VALIDATE_DIR"/*.exe "$VALIDATE_DIR/x86" "$D/tools/validate/"
  cp "$VALIDATE_DIR"/video/*.exe "$D/tools/video/"
fi
if [ -n "${MEDIA_DIR:-}" ]; then mkdir -p "$D/video" && cp "$MEDIA_DIR"/* "$D/video/"; fi
# v2.4: the legacy GPU stack's UMD (0075) when UMD_LEGACY points at its folder (maliumd.dll + SHA256SUMS)
if [ -n "${UMD_LEGACY:-}" ]; then mkdir -p "$D/umd-legacy" && cp "$UMD_LEGACY/maliumd.dll" "$UMD_LEGACY/SHA256SUMS" "$D/umd-legacy/"; fi
# v2.6.1: Windows scripts always CRLF in the kit. cmd.exe mis-finds labels in an LF batch file ("cannot find the batch
# label specified - catsign", build-s10 v1.14 2026-11-12: an editor had left the working copy LF; git's eol=crlf only
# applies at checkout, and the kit copies the working tree).
find "$D" -type f \( -iname '*.cmd' -o -iname '*.bat' -o -iname '*.ps1' \) -exec sed -i 's/\r$//; s/$/\r/' {} +
echo "s10-woa-kit v$VER  repo $(git -C "$REPO" rev-parse --short HEAD)  uefi $(basename "$UEFI")" > "$D/VERSION.txt"
(cd "$TMP" && zip -qr "$OUTDIR/s10-woa-kit-v$VER.zip" "s10-woa-kit-v$VER")
echo "$OUTDIR/s10-woa-kit-v$VER.zip"
