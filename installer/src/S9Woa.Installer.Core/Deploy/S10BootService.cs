// SPDX-License-Identifier: BSD-2-Clause-Patent
namespace S9Woa.Installer.Core.Deploy;

/// <summary>
/// The Galaxy S10's start-up handling, the counterpart of <see cref="BootRouteService"/> (whose
/// MISC ticket, RWD1 and P3 records do not exist on this phone). Its UEFI (BootLogDxe, the "boot
/// pair", notes/beyond1-port.md 2026-11-16) leaves <c>\WINRUN.FLG</c> on the ESP before it starts
/// Windows; finding it on the next start without a clean Windows restart, it saves
/// <c>\WINPRAM.BIN</c> and restarts into TWRP once - unless <c>\S10EDIAG\stay.flg</c> exists, in
/// which case only the second failed start in a row goes to TWRP. The ESP is by-name CACHE (FAT32).
/// </summary>
public sealed class S10BootService
{
    private const string Mount = "/s10woa_esp";
    private readonly TwrpClient _twrp;

    public S10BootService(TwrpClient twrp) => _twrp = twrp;

    /// <summary>Shell that mounts the ESP, runs <paramref name="body"/> and unmounts it again.</summary>
    internal static string WithEsp(string device, string body) =>
        $"umount /cache 2>/dev/null; mkdir -p {Mount} && mount -t vfat {device} {Mount} && {{ {body}; r=$?; sync; umount {Mount}; exit $r; }}";

    /// <summary>
    /// Before the first start: removes a left-over <c>\WINRUN.FLG</c> (so this start is not taken
    /// for a failed one) and creates <c>\S10EDIAG\stay.flg</c> (one failed start goes back into
    /// Windows - Setup restarts more than once - and only a second in a row comes to TWRP).
    /// Returns the lines it printed.
    /// </summary>
    public async Task<string> PrepareFirstBootAsync(CancellationToken ct = default)
    {
        var device = $"{TwrpClient.ByName}/{await _twrp.ResolvePartitionNameAsync(PartitionMap.EfiSystemPartition, ct).ConfigureAwait(false)}";
        var body = "test -f " + Mount + "/EFI/Microsoft/Boot/BCD || { echo 'no BCD on the ESP'; false; } && "
            + $"{{ [ -f {Mount}/WINRUN.FLG ] && rm -f {Mount}/WINRUN.FLG && echo 'removed WINRUN.FLG' || true; }} && "
            + $"mkdir -p {Mount}/S10EDIAG && : > {Mount}/S10EDIAG/stay.flg && echo 'stay.flg set'";
        var output = await _twrp.ShellAsync(WithEsp(device, body), ct).ConfigureAwait(false);
        if (!output.Contains("stay.flg set", StringComparison.Ordinal))
        {
            throw new InvalidOperationException($"The Windows boot partition could not be prepared: {output.Trim()}");
        }
        return output.Trim();
    }

    /// <summary>Copies <c>\UEFILOG.TXT</c> (and <c>\WINPRAM.BIN</c> if present) from the ESP to
    /// <paramref name="hostDirectory"/>. Returns the files copied; never throws for a missing file.</summary>
    public async Task<IReadOnlyList<string>> CollectUefiLogAsync(string hostDirectory, CancellationToken ct = default)
    {
        var copied = new List<string>();
        var device = $"{TwrpClient.ByName}/{await _twrp.ResolvePartitionNameAsync(PartitionMap.EfiSystemPartition, ct).ConfigureAwait(false)}";
        var staging = _twrp.RamStagingDir;
        await _twrp.MakeDirAsync(staging, ct).ConfigureAwait(false);
        await _twrp.ShellAsync(WithEsp(device,
            $"for f in UEFILOG.TXT WINPRAM.BIN; do [ -f {Mount}/$f ] && cp -f {Mount}/$f {staging}/$f; done; true"), ct).ConfigureAwait(false);
        Directory.CreateDirectory(hostDirectory);
        foreach (var f in new[] { "UEFILOG.TXT", "WINPRAM.BIN" })
        {
            var present = (await _twrp.ShellAsync($"[ -f {staging}/{f} ] && echo yes || echo no", ct).ConfigureAwait(false)).Trim();
            if (present != "yes")
            {
                continue;
            }
            var dest = Path.Combine(hostDirectory, f);
            await _twrp.PullAsync($"{staging}/{f}", dest, ct).ConfigureAwait(false);
            await _twrp.RemoveAsync($"{staging}/{f}", ct).ConfigureAwait(false);
            copied.Add(dest);
        }
        return copied;
    }

    /// <summary>The last BootLog lines of a UEFI log (why the last start came back), or null.</summary>
    public static string? LastBootLogLine(string uefiLogPath)
    {
        if (!File.Exists(uefiLogPath))
        {
            return null;
        }
        return File.ReadLines(uefiLogPath).LastOrDefault(l => l.Contains("BootLog", StringComparison.Ordinal))?.Trim();
    }
}
