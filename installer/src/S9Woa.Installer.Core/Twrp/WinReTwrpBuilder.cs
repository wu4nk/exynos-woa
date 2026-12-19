// SPDX-License-Identifier: BSD-2-Clause-Patent
using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace S9Woa.Installer.Core.Twrp;

/// <summary>What a candidate base image is, so callers can decide how to treat it.</summary>
public enum BaseImageKind
{
    /// <summary>The official TWRP 3.7.0_9-0 for star2lte, ready to build from.</summary>
    OfficialTwrp,

    /// <summary>Already a WinRE build (from us or the research tool); flash as-is.</summary>
    WinReBuild,

    /// <summary>Neither; refuse.</summary>
    Unknown,
}

/// <summary>
/// One phone the WinRE recovery can be built for: its official TWRP (by hash), the
/// partition it must fit, the panel the gears are placed for, and which committed WinRE
/// pages, /sbin scripts and kernel modules go in. star2lte is the reference build;
/// beyond1lte (Galaxy S10) is tools/twrp-winre/devices/beyond1lte, built on the official
/// TWRP 3.7.0_9-1 (boot image header v1).
/// </summary>
public sealed record WinReDevice(string Codename, string OfficialImage, string OfficialSha256, int OfficialBytes,
    long RecoveryBytes, int PanelW, int PanelH, string ThemeResource, string SbinFolder,
    IReadOnlyList<string> SharedSbin, bool Modules, bool PowerOffPatch, string? Version, string? ImageFolder = null, string? BinFolder = null,
    string? AnimFolder = null, string? SplashResource = null, IReadOnlyList<string>? OverridePages = null)
{
    public static WinReDevice Star2Lte { get; } = new("star2lte", "twrp-3.7.0_9-0-star2lte.img",
        "f674dab0134f3c929982077b6a3a8de7df209a45c76ead80bc009381bcd835e1", 42_670_080,
        68_149_248, 1440, 2960, "theme.winre.xml", "sbin", [], Modules: true, PowerOffPatch: true, Version: null);

    /// <summary>dl.twrp.me/beyond1lte/twrp-3.7.0_9-1-beyond1lte.img (sha256 = the site's .sha256,
    /// 2026-12-18); RECOVERY = GPT entry 15, 16 512 x 4096 B; S6E3HA9 panel 1440 x 3040.</summary>
    public static WinReDevice Beyond1Lte { get; } = new("beyond1lte", "twrp-3.7.0_9-1-beyond1lte.img",
        "21bc9fbcacc330888b94677e503514cf342895b8fff1b2e3169b23e6926d7b5c", 57_370_624,
        67_633_152, 1440, 3040, "beyond1lte.winre.xml", "beyond1lte_sbin",
        ["winre-gui.sh", "winre-statuswatch.sh", "winre-ntfs-watchdog.sh"], Modules: false, PowerOffPatch: false,
        Version: "s10-0.5", ImageFolder: "beyond1lte_images", BinFolder: "beyond1lte_bin",
        AnimFolder: "beyond1lte_anim", SplashResource: "beyond1lte.splash.xml",
        OverridePages: ["system_readonly"]);

    public static IReadOnlyList<WinReDevice> All { get; } = [Star2Lte, Beyond1Lte];

    public static WinReDevice? For(string? codename) =>
        All.FirstOrDefault(d => string.Equals(d.Codename, codename, StringComparison.OrdinalIgnoreCase));
}

/// <summary>The result of a successful build.</summary>
/// <param name="Gears"><c>builtin</c>, or <c>sha256:&lt;hex&gt;</c> of the user's gear GIF the frames came from.</param>
public sealed record WinReBuildResult(byte[] Image, string Sha256, string BuilderVersion, string BaseSha256, string Gears = WinReTwrpBuilder.BuiltinGears)
{
    public int Bytes => Image.Length;
}

