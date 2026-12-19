// SPDX-License-Identifier: BSD-2-Clause-Patent
using System.Text;
using S9Woa.Installer.Core.Twrp;
using S9Woa.Installer.Core.Twrp.Lzma;
using Xunit;

namespace S9Woa.Installer.Core.Tests;

/// <summary>
/// The Galaxy S10 (beyond1lte) WinRE build: header v1 parsing, the learned cpio
/// alignment and the device's own pages and scripts. The end-to-end test needs the
/// official twrp-3.7.0_9-1-beyond1lte.img in S10WOA_TWRP_IMAGE and skips without it.
/// </summary>
public class WinReBeyond1Tests
{
    private static string? ReferenceImage()
    {
        var p = Environment.GetEnvironmentVariable("S10WOA_TWRP_IMAGE");
        return !string.IsNullOrEmpty(p) && File.Exists(p) ? p : null;
    }

    [Fact]
    public void DeviceTableNamesBothPhones()
    {
        Assert.Equal(WinReDevice.Beyond1Lte, WinReDevice.For("BEYOND1LTE"));
        Assert.Equal(WinReDevice.Star2Lte, WinReDevice.For("star2lte"));
        Assert.Null(WinReDevice.For("beyond0lte"));
        Assert.Equal(16_512L * 4096, WinReDevice.Beyond1Lte.RecoveryBytes);
    }

    [Fact]
    public void Beyond1PagesAndScriptsAreEmbedded()
    {
        var xml = Encoding.UTF8.GetString(WinReResources.Bytes(WinReDevice.Beyond1Lte.ThemeResource));
        Assert.Contains("winre-actions.sh clear-flag", xml, StringComparison.Ordinal);
        Assert.DoesNotContain("winre-pram.sh", xml, StringComparison.Ordinal);
        var sbin = WinReResources.Folder(WinReDevice.Beyond1Lte.SbinFolder);
        Assert.Contains("s10woa-lib.sh", sbin.Keys);
        Assert.Contains("winre-actions.sh", sbin.Keys);
    }

    [Fact]
    public void HeaderV1RoundTripsAndMovesTheDtbo()
    {
        // A synthetic v1 image: page 2048, kernel 3000 B, ramdisk 5000 B, dtbo 700 B.
        const int page = 2048;
        var header = new byte[page];
        "ANDROID!"u8.CopyTo(header);
        BitConverter.GetBytes(3000u).CopyTo(header, 0x08);
        BitConverter.GetBytes(5000u).CopyTo(header, 0x10);
        BitConverter.GetBytes((uint)page).CopyTo(header, 0x24);
        BitConverter.GetBytes(1u).CopyTo(header, 0x28);
        var dtOff = page + 4096 + 6144;
        BitConverter.GetBytes(700u).CopyTo(header, 0x660);
        BitConverter.GetBytes((ulong)dtOff).CopyTo(header, 0x664);
        BitConverter.GetBytes(1648u).CopyTo(header, 0x66C);
        var blob = new byte[dtOff + page];
        header.CopyTo(blob, 0);
        new Random(7).NextBytes(blob.AsSpan(page, 3000));
        new Random(8).NextBytes(blob.AsSpan(page + 4096, 5000));
        new Random(9).NextBytes(blob.AsSpan(dtOff, 700));

        var boot = AndroidBootImage.Parse(blob);
        Assert.Equal(1, boot.HeaderVersion);
        Assert.Equal(700, boot.Dt.Length);
        Assert.True(boot.Serialize(refreshId: false).AsSpan().SequenceEqual(blob));

        boot.Ramdisk = new byte[9000];                  // grows by one page
        var re = AndroidBootImage.Parse(boot.Serialize(refreshId: true));
        Assert.Equal(1, re.HeaderVersion);
        Assert.True(re.Dt.AsSpan().SequenceEqual(blob.AsSpan(dtOff, 700)));
    }

