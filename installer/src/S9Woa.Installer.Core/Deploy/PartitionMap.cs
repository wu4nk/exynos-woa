// SPDX-License-Identifier: BSD-2-Clause-Patent
namespace S9Woa.Installer.Core.Deploy;

/// <summary>
/// The validated Galaxy S9+ (star2lte) partition layout the installer relies on.
/// Names are the stable <c>/dev/block/by-name</c> links (upper case on this phone;
/// lookups are case-insensitive), independent of the sd* node numbering.
/// </summary>
public static class PartitionMap
{
    /// <summary>
    /// Identity- and calibration-critical partitions to back up before anything is
    /// written. <c>EFS</c> holds the IMEI, Wi-Fi/Bluetooth MACs and serial on Exynos
    /// and is irreplaceable; the rest are backed up when present. Missing names are skipped.
    /// </summary>
    public static IReadOnlyList<string> IdentityBackup { get; } =
    [
        "EFS", "CPEFS", "PARAM", "UP_PARAM", "STEADY", "KEYSTORAGE", "PERSISTENT",
    ];

    /// <summary>A backup is only trustworthy if at least these partitions were captured.</summary>
    public static IReadOnlyList<string> RequiredBackup { get; } = ["EFS"];

    /// <summary>Partition that holds the UEFI boot image. RECOVERY keeps TWRP.</summary>
    public const string UefiTarget = "BOOT";

    /// <summary>Partition Windows is written to on this device.</summary>
    public const string WindowsTarget = "USERDATA";

    /// <summary>Partition TWRP is flashed to from Download mode.</summary>
    public const string RecoveryTarget = "RECOVERY";

    /// <summary>
    /// Second FAT32 copy of the boot files. This is DEVICE-SPECIFIC and lives on
    /// <see cref="GeometryType"/>, not here: on the S9+ the slot is SYSTEM (sda18, a
    /// 55 MiB volume the reference deployment reformatted as FAT), while on the S10e
    /// SYSTEM is a 5.98 GiB ext4 Android system that this port does not reformat - so
    /// beyond0lte has no secondary ESP at all. A constant here would be applied to
    /// whichever phone is connected, which is the bug this move removes.
    /// </summary>
    public const string EfiSystemPartition = "CACHE";

    /// <summary>
    /// Holds the Android bootloader control block. <c>boot-recovery</c> there makes the bootloader
    /// start RECOVERY; the UEFI writes it too when it gives up on Windows.
    /// </summary>
    public const string Misc = "MISC";

    /// <summary>
    /// Samsung derives GPT identifiers from names ("ANDROID MMC DISK", "ANDROID USERDATA", ...),
    /// so they are the same on every star2lte. The BCD addresses Windows by them.
    /// CONFIRMED on the S10e from its own live GPT: the disk signature is the same string, but
    /// the per-partition names there are LOWER CASE ("ANDROID userdata"), so the beyond0lte
    /// GUIDs below are different values — see notes/s10e-root-reads.md §2.
    /// </summary>
    public const string DiskGuid = "{52444e41-494f-2044-4d4d-43204449534b}";
    public const string UserdataGuid = "{52444e41-494f-2044-5553-455244415441}";
    public const string CacheGuid = "{52444e41-494f-2044-4341-434845000000}";
    public const string SystemGuid = "{52444e41-494f-2044-5359-5354454d0000}";

    /// <summary>
    /// Byte geometry of the phone's main UFS unit and of USERDATA on it. The Windows image is
    /// built on a virtual disk with exactly this layout so the NTFS volume matches USERDATA.
    /// RECOVERY is 16,638 x 4096 = 68 149 248 - the value carried here before (68 148 992) is not
    /// a whole number of 4096-byte LBAs and was a transcription slip, not a different partition.
    /// </summary>
    public static readonly GeometryType Star2Lte = new(63_963_136_000, 6_951_534_592, 57_004_785_664,
        629_145_600, 57_671_680, 68_149_248, DiskGuid, CacheGuid, UserdataGuid, "SYSTEM");

    /// <summary>
    /// Beyond0lte (SM-G970F) geometry, from Samsung's own BEYOND0LTE_EUR_OPEN.pit cross-checked
    /// against the phone, and confirmed against the live GPT read in TWRP (notes/s10e-root-reads.md
    /// §2): USERDATA is LBA 2 151 168 .. 31 234 815, i.e. 29 083 648 LBAs = 119 126 622 208 bytes.
    /// Re-read 2026-10-10 from the raw GPT entry, sysfs start/size and blockdev --getsize64 - all
    /// three agree. (The 119 126 642 688 carried here before was 5 LBAs too large and would have
    /// put NTFS's backup boot sector past the end of USERDATA.)
    /// The per-partition GUIDs there are derived from LOWER-CASE names. Never validated by an
    /// install.
    /// </summary>
    public static readonly GeometryType Beyond0Lte = new(127_943_049_216, 8_811_184_128, 119_126_622_208,
        629_145_600, 57_671_680, 67_633_152, DiskGuid,
        "{52444e41-494f-2044-6361-636865000000}",   // "ANDROID cache"
        "{52444e41-494f-2044-7573-657264617461}",   // "ANDROID userdata"
        null,                                       // no secondary ESP: SYSTEM here is a 5.98 GiB ext4 Android system
        "beyond0lte");