/// <summary>The <c>twres/winre-build.txt</c> stamp a build of this installer leaves in its ramdisk.</summary>
/// <param name="Fonts"><c>windows</c> (Segoe UI from the builder's Windows) or <c>open</c> (redistributable fonts).</param>
public sealed record WinReStamp(string Builder, string BaseSha256, string Gears, string Fonts = "windows");

/// <summary>
/// Builds the WinRE-look recovery on the end user's PC from the official TWRP
/// image: it verifies the base is exactly TWRP 3.7.0_9-0 for star2lte, applies
/// the four-byte power-off route patch to the kernel, reskins the stock theme with
/// the committed reskin.xml, replaces every stock bitmap with the original art in
/// assets/stock, adds the embedded WinRE pages, icons and gears (or, when the user
/// supplies their own UpdateOS gear GIF, frames rendered from it) and Segoe fonts
/// copied from the user's own Windows, bakes in the /sbin scripts and the GPL
/// kernel modules, patches init.recovery.usb.rc so adb survives a TWRP crash,
/// registers the ntfs-3g FUSE deadlock breaker as an init service,
/// writes a builder marker, and repacks. It asserts the output fits RECOVERY and
/// that the kernel (bar the patch), device-tree and second stage are unchanged.
/// Deterministic: the same base image, fonts and GIF produce the same bytes.
///
/// This is the C# counterpart of tools/twrp-winre/build.py and shares the same
/// committed theme, scripts and art.
/// </summary>
public sealed class WinReTwrpBuilder
{
    /// <summary>
    /// winre-2: live-progress install screen, reskin.xml templates/styles, original
    /// replacements for every stock bitmap, WinRE singleaction/action pages.
    /// </summary>
    public const string BuilderVersion = "winre-2";

    /// <summary>Marker value for the procedural gears committed with the theme.</summary>
    public const string BuiltinGears = "builtin";

    /// <summary>The marker value for frames rendered from this GIF.</summary>
    public static string GearsId(byte[]? gif) => gif is null ? BuiltinGears : "sha256:" + Sha256(gif);

    /// <summary>SHA-256 of the official twrp-3.7.0_9-0-star2lte.img from twrp.me.</summary>
    public const string OfficialTwrpSha256 = "f674dab0134f3c929982077b6a3a8de7df209a45c76ead80bc009381bcd835e1";

    /// <summary>The phone a base image is the official TWRP of (by hash; a zero-padded RECOVERY
    /// dump of it counts), or null.</summary>
    public static WinReDevice? DeviceOf(byte[] image) => WinReDevice.All.FirstOrDefault(d => MatchesOfficial(image, d));

    /// <summary>Length of that official file (its last section ends here, no partition padding).</summary>
    public const int OfficialTwrpBytes = 42_670_080;

    private const int ModuleDirMode = 0x1FF; // directory 0755 handled by cpio; files 0644.
    private const string ModulePath = "sbin/s9woa";

    private static readonly string[] FontMap =
    [
        // dest ramdisk name : Windows font file
        "winre-light.ttf:segoeuil.ttf",
        "winre-semilight.ttf:segoeuisl.ttf",
        "winre-regular.ttf:segoeui.ttf",
    ];

    /// <summary>Default Windows fonts directory.</summary>
    public static string DefaultFontsDirectory =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Fonts");

    /// <summary>
    /// The three recovery faces and where each comes from: Segoe UI (<c>segoeuil/segoeuisl/segoeui.ttf</c>)
    /// when the folder has it - the user's own Windows - or else fonts already named
    /// <c>winre-light/semilight/regular.ttf</c>, the redistributable open fonts a public build uses.
    /// </summary>
    internal static (IReadOnlyList<(string Dest, string Source)> Fonts, bool Open) ResolveFonts(string directory)
    {
        var slots = FontMap.Select(p => p.Split(':')).ToList();
        if (slots.All(s => File.Exists(Path.Combine(directory, s[1]))))
        {
            return (slots.Select(s => (s[0], Path.Combine(directory, s[1]))).ToList(), false);
        }
        if (slots.All(s => File.Exists(Path.Combine(directory, s[0]))))
        {
            return (slots.Select(s => (s[0], Path.Combine(directory, s[0]))).ToList(), true);
        }
        var missing = slots.First(s => !File.Exists(Path.Combine(directory, s[1])))[1];
        throw new InvalidOperationException(
            $"The Windows font {missing} was not found in {directory}. It is copied from your own "
            + "Windows to give the recovery the Segoe UI look; the installer cannot proceed without it.");
    }

