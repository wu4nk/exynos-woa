// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// s10slot - switch the Samsung Dualboot slot (David42069 / ExtremeXT layout) on the Galaxy S10 by renaming GPT
// entries, the same renames their Slot Switcher zip makes with parted, without parted / jq / bc.
//
//   s10slot status <disk>            print every slot pair and which partition number holds the plain name
//   s10slot switch <disk> [--dry-run] swap the names of every pair X / X_b that exists (system vendor product odm
//                                    cache efs userdata super prism optics), rewrite the primary AND the backup
//                                    GPT with fresh CRC32s, read both back and verify.
//   s10slot num <disk> <name>        partition number of <name> (exit 1 if none)
//
// Names compare up to the first UTF-16 NUL ("system\0b" left by parted == "system"); new names are written with
// the rest of the 36-unit field zeroed. Partition sizes, GUIDs and LBAs never change. The boot / recovery / dtb /
// dtbo *contents* swap of the zip is done by the caller with dd (winre-slot.sh); this tool only touches GPT names.
//
// Freestanding (no libc): raw Linux syscalls, so one static binary runs in any recovery. Built for aarch64 (the
// phone) and x86_64 (host tests against notes/data/beyond1-gpt-dualboot-20261115.bin) by build.sh.

typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
typedef unsigned long u64;
typedef long i64;

#if defined(__aarch64__)
#define SYS_openat 56
#define SYS_close 57
#define SYS_read 63
#define SYS_write 64
#define SYS_pread64 67
#define SYS_pwrite64 68
#define SYS_fsync 82
#define SYS_exit 93
#define SYS_ioctl 29
#define SYS_lseek 62
static i64 sc(i64 n, i64 a, i64 b, i64 c, i64 d) {
	register i64 x8 __asm__("x8") = n, x0 __asm__("x0") = a, x1 __asm__("x1") = b, x2 __asm__("x2") = c,
		x3 __asm__("x3") = d;
	__asm__ volatile("svc 0" : "+r"(x0) : "r"(x8), "r"(x1), "r"(x2), "r"(x3) : "memory");
	return x0;
}
#elif defined(__x86_64__)
#define SYS_read 0
#define SYS_write 1
#define SYS_close 3
#define SYS_lseek 8
#define SYS_pread64 17
#define SYS_pwrite64 18
#define SYS_ioctl 16
#define SYS_fsync 74
#define SYS_exit 60
#define SYS_openat 257
static i64 sc(i64 n, i64 a, i64 b, i64 c, i64 d) {
	i64 r;
	register i64 r10 __asm__("r10") = d;
	__asm__ volatile("syscall" : "=a"(r) : "a"(n), "D"(a), "S"(b), "d"(c), "r"(r10) : "rcx", "r11", "memory");
	return r;
}
#else
#error unsupported architecture
#endif

#define AT_FDCWD -100
#define O_RDONLY 0
#define O_RDWR 2
#define BLKSSZGET 0x1268

void *memset(void *d, int c, u64 n) { u8 *p = d; while (n--) *p++ = (u8)c; return d; }
void *memcpy(void *d, const void *s, u64 n) { u8 *a = d; const u8 *b = s; while (n--) *a++ = *b++; return d; }
int memcmp(const void *x, const void *y, u64 n) {
	const u8 *a = x, *b = y;
	for (; n; n--, a++, b++) if (*a != *b) return *a - *b;
	return 0;
}
static u64 slen(const char *s) { u64 n = 0; while (s[n]) n++; return n; }
static int seq(const char *a, const char *b) { while (*a && *a == *b) a++, b++; return *a == *b; }

static void out(int fd, const char *s) { sc(SYS_write, fd, (i64)s, (i64)slen(s), 0); }
static void say(const char *s) { out(1, s); }
static void err(const char *s) { out(2, s); }
static void num(u64 v) {
	char b[24]; int i = 23; b[i] = 0;
	if (!v) b[--i] = '0';
	while (v) { b[--i] = (char)('0' + v % 10); v /= 10; }
	say(b + i);
}
static void die(const char *s) { err("s10slot: "); err(s); err("\n"); sc(SYS_exit, 2, 0, 0, 0); for (;;) {} }