    /// <summary>
    /// Beyond1lte (SM-G973F, Galaxy S10) geometry, read from the live GPT of WU4NK's own phone
    /// (notes/beyond1-port.md §2, 2026-11-02). Same disk as the S10e (31 236 096 x 4096 B), but a
    /// 34-partition table: CACHE is sda31 (LBA 3 118 592 .. 3 272 191, 153 600 LBAs = 629 145 600 B),
    /// USERDATA is sda34 (LBA 3 286 272 .. 31 236 090 = 27 949 819 LBAs = 114 482 458 624 B, ending
    /// exactly at LastUsableLBA), BOOT and RECOVERY are the S10e's LBAs.
    /// PER-PHONE GUIDs: unlike the S10e, this phone's cache and userdata entries do NOT carry
    /// Samsung's name-derived identifiers - they are random GUIDs (the table has been rewritten,
    /// HeaderSize 92 with a valid backup copy). The two below are THIS phone's; another S10 will
    /// differ, and a BCD pointed at the wrong GUID will not boot. Re-read them from the target's GPT
    /// (sda LBA 2.., entries 31 and 34, unique GUID at +16) before building for another device.
    /// Never validated by an install.
    /// </summary>
    public static readonly GeometryType Beyond1Lte = new(127_943_049_216, 13_460_570_112, 114_482_458_624,
        629_145_600, 57_671_680, 67_633_152, DiskGuid,
        "{21ca1362-c5e9-45d2-b5bd-3f4dd0f30251}",   // sda31 cache    - this phone's unique GUID
        "{712bcd12-3071-4f1c-8951-9c75a5ecca08}",   // sda34 userdata - this phone's unique GUID
        null,                                       // no secondary ESP (sda25 system is ext4 Android)
        "beyond1lte");

    /// <summary>
    /// Beyond1lte with David42069's Samsung Dualboot (dual cache), read from WU4NK's GPT dump
    /// (notes/data/beyond1-gpt-dualboot-20261115.bin, notes/beyond1-port.md 2026-11-15): with the
    /// Windows slot active, by-name cache = sda39 (LBA 24 172 350 .. 24 325 950 = 153 601 LBAs =
    /// 629 149 696 B) and by-name userdata = sda45 (LBA 24 365 764 .. 31 236 090 = 28 140 859 392 B).
    /// Android's own userdata is userdata_b (sda34) and is never touched. GUIDs are this phone's;
    /// the transfer stage re-reads them from the target's GPT and retargets the BCD.
    /// The UFS driver must be the dual-boot build (board 3), whose fence keeps Android's data out.
    /// </summary>
    public static readonly GeometryType Beyond1LteDual = new(127_943_049_216, 24_365_764L * 4096, 28_140_859_392,
        629_149_696, 57_671_680, 67_633_152, DiskGuid,
        "{3b87cd3e-6af4-499e-9011-5d269e217e32}",   // sda39 "cache\0b"
        "{23ac57fc-fcd5-4dbd-92fe-ed826523f610}",   // sda45 "userdata\0b"
        null,
        "beyond1lte",
        Dual: true);

    /// <summary>The layouts a phone can be installed in ("single" = Windows replaces Android's data,
    /// "dual" = the Windows slot of a Samsung Dualboot layout). Only beyond1lte has a dual layout.</summary>
    public static GeometryType For(string? codename, string? layout) =>
        codename?.ToLowerInvariant() == "beyond1lte" && string.Equals(layout, "dual", StringComparison.OrdinalIgnoreCase)
            ? Beyond1LteDual
            : For(codename);

    public static bool HasDualLayout(string? codename) => codename?.ToLowerInvariant() == "beyond1lte";

    /// <summary>True only for a codename whose geometry this class actually carries. The
    /// installer must not fall back to a phone's layout for an unidentified device: a wrong
    /// geometry silently builds a Windows volume for the wrong disk and lets the partition
    /// stage verify against the wrong sizes.</summary>
    public static bool IsKnown(string? codename) =>
        codename?.ToLowerInvariant() is "star2lte" or "beyond0lte" or "beyond1lte";

    public static GeometryType For(string? codename) =>
        (codename?.ToLowerInvariant() switch
        {
            "star2lte" => Star2Lte,
            "beyond0lte" => Beyond0Lte,
            "beyond1lte" => Beyond1Lte,
            _ => throw new ArgumentOutOfRangeException(nameof(codename),
                $"No geometry is recorded for {(codename is null ? "an unidentified phone" : codename)}; identify the phone before any layout-dependent step."),
        });
}

/// <summary>Byte geometry and the GPT identifiers of one supported phone; see <see cref="PartitionMap.For"/>.</summary>
public sealed record GeometryType(long DiskBytes, long WindowsOffset, long WindowsBytes,
    long CacheBytes, long BootBytes, long RecoveryBytes,
    string DiskGuid, string EfiPartitionGuid, string WindowsPartitionGuid,
    string? SecondaryEspPartition, string Codename = "star2lte", bool Dual = false)
{
    /// <summary>The same layout with the phone's own disk and partition identifiers (read from its GPT).</summary>
    public GeometryType WithIds(Guid disk, Guid esp, Guid windows) => this with
    {
        DiskGuid = disk.ToString("B"),
        EfiPartitionGuid = esp.ToString("B"),
        WindowsPartitionGuid = windows.ToString("B"),
    };
}