    /// <summary>Classify a candidate .img: official TWRP, an existing WinRE build, or unknown.</summary>
    public static BaseImageKind Classify(byte[] image)
    {
        ArgumentNullException.ThrowIfNull(image);
        if (MatchesOfficial(image))
        {
            return BaseImageKind.OfficialTwrp;
        }
        try
        {
            var boot = AndroidBootImage.Parse(image);
            var cpio = CpioArchive.Parse(Lzma.LzmaAlone.Decompress(boot.Ramdisk));
            if (cpio.Get("twres/winre.xml") is not null || cpio.Get("twres/winre-build.txt") is not null
                || cpio.Get("sbin/winre-statuswatch.sh") is not null || cpio.Get("sbin/winre-pushwatch.sh") is not null)
            {
                return BaseImageKind.WinReBuild;
            }
        }
        catch (Exception e) when (e is InvalidDataException or InvalidOperationException)
        {
            // Not a boot image we understand.
        }
        return BaseImageKind.Unknown;
    }

    /// <summary>
    /// The build stamp of a WinRE image built by this installer (any version), or null for anything
    /// else - e.g. the research tool's builds, which carry no stamp.
    /// </summary>
    public static WinReStamp? ReadStamp(byte[] image)
    {
        ArgumentNullException.ThrowIfNull(image);
        try
        {
            var cpio = CpioArchive.Parse(Lzma.LzmaAlone.Decompress(AndroidBootImage.Parse(image).Ramdisk));
            if (cpio.Get("twres/winre-build.txt") is not { } entry)
            {
                return null;
            }
            var fields = Encoding.UTF8.GetString(entry.Data).Split('\n', StringSplitOptions.RemoveEmptyEntries)
                .Select(l => l.Split('=', 2))
                .Where(p => p.Length == 2)
                .ToDictionary(p => p[0].Trim(), p => p[1].Trim(), StringComparer.Ordinal);
            return fields.TryGetValue("builder", out var builder) && builder.Length > 0
                ? new WinReStamp(builder, fields.GetValueOrDefault("base_sha256", ""), fields.GetValueOrDefault("gears", ""),
                    fields.GetValueOrDefault("fonts", "windows"))
                : null;
        }
        catch (Exception e) when (e is InvalidDataException or InvalidOperationException)
        {
            return null;
        }
    }

    /// <summary>True for the official TWRP of any supported phone.</summary>
    public static bool MatchesOfficial(byte[] image) => DeviceOf(image) is not null;

    public static bool MatchesOfficial(byte[] image, WinReDevice device)
    {
        ArgumentNullException.ThrowIfNull(image);
        ArgumentNullException.ThrowIfNull(device);
        if (image.Length == device.OfficialBytes && Sha256(image) == device.OfficialSha256)
        {
            return true;
        }
        // Accept a partition dump padded with zeros to the RECOVERY size whose
        // leading OfficialBytes are the official image and the rest is zero.
        if (image.Length <= device.OfficialBytes)
        {
            return false;
        }
        return !image.AsSpan(device.OfficialBytes).ContainsAnyExcept((byte)0)
            && Sha256(image.AsSpan(0, device.OfficialBytes).ToArray()) == device.OfficialSha256;
    }

    private static byte[] OfficialPayload(byte[] image, WinReDevice device) =>
        image.Length == device.OfficialBytes ? image : image.AsSpan(0, device.OfficialBytes).ToArray();