static u32 crc_tab[256];
static void crc_init(void) {
	for (u32 i = 0; i < 256; i++) {
		u32 c = i;
		for (int k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1;
		crc_tab[i] = c;
	}
}
static u32 crc32(const u8 *p, u64 n) {
	u32 c = 0xFFFFFFFFu;
	while (n--) c = crc_tab[(c ^ *p++) & 0xFF] ^ (c >> 8);
	return c ^ 0xFFFFFFFFu;
}
static u32 rd32(const u8 *p) { return p[0] | p[1] << 8 | p[2] << 16 | (u32)p[3] << 24; }
static u64 rd64(const u8 *p) { return rd32(p) | (u64)rd32(p + 4) << 32; }
static void wr32(u8 *p, u32 v) { p[0] = (u8)v; p[1] = (u8)(v >> 8); p[2] = (u8)(v >> 16); p[3] = (u8)(v >> 24); }

#define MAXENT (128 * 128)
static u8 hdr[4096], bhdr[4096], ents[MAXENT], bents[MAXENT], chk[MAXENT];
static u64 ss;            // logical sector size
static u32 n_ent, ent_sz;
static u64 ent_lba, alt_lba;

static void pread_all(int fd, void *b, u64 n, u64 off) {
	if (sc(SYS_pread64, fd, (i64)b, (i64)n, (i64)off) != (i64)n) die("read failed");
}
static void pwrite_all(int fd, const void *b, u64 n, u64 off) {
	if (sc(SYS_pwrite64, fd, (i64)b, (i64)n, (i64)off) != (i64)n) die("write failed");
}

// Header CRC over header_size bytes with the CRC field zeroed.
static int hdr_ok(u8 *h) {
	u32 hs = rd32(h + 12), want = rd32(h + 16);
	if (memcmp(h, "EFI PART", 8) || hs < 92 || hs > ss) return 0;
	wr32(h + 16, 0);
	u32 got = crc32(h, hs);
	wr32(h + 16, want);
	return got == want;
}
static void hdr_fix(u8 *h, u32 ecrc) {
	wr32(h + 88, ecrc);
	wr32(h + 16, 0);
	wr32(h + 16, crc32(h, rd32(h + 12)));
}

static void load(int fd) {
	u32 bs = 0;
	ss = 0;
	if (sc(SYS_ioctl, fd, BLKSSZGET, (i64)&bs, 0) == 0 && (bs == 512 || bs == 4096)) ss = bs;
	if (!ss) {          // a plain file (host test): find the header
		u8 t[8];
		pread_all(fd, t, 8, 4096);
		ss = memcmp(t, "EFI PART", 8) ? 512 : 4096;
	}
	pread_all(fd, hdr, ss, ss);
	if (!hdr_ok(hdr)) die("primary GPT header missing or CRC bad - not touching this disk");
	ent_lba = rd64(hdr + 72);
	alt_lba = rd64(hdr + 32);
	n_ent = rd32(hdr + 80);
	ent_sz = rd32(hdr + 84);
	if (ent_sz < 128 || (u64)n_ent * ent_sz > MAXENT) die("unexpected GPT entry array size");
	pread_all(fd, ents, (u64)n_ent * ent_sz, ent_lba * ss);
	if (crc32(ents, (u64)n_ent * ent_sz) != rd32(hdr + 88)) die("primary GPT entry CRC bad - not touching this disk");
}

// name of entry i into ascii (non-ascii -> '?'), stopping at the first NUL
static void name_of(const u8 *base, u32 i, char *o) {
	const u8 *e = base + (u64)i * ent_sz + 56;
	int k = 0;
	for (; k < 36; k++) {
		u16 c = (u16)(e[2 * k] | e[2 * k + 1] << 8);
		if (!c) break;
		o[k] = c < 128 ? (char)c : '?';
	}
	o[k] = 0;
}
static int used(const u8 *base, u32 i) {
	const u8 *e = base + (u64)i * ent_sz;
	for (int k = 0; k < 16; k++) if (e[k]) return 1;
	return 0;
}
static int find(const u8 *base, const char *n) {
	char b[40];
	int hit = -1;
	for (u32 i = 0; i < n_ent; i++) {
		if (!used(base, i)) continue;
		name_of(base, i, b);
		if (seq(b, n)) {
			if (hit >= 0) die("two partitions with the same name - refusing");
			hit = (int)i;
		}
	}
	return hit;
}
static void set_name(u8 *base, u32 i, const char *n) {
	u8 *e = base + (u64)i * ent_sz + 56;
	memset(e, 0, 72);
	for (int k = 0; n[k] && k < 35; k++) e[2 * k] = (u8)n[k];
}

static const char *PAIRS[] = {"system", "vendor", "product", "odm", "cache", "efs", "userdata", "super", "prism", "optics", 0};

static void status(void) {
	char b[40];
	for (int p = 0; PAIRS[p]; p++) {
		int a, z;
		const char *n = PAIRS[p];
		char nb[40];
		u64 l = slen(n);
		memcpy(nb, n, l);
		memcpy(nb + l, "_b", 3);
		a = find(ents, n);
		z = find(ents, nb);
		if (a < 0 && z < 0) continue;
		say(n); say(" "); if (a >= 0) num((u64)a + 1); else say("-");
		say(" "); say(nb); say(" "); if (z >= 0) num((u64)z + 1); else say("-");
		say("\n");
	}
	(void)b;
}

static int do_switch(int fd, int dry) {
	char nb[40];
	int swapped = 0;
	for (int p = 0; PAIRS[p]; p++) {
		const char *n = PAIRS[p];
		u64 l = slen(n);
		memcpy(nb, n, l);
		memcpy(nb + l, "_b", 3);
		int a = find(ents, n), z = find(ents, nb);
		if (a < 0 || z < 0) continue;
		say(dry ? "would rename " : "rename "); num((u64)a + 1); say(" "); say(n); say(" -> "); say(nb);
		say(",  "); num((u64)z + 1); say(" "); say(nb); say(" -> "); say(n); say("\n");
		set_name(ents, (u32)a, nb);
		set_name(ents, (u32)z, n);
		swapped++;
	}
	if (!swapped) die("no slot pairs (X and X_b) found - is this a dual boot layout?");
	if (find(ents, "userdata") < 0 || find(ents, "userdata_b") < 0) die("userdata pair missing - refusing");
	if (dry) return 0;

	u64 len = (u64)n_ent * ent_sz;
	u32 ecrc = crc32(ents, len);
	// backup header first (read + check), so a bad backup aborts before anything is written
	pread_all(fd, bhdr, ss, alt_lba * ss);
	if (!hdr_ok(bhdr)) die("backup GPT header missing or CRC bad - nothing written");
	u64 bent_lba = rd64(bhdr + 72);
	if (rd32(bhdr + 80) != n_ent || rd32(bhdr + 84) != ent_sz) die("backup GPT geometry differs - nothing written");
	pread_all(fd, bents, len, bent_lba * ss);

	// primary: entries, then header
	pwrite_all(fd, ents, len, ent_lba * ss);
	hdr_fix(hdr, ecrc);
	pwrite_all(fd, hdr, ss, ss);
	// backup: same entries at its own LBA, its own header
	pwrite_all(fd, ents, len, bent_lba * ss);
	hdr_fix(bhdr, ecrc);
	pwrite_all(fd, bhdr, ss, alt_lba * ss);
	sc(SYS_fsync, fd, 0, 0, 0);

	// verify both copies
	pread_all(fd, hdr, ss, ss);
	pread_all(fd, chk, len, ent_lba * ss);
	if (!hdr_ok(hdr) || memcmp(chk, ents, len) || crc32(chk, len) != rd32(hdr + 88)) die("primary GPT verify FAILED");
	pread_all(fd, bhdr, ss, alt_lba * ss);
	pread_all(fd, chk, len, bent_lba * ss);
	if (!hdr_ok(bhdr) || memcmp(chk, ents, len) || crc32(chk, len) != rd32(bhdr + 88)) die("backup GPT verify FAILED");
	say("GPT written and verified (primary + backup), "); num((u64)swapped); say(" pair(s) swapped\n");
	return 0;
}

static int main2(int argc, char **argv) {
	crc_init();
	if (argc < 3) {
		err("usage: s10slot status <disk> | switch <disk> [--dry-run] | num <disk> <name>\n");
		return 2;
	}
	int sw = seq(argv[1], "switch");
	int dry = argc > 3 && seq(argv[3], "--dry-run");
	int fd = (int)sc(SYS_openat, AT_FDCWD, (i64)argv[2], (sw && !dry) ? O_RDWR : O_RDONLY, 0);
	if (fd < 0) die("cannot open the disk");
	load(fd);
	int rc = 0;
	if (seq(argv[1], "status")) status();
	else if (sw) rc = do_switch(fd, dry);
	else if (seq(argv[1], "num") && argc > 3) {
		int i = find(ents, argv[3]);
		if (i < 0) rc = 1; else { num((u64)i + 1); say("\n"); }
	} else { err("unknown command\n"); rc = 2; }
	sc(SYS_close, fd, 0, 0, 0);
	return rc;
}

__attribute__((used)) void cstart(i64 *sp) {
	int argc = (int)sp[0];
	char **argv = (char **)(sp + 1);
	sc(SYS_exit, main2(argc, argv), 0, 0, 0);
}

#if defined(__aarch64__)
__asm__(".global _start\n_start:\n mov x0, sp\n and sp, x0, #~15\n bl cstart\n");
#else
__asm__(".global _start\n_start:\n mov %rsp, %rdi\n and $-16, %rsp\n call cstart\n");
#endif
