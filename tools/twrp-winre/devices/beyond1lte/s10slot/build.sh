#!/bin/sh
# Builds s10slot for the phone (aarch64) and the host (x86_64, tests). Static, no libc. clang + ld.lld.
set -e
cd "$(dirname "$0")"
F="-Os -ffreestanding -fno-builtin -fno-stack-protector -fno-pic -static -nostdlib -fuse-ld=lld -Wall -Wextra -Wl,--gc-sections -Wl,-s"
clang --target=aarch64-linux-gnu $F -o s10slot s10slot.c
clang --target=x86_64-linux-gnu $F -o s10slot-host s10slot.c
ls -l s10slot s10slot-host