    /// <summary>
    /// Build the WinRE recovery image. <paramref name="fontsDirectory"/> defaults
    /// to the user's Windows fonts; <paramref name="modulesDirectory"/> overrides
    /// the embedded kernel modules if supplied (else the embedded ones are used);
    /// <paramref name="gearsGif"/> is the user's own UpdateOS gear animation, whose
    /// frames then replace the procedural gears (never stored anywhere else).
    /// </summary>
    public WinReBuildResult Build(byte[] baseImage, string? fontsDirectory = null, string? modulesDirectory = null,
        IList<string>? report = null, byte[]? gearsGif = null)
    {
        ArgumentNullException.ThrowIfNull(baseImage);
        var baseSha = Sha256(baseImage);
        var device = DeviceOf(baseImage) ?? throw new InvalidOperationException(
            "This is not an official TWRP this installer builds from (checked by SHA-256): "
            + string.Join(" or ", WinReDevice.All.Select(d => d.OfficialImage))
            + ". Download the one for your phone from twrp.me and choose it on the Set up page.");
        var raw = OfficialPayload(baseImage, device);
        report?.Add($"device: {device.Codename} ({device.OfficialImage}, boot image header v{AndroidBootImage.Parse(raw).HeaderVersion})");
        fontsDirectory ??= DefaultFontsDirectory;

        var boot = AndroidBootImage.Parse(raw);
        var baseKernel = boot.Kernel;
        var baseDt = boot.Dt;
        var baseSecond = boot.Second;
        if (!boot.Serialize(refreshId: false).AsSpan().SequenceEqual(raw))
        {
            throw new InvalidOperationException("Boot image does not round-trip; refusing to build.");
        }
        if (boot.Tail.AsSpan().ContainsAnyExcept((byte)0))
        {
            throw new InvalidOperationException("Recovery partition tail is not zero fill; not safe to re-pad.");
        }

        // Power-off route patch (kernel; hash/pattern gated) - derived for star2lte's kernel only.
        if (device.PowerOffPatch)
        {
            boot.Kernel = PowerOffRoutePatch.Patch(boot.Kernel);
            report?.Add("kernel: power-off route patched (4 bytes)");
        }

        var plain = Lzma.LzmaAlone.Decompress(boot.Ramdisk);
        var cpio = CpioArchive.Parse(plain);
        if (!cpio.Serialize().AsSpan().SequenceEqual(plain))
        {
            throw new InvalidOperationException("cpio does not round-trip; refusing to build.");
        }

        var twres = cpio.Get("twres/ui.xml") is not null ? "twres" : "/twres";
        if (cpio.Get($"{twres}/ui.xml") is null)
        {
            throw new InvalidOperationException("No twres/ui.xml in the ramdisk.");
        }

        // Gears: the user's UpdateOS GIF if given, else the committed procedural frames.
        IReadOnlyList<byte[]> gearFrames;
        int gearFps;
        if (gearsGif is not null)
        {
            GearFrames.Result gears;
            try
            {
                gears = GearFrames.FromGif(gearsGif);
            }
            catch (InvalidDataException e)
            {
                throw new InvalidOperationException($"The gear animation could not be read: {e.Message}", e);
            }
            gearFrames = gears.Pngs;
            gearFps = gears.Fps;
            report?.Add($"gears: {gearFrames.Count} frame(s) from your UpdateOS GIF ({gears.MeanDelayMs:0} ms/frame, fps {gearFps})");
        }
        else
        {
            gearFrames = WinReResources.Folder("images")
                .Where(kv => kv.Key.StartsWith("winrecog", StringComparison.Ordinal))
                .OrderBy(kv => kv.Key, StringComparer.Ordinal)
                .Select(kv => kv.Value)
                .ToList();
            gearFps = 24;
            report?.Add($"gears: {gearFrames.Count} built-in frame(s)");
        }

        var vars = WinReTheme.BuildVariables(gearFps, device.PanelW, device.PanelH);
        var icons = WinReResources.IconNames();
        var reskin = WinReResources.ThemeText("reskin.xml");
        var ui = Text(cpio.Get($"{twres}/ui.xml")!);
        var portrait = Text(cpio.Get($"{twres}/portrait.xml")!);
        if (cpio.Get($"{twres}/splash.xml") is null)
        {
            throw new InvalidOperationException("No twres/splash.xml in the ramdisk.");
        }

        var winre = Encoding.UTF8.GetString(WinReResources.Bytes(device.ThemeResource));
        // Device art (beyond1lte: the s10_* cards, chips and pills of devices/beyond1lte/mkart.py).
        var deviceArt = device.ImageFolder is null
            ? new Dictionary<string, byte[]>(StringComparer.Ordinal)
            : WinReResources.Folder(device.ImageFolder).Where(kv => kv.Key.EndsWith(".png", StringComparison.Ordinal))
                .ToDictionary(kv => kv.Key[..^4], kv => kv.Value, StringComparer.Ordinal);
        var missingArt = System.Text.RegularExpressions.Regex.Matches(winre, "resource=\"(s10_\\w+)\"")
            .Select(m => m.Groups[1].Value).Distinct().Where(n => !deviceArt.ContainsKey(n)).OrderBy(n => n, StringComparer.Ordinal).ToList();
        if (missingArt.Count > 0)
        {
            throw new InvalidOperationException($"winre.xml names device images that are not embedded: {string.Join(", ", missingArt)}.");
        }
        // Device animations (beyond1lte: anim/<name>NNN.png -> <animation name="<name>">).
        var deviceAnim = device.AnimFolder is null
            ? new Dictionary<string, byte[]>(StringComparer.Ordinal)
            : WinReResources.Folder(device.AnimFolder).Where(kv => kv.Key.EndsWith(".png", StringComparison.Ordinal))
                .ToDictionary(kv => kv.Key[..^4], kv => kv.Value, StringComparer.Ordinal);
        var animNames = deviceAnim.Keys.Select(k => System.Text.RegularExpressions.Regex.Replace(k, "\\d{3}$", ""))
            .Distinct().OrderBy(n => n, StringComparer.Ordinal).ToList();
        foreach (var n in animNames.Where(n => !deviceAnim.ContainsKey(n + "001")))
        {
            throw new InvalidOperationException($"Animation {n}: no frame {n}001.png.");
        }
        var missingAnims = System.Text.RegularExpressions.Regex.Matches(winre, "<resource name=\"(s10\\w+)\"/>")
            .Select(m => m.Groups[1].Value).Distinct().Where(n => !animNames.Contains(n)).ToList();
        if (missingAnims.Count > 0)
        {
            throw new InvalidOperationException($"winre.xml names device animations that are not embedded: {string.Join(", ", missingAnims)}.");
        }
        var (uiNew, uiOps) = WinReTheme.PatchUiXml(ui, vars, icons, reskin,
            deviceArt.Keys.OrderBy(k => k, StringComparer.Ordinal).ToList(), animNames);
        var (portraitNew, portraitOps) = WinReTheme.PatchPortraitXml(portrait, winre, reskin);
        // A device theme replaces a stock page: the stock one becomes <name>_stock, winre.xml must define <name>.
        foreach (var name in device.OverridePages ?? [])
        {
            var tag = $"<page name=\"{name}\">";
            var inPortrait = CountOf(portraitNew, tag);
            if (inPortrait != 1 || CountOf(winre, tag) != 1)
            {
                throw new InvalidOperationException($"Override {name}: portrait.xml defines it {inPortrait} time(s) and winre.xml must define it once.");
            }
            portraitNew = portraitNew.Replace(tag, $"<page name=\"{name}_stock\">", StringComparison.Ordinal);
        }
        var splashNew = WinReTheme.PatchSplashXml(device.SplashResource is null
            ? WinReResources.ThemeText("splash.xml")
            : Encoding.UTF8.GetString(WinReResources.Bytes(device.SplashResource)), vars);
        report?.Add($"theme: ui.xml {uiOps} reskin op(s), portrait.xml {portraitOps} op(s), winre.xml {winre.Length} B");

        // Every stock bitmap is replaced by original art under the same name.
        var stockArt = WinReResources.Folder("stock");
        var unreplaced = cpio.Entries
            .Where(e => e.Name.StartsWith($"{twres}/images/", StringComparison.Ordinal) && e.Name.EndsWith(".png", StringComparison.Ordinal))
            .Select(e => e.Name[(twres.Length + 8)..])
            .Where(n => !stockArt.ContainsKey(n))
            .OrderBy(n => n, StringComparer.Ordinal)
            .ToList();
        if (unreplaced.Count > 0)
        {
            throw new InvalidOperationException($"Stock images without an original replacement: {string.Join(", ", unreplaced)}.");
        }
        foreach (var (name, png) in stockArt.OrderBy(k => k.Key, StringComparer.Ordinal))
        {
            cpio.PutFile($"{twres}/images/{name}", png);
        }
        report?.Add($"images: {stockArt.Count} stock image(s) replaced with original art");

        Utf8Put(cpio, $"{twres}/ui.xml", uiNew);
        Utf8Put(cpio, $"{twres}/portrait.xml", portraitNew);
        Utf8Put(cpio, $"{twres}/winre.xml", winre);
        Utf8Put(cpio, $"{twres}/splash.xml", splashNew);

        var images = WinReResources.Folder("images");
        foreach (var (name, png) in images.Where(kv => !kv.Key.StartsWith("winrecog", StringComparison.Ordinal))
                     .OrderBy(k => k.Key, StringComparer.Ordinal))
        {
            cpio.PutFile($"{twres}/images/{name}", png);
        }
        foreach (var (name, png) in deviceArt.Concat(deviceAnim).OrderBy(k => k.Key, StringComparer.Ordinal))
        {
            cpio.PutFile($"{twres}/images/{name}.png", png);
        }
        for (var i = 0; i < gearFrames.Count; i++)
        {
            cpio.PutFile($"{twres}/images/winrecog{(i + 1).ToString("000", CultureInfo.InvariantCulture)}.png", gearFrames[i]);
        }

        // Fonts: Segoe UI from the user's own Windows, or a folder of open fonts already named for
        // the recovery (winre-*.ttf, e.g. tools/twrp-winre/fonts) for a redistributable build.
        var (fonts, openFonts) = ResolveFonts(fontsDirectory);
        foreach (var (dest, src) in fonts)
        {
            cpio.PutFile($"{twres}/fonts/{dest}", File.ReadAllBytes(src));
        }
        if (openFonts)
        {
            // OFL: every copy of the fonts carries their copyright notice and license.
            foreach (var license in Directory.EnumerateFiles(fontsDirectory, "*.txt").OrderBy(f => f, StringComparer.Ordinal))
            {
                cpio.PutFile($"{twres}/fonts/winre-{Path.GetFileName(license)}", File.ReadAllBytes(license));
            }
        }
        report?.Add(openFonts ? $"fonts: open fonts from {fontsDirectory}" : "fonts: Segoe UI from this PC's Windows");

        // /sbin scripts (LF line endings, mode 0755): the device's own, plus the shared ones it names.
        var scripts = new SortedDictionary<string, byte[]>(StringComparer.Ordinal);
        foreach (var (name, data) in WinReResources.Folder(device.SbinFolder))
        {
            scripts[name] = data;
        }
        var shared = WinReResources.Folder("sbin");
        foreach (var name in device.SharedSbin)
        {
            if (!scripts.ContainsKey(name))
            {
                scripts[name] = shared.TryGetValue(name, out var data) ? data
                    : throw new InvalidOperationException($"Embedded script missing: sbin/{name}");
            }
        }
        foreach (var (name, data) in scripts)
        {
            cpio.PutFile($"sbin/{name}", NormalizeScript(data), 0x1FF); // 0755
        }
        // Device binaries (beyond1lte: s10slot, our static GPT slot renamer), byte for byte, 0755.
        if (device.BinFolder is not null)
        {
            foreach (var (name, data) in WinReResources.Folder(device.BinFolder).OrderBy(k => k.Key, StringComparer.Ordinal))
            {
                if (data.Length < 20 || data[0] != 0x7F || data[1] != (byte)'E' || data[18] != 0xB7)
                {
                    throw new InvalidOperationException($"Embedded binary {name} is not an aarch64 ELF.");
                }
                cpio.PutFile($"sbin/{name}", data, 0x1FF);
            }
        }

        // GPL kernel modules (ours), baked in (star2lte only: the S10 has no RWD1 / P3 records).
        var modules = device.Modules ? LoadModules(modulesDirectory) : [];
        foreach (var (name, data) in modules)
        {
            cpio.PutFile($"{ModulePath}/{name}", data);
        }
        report?.Add($"modules: {modules.Count} kernel module(s) baked into /{ModulePath}");

        PatchUsbRc(cpio);
        InjectNtfsWatchdog(cpio);
        report?.Add("watchdog: ntfs-3g FUSE deadlock breaker installed as an init service");

        var gearsId = GearsId(gearsGif);
        var marker = $"builder={BuilderVersion}\nbase_sha256={baseSha}\ngears={gearsId}\n" + (openFonts ? "fonts=open\n" : "");
        if (device != WinReDevice.Star2Lte)
        {
            marker += $"device={device.Codename}\n" + (device.Version is null ? "" : $"version={device.Version}\n");
        }
        Utf8Put(cpio, $"{twres}/winre-build.txt", marker);

        // Repack.
        var plainNew = cpio.Serialize();
        boot.Ramdisk = Lzma.LzmaAlone.Compress(plainNew);
        if (!Lzma.LzmaAlone.Decompress(boot.Ramdisk).AsSpan().SequenceEqual(plainNew))
        {
            throw new InvalidOperationException("Recompressed ramdisk does not decompress back; aborting.");
        }

        var img = boot.Serialize(refreshId: true, keepTail: false);
        if (img.Length > device.RecoveryBytes)
        {
            throw new InvalidOperationException(
                $"Built image does not fit RECOVERY: {img.Length:N0} > {device.RecoveryBytes:N0} B.");
        }

        // Post-build assertions: only the ramdisk and the four patch bytes changed.
        var rebuilt = AndroidBootImage.Parse(img);
        if (!rebuilt.Dt.AsSpan().SequenceEqual(baseDt) || !rebuilt.Second.AsSpan().SequenceEqual(baseSecond))
        {
            throw new InvalidOperationException("Device-tree or second stage changed unexpectedly.");
        }
        if (!rebuilt.Kernel.AsSpan().SequenceEqual(device.PowerOffPatch ? PowerOffRoutePatch.Patch(baseKernel) : baseKernel))
        {
            throw new InvalidOperationException("Kernel is not exactly the base kernel plus the power-off patch.");
        }

        report?.Add($"image: {img.Length:N0} B, sha256 {Sha256(img)[..16]}...");
        return new WinReBuildResult(img, Sha256(img), BuilderVersion, baseSha, gearsId);
    }

