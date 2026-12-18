#!/sbin/sh
# SPDX-License-Identifier: BSD-2-Clause-Patent
#
# rebootsystem.sh - TWRP runs this right before every restart into "system". On the
# S10 nothing has to be cleared first (the UEFI consumes \WINRUN.FLG itself); the
# hook only records which system the active slot starts. Never blocks the reboot.

. /sbin/s10woa-lib.sh 2>/dev/null
echo "reboot system: $(date 2>/dev/null) active=$(active_system 2>/dev/null)" >> /tmp/winre-reboot.log 2>&1
exit 0