    [Fact]
    public void BuildsTheS10RecoveryFromTheOfficialImage()
    {
        var path = ReferenceImage();
        if (path is null)
        {
            return;
        }
        var baseBytes = File.ReadAllBytes(path);
        Assert.Equal(WinReDevice.Beyond1Lte, WinReTwrpBuilder.DeviceOf(baseBytes));
        var boot = AndroidBootImage.Parse(baseBytes);
        Assert.Equal(1, boot.HeaderVersion);
        Assert.True(boot.Serialize(refreshId: false).AsSpan().SequenceEqual(baseBytes));
        var plain = LzmaAlone.Decompress(boot.Ramdisk);
        var cpio = CpioArchive.Parse(plain);
        Assert.Equal(256, cpio.Align);
        Assert.True(cpio.Serialize().AsSpan().SequenceEqual(plain));

        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null && !Directory.Exists(Path.Combine(dir.FullName, "tools", "twrp-winre", "fonts")))
        {
            dir = dir.Parent;
        }
        Assert.NotNull(dir);
        var fonts = Path.Combine(dir!.FullName, "tools", "twrp-winre", "fonts");
        var report = new List<string>();
        var result = new WinReTwrpBuilder().Build(baseBytes, fontsDirectory: Path.GetFullPath(fonts), report: report);
        Assert.True(result.Bytes <= WinReDevice.Beyond1Lte.RecoveryBytes);

        var built = AndroidBootImage.Parse(result.Image);
        Assert.Equal(1, built.HeaderVersion);
        Assert.True(built.Kernel.AsSpan().SequenceEqual(boot.Kernel));   // no kernel patch on the S10
        Assert.True(built.Dt.AsSpan().SequenceEqual(boot.Dt));
        var ram = CpioArchive.Parse(LzmaAlone.Decompress(built.Ramdisk));
        Assert.NotNull(ram.Get("sbin/s10woa-lib.sh"));
        Assert.NotNull(ram.Get("sbin/winre-statuswatch.sh"));
        Assert.Null(ram.Get("sbin/winre-pram.sh"));
        Assert.Null(ram.Get("sbin/s9woa/rwd1_ack.ko"));
        var stamp = Encoding.UTF8.GetString(ram.Get("twres/winre-build.txt")!.Data);
        Assert.Contains("device=beyond1lte", stamp, StringComparison.Ordinal);
        Assert.Contains("fonts=open", stamp, StringComparison.Ordinal);
        Assert.Contains("clear-flag", Encoding.UTF8.GetString(ram.Get("twres/winre.xml")!.Data), StringComparison.Ordinal);
        // s10-0.2 card art: every s10_* resource the pages name is declared in ui.xml and present as a PNG.
        var winreXml = Encoding.UTF8.GetString(ram.Get("twres/winre.xml")!.Data);
        var uiXml = Encoding.UTF8.GetString(ram.Get("twres/ui.xml")!.Data);
        var named = System.Text.RegularExpressions.Regex.Matches(winreXml, "resource=\"(s10_\\w+)\"").Select(m => m.Groups[1].Value).Distinct().ToList();
        Assert.Contains("s10_card", named);
        foreach (var n in named)
        {
            Assert.Contains($"<image name=\"{n}\" filename=\"{n}\" retainaspect=\"1\"/>", uiXml, StringComparison.Ordinal);
            Assert.NotNull(ram.Get($"twres/images/{n}.png"));
        }
        Assert.Contains("version=s10-0.5", stamp, StringComparison.Ordinal);
        // s10-0.5: the stock "Keep System Read only?" page is replaced by the S10 auto-answer page
        var portraitXml = Encoding.UTF8.GetString(ram.Get("twres/portrait.xml")!.Data);
        Assert.Contains("<page name=\"system_readonly_stock\">", portraitXml, StringComparison.Ordinal);
        Assert.DoesNotContain("<page name=\"system_readonly\">", portraitXml, StringComparison.Ordinal);
        Assert.Contains("tw_never_show_system_ro_page=1", winreXml, StringComparison.Ordinal);
        // s10-0.4: spinner + tick animations declared and present, the S10 splash in place
        Assert.Contains("<animation name=\"s10spin\" filename=\"s10spin\" retainaspect=\"1\"/>", uiXml, StringComparison.Ordinal);
        Assert.NotNull(ram.Get("twres/images/s10spin001.png"));
        Assert.NotNull(ram.Get("twres/images/s10check030.png"));
        Assert.Contains("s10_logo", Encoding.UTF8.GetString(ram.Get("twres/splash.xml")!.Data), StringComparison.Ordinal);
        Assert.Contains("winre_slot_run", winreXml, StringComparison.Ordinal);
        // s10-0.3: the slot switch tool is in /sbin, executable, aarch64
        var slot = ram.Get("sbin/s10slot");
        Assert.NotNull(slot);
        Assert.Equal(0xB7, slot!.Data[18]);
        Assert.Contains("slot-switch", winreXml, StringComparison.Ordinal);
    }
}