    private IReadOnlyList<(string Name, byte[] Data)> LoadModules(string? overrideDir)
    {
        var names = new[]
        {
            "rwd1_ack.ko", "rwd1_evidence_reader.ko",
            // The supervised clearers for an invalid RWD1 word and the P3/SMP1 startup
            // record: baking them in lets the recovery (and the Troubleshoot actions)
            // fix the Samsung-logo startup gate on the phone, with no host attached.
            "rwd1_clear_poc.ko", "pram_smp_clear_poc.ko",
        };
        var list = new List<(string, byte[])>();
        foreach (var name in names)
        {
            if (overrideDir is not null && File.Exists(Path.Combine(overrideDir, name)))
            {
                list.Add((name, File.ReadAllBytes(Path.Combine(overrideDir, name))));
            }
            else
            {
                list.Add((name, WinReResources.Bytes($"modules.{name}")));
            }
        }
        return list;
    }

    private const string UsbAnchor = "    setprop sys.usb.controller 10c00000.dwc3\n";

    /// <summary>Init service that runs the ntfs-3g FUSE deadlock breaker.</summary>
    private const string WatchdogService = "winre_ntfswd";
    private const string WatchdogScript = "/sbin/winre-ntfs-watchdog.sh";

    /// <summary>
    /// Registers <see cref="WatchdogScript"/> as an init service started at boot. It has to run
    /// from init, not from postrecoveryboot.sh, because the ntfs-3g self-deadlock strikes while
    /// the recovery binary is still mounting /data - long before any TWRP boot script runs, and
    /// with adb/MTP still down. Started here it is already watching when /data is mounted.
    /// </summary>
    private static void InjectNtfsWatchdog(CpioArchive cpio)
    {
        var entry = cpio.Get("init.recovery.service.rc");
        if (entry is null)
        {
            return;
        }
        var text = Encoding.UTF8.GetString(entry.Data).Replace("\r\n", "\n", StringComparison.Ordinal);
        if (text.Contains(WatchdogService, StringComparison.Ordinal))
        {
            return; // already injected (idempotent rebuild)
        }
        var block = "\n"
            + $"service {WatchdogService} {WatchdogScript}\n"
            + "    oneshot\n"
            + "    seclabel u:r:recovery:s0\n"
            + "\n"
            + "on boot\n"
            + $"    start {WatchdogService}\n";
        entry.Data = Encoding.UTF8.GetBytes(text.TrimEnd('\n') + "\n" + block);
    }

