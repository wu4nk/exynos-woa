// SPDX-License-Identifier: BSD-2-Clause-Patent
using System.Buffers.Binary;
using System.Text;
using S9Woa.Installer.Core.Deploy;
using S9Woa.Installer.Core.Device;
using S9Woa.Installer.Core.Image;
using S9Woa.Installer.Core.Stages;
using S9Woa.Installer.Core.Toolset;

namespace S9Woa.Installer.Core.Tests;

/// <summary>The Galaxy S10 (beyond1lte) pieces of the install flow.</summary>
public class Beyond1FlowTests
{
    private const int Sector = 4096;

    [Fact]
    public void TheS10IsRecognisedButNotValidated()
    {
        var t = SupportedTarget.All.Single(x => x.Codename == "beyond1lte");
        Assert.Equal("SM-G973F", t.Model);
        Assert.False(t.Validated);
        Assert.Equal(TwrpProfiles.Beyond1Lte, TwrpProfiles.For("beyond1lte"));
        Assert.True(TwrpProfiles.Beyond1Lte.WinReSkinSupported);
        Assert.Null(BootImage.ValidateTwrp("twrp-3.7.0_9-1-beyond1lte.img") is { } r && r.Contains("does not look", StringComparison.Ordinal) ? "bad" : null);
    }

    [Fact]
    public void EveryS10StageIsExperimentalExceptTheGuidedUnlock()
    {
        foreach (var id in new[] { "image", "twrp", "backup", "partition", "transfer", "uefi", "firstboot" })
        {
            Assert.Equal(StageAvailability.Experimental, StageCatalog.Resolve(id, "beyond1lte"));
            Assert.True(StageCatalog.AutomatedFor(id, "beyond1lte"));
        }
        Assert.Equal(StageAvailability.Guided, StageCatalog.Resolve("unlock", "beyond1lte"));
        Assert.Equal(StageAvailability.Ready, StageCatalog.Resolve("transfer", "star2lte"));
    }

    [Fact]
    public void LayoutsMatchTheS10PartitionTable()
    {
        var single = PartitionMap.For("beyond1lte", null);
        var dual = PartitionMap.For("beyond1lte", "dual");
        Assert.False(single.Dual);
        Assert.True(dual.Dual);
        Assert.Equal("beyond1lte", dual.Codename);
        Assert.Equal(24_365_764L * 4096, dual.WindowsOffset);                  // sda45 start
        Assert.Equal((31_236_090L - 24_365_764 + 1) * 4096, dual.WindowsBytes); // sda45 length
        Assert.Equal((24_325_950L - 24_172_350 + 1) * 4096, dual.CacheBytes);   // sda39 length
        Assert.Equal(PartitionMap.Star2Lte, PartitionMap.For("star2lte", "dual")); // only the S10 has a dual layout
        Assert.True(PartitionMap.HasDualLayout("beyond1lte"));
        Assert.False(PartitionMap.HasDualLayout("star2lte"));
        var ids = dual.WithIds(Guid.Empty, Guid.Empty, Guid.Empty);
        Assert.Equal(Guid.Empty.ToString("B"), ids.WindowsPartitionGuid);
        Assert.Equal(dual.WindowsBytes, ids.WindowsBytes);
    }

    [Fact]
    public void DualBootDriversReplaceTheirSingleBootTwins()
    {
        var found = new[] { new DriverPackage("Exynos9820Ufs", "a"), new DriverPackage("Exynos9820Ufs-dual", "b"), new DriverPackage("S10Touch", "c"),
            new DriverPackage("S10eCam", "d"), new DriverPackage("_ufs-build", "e") };
        Assert.Equal(["Exynos9820Ufs", "S10Touch"], PhoneSettings.SelectDrivers(found, PartitionMap.Beyond1Lte).Select(d => d.Name));
        Assert.Equal(["Exynos9820Ufs-dual", "S10Touch"], PhoneSettings.SelectDrivers(found, PartitionMap.Beyond1LteDual).Select(d => d.Name));
        Assert.Empty(PhoneSettings.For(PartitionMap.Star2Lte));
        Assert.Contains(PhoneSettings.For(PartitionMap.Beyond1Lte), o => o is SetRegistryValue { Name: "NoAutoMount" });
    }