    private static void PatchUsbRc(CpioArchive cpio)
    {
        var entry = cpio.Get("init.recovery.usb.rc");
        if (entry is null)
        {
            return;
        }
        var text = Encoding.UTF8.GetString(entry.Data);
        if (text.Contains("setprop sys.usb.config adb", StringComparison.Ordinal) || Count(text, UsbAnchor) != 1)
        {
            return;
        }
        var patch = UsbAnchor
            + "    # adb must not depend on the recovery binary surviving: nothing else\n"
            + "    # sets sys.usb.config, and TWRP skips its USB setup after a crash.\n"
            + "    setprop sys.usb.config adb\n";
        entry.Data = Encoding.UTF8.GetBytes(text.Replace(UsbAnchor, patch, StringComparison.Ordinal));
    }

    private static int Count(string s, string sub)
    {
        int n = 0, i = 0;
        while ((i = s.IndexOf(sub, i, StringComparison.Ordinal)) >= 0)
        {
            n++;
            i += sub.Length;
        }
        return n;
    }

    private static byte[] NormalizeScript(byte[] data)
    {
        var text = Encoding.UTF8.GetString(data).Replace("\r\n", "\n", StringComparison.Ordinal);
        return Encoding.UTF8.GetBytes(text);
    }

    private static string Text(CpioEntry e) => Encoding.UTF8.GetString(e.Data);

    private static void Utf8Put(CpioArchive cpio, string name, string text) =>
        cpio.PutFile(name, Encoding.UTF8.GetBytes(text));

    private static string Sha256(byte[] data) =>
        Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(data)).ToLowerInvariant();

    private static int CountOf(string text, string what)
    {
        var n = 0;
        for (var i = text.IndexOf(what, StringComparison.Ordinal); i >= 0; i = text.IndexOf(what, i + what.Length, StringComparison.Ordinal))
        {
            n++;
        }
        return n;
    }
}