    [Fact]
    public void S10BootEntryHasNoProcessorCapAndNoIntegrityChecks()
    {
        var s10 = BootConfiguration.SettingCommands(@"C:\x\BCD", "beyond1lte").Select(a => string.Join(' ', a.Skip(4))).ToList();
        Assert.Contains("nointegritychecks on", s10);
        Assert.DoesNotContain(s10, c => c.StartsWith("numproc", StringComparison.Ordinal));
        var s9 = BootConfiguration.SettingCommands(@"C:\x\BCD").Select(a => string.Join(' ', a.Skip(4))).ToList();
        Assert.Contains("numproc 4", s9);
    }

    [Fact]
    public void VbmetaIsTheAvbtoolDisabledImage()
    {
        var v = VbmetaImage.Disabled();
        Assert.Equal(4096, v.Length);
        Assert.Equal("AVB0"u8.ToArray(), v[..4]);
        Assert.Equal(1u, BinaryPrimitives.ReadUInt32BigEndian(v.AsSpan(4)));
        Assert.Equal(3u, BinaryPrimitives.ReadUInt32BigEndian(v.AsSpan(120)));
        Assert.Equal("avbtool 1.1.0", Encoding.ASCII.GetString(v, 128, 13));
        Assert.All(v[12..120], b => Assert.Equal(0, b));
        Assert.All(v[256..], b => Assert.Equal(0, b));
    }

    /// <summary>A primary GPT run with Samsung Dualboot names (the hidden slot is "X\0b").</summary>
    private static (byte[] Region, Guid Cache, Guid Data, Guid Disk) DualRun()
    {
        var names = new[] { "cache_b", "userdata_b", "cache\0b", "userdata\0b" };
        var ids = names.Select(_ => Guid.NewGuid()).ToArray();
        var disk = Guid.NewGuid();
        var region = new byte[Sector * 5];
        var entries = region.AsSpan(Sector, 128 * 128);
        for (var i = 0; i < names.Length; i++)
        {
            var e = entries.Slice(i * 128, 128);
            new Guid("ebd0a0a2-b9e5-4433-87c0-68b6b72699c7").ToByteArray().CopyTo(e);
            ids[i].ToByteArray().CopyTo(e[16..]);
            Encoding.Unicode.GetBytes(names[i]).CopyTo(e[56..]);
        }
        var h = region.AsSpan(0, Sector);
        "EFI PART"u8.CopyTo(h);
        BinaryPrimitives.WriteInt32LittleEndian(h[12..], 92);
        BinaryPrimitives.WriteInt64LittleEndian(h[24..], 1);
        BinaryPrimitives.WriteInt64LittleEndian(h[32..], 31_236_095);
        disk.ToByteArray().CopyTo(h[56..]);
        BinaryPrimitives.WriteInt64LittleEndian(h[72..], 2);
        BinaryPrimitives.WriteInt32LittleEndian(h[80..], 128);
        BinaryPrimitives.WriteInt32LittleEndian(h[84..], 128);
        BinaryPrimitives.WriteUInt32LittleEndian(h[88..], Gpt.Crc32(entries));
        BinaryPrimitives.WriteUInt32LittleEndian(h[16..], Gpt.Crc32(h[..92]));
        return (region, ids[2], ids[3], disk);
    }

    [Fact]
    public void DualbootNamesAreComparedUpToTheirFirstNul()
    {
        var (region, cache, data, disk) = DualRun();
        Assert.Equal(cache, Gpt.PartitionId(region, Sector, 1, 1, "CACHE"));
        Assert.Equal(data, Gpt.PartitionId(region, Sector, 1, 1, "userdata"));
        Assert.Equal(disk, Gpt.DiskId(region.AsSpan(0, Sector)));
        Assert.True(Gpt.SetPartitionType(region, Sector, 1, 1, "cache", Gpt.EfiSystemType));
        Assert.Equal(Gpt.EfiSystemType, Gpt.PartitionType(region, Sector, 1, 1, "cache"));
        Assert.NotEqual(Gpt.EfiSystemType, Gpt.PartitionType(region, Sector, 1, 1, "cache_b"));
    }

    [Fact]
    public void EspShellMountsRunsAndUnmounts()
    {
        var cmd = S10BootService.WithEsp("/dev/block/by-name/cache", "true");
        Assert.StartsWith("umount /cache", cmd, StringComparison.Ordinal);
        Assert.Contains("mount -t vfat /dev/block/by-name/cache /s10woa_esp", cmd, StringComparison.Ordinal);
        Assert.EndsWith("umount /s10woa_esp; exit $r; }", cmd, StringComparison.Ordinal);
    }
}
