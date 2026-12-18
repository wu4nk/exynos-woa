// SPDX-License-Identifier: BSD-2-Clause-Patent
using S9Woa.Installer.Core.Deploy;

namespace S9Woa.Installer.Core.Image;

/// <summary>
/// Offline settings a phone's Windows needs whatever the slim profile, applied after the drivers.
/// The star2lte flow has none (its validated image is unchanged). The Galaxy S10 values are the
/// ones its manual kit applies (tools/s10-kit/make-windows.ps1 step 5, install-in-windows.ps1 /
/// SetupComplete v1.4) and that were confirmed on WU4NK's S10:
/// <list type="bullet">
/// <item>mountmgr NoAutoMount = 1: no drive letters for the ~40 Android partitions;</item>
/// <item>HiberbootEnabled / HibernateEnabled = 0: every start is a cold start (the UEFI's boot
/// pair expects that);</item>
/// <item>the touch keyboard's UseSWRender / TouchKeyboardTapInvoke for the default user (it took no key).</item>
/// </list>
/// Not here: the audio driver's CodecEnable (microphones). Its service key does not exist offline
/// (drivers are staged, not installed, by DISM) and a bare service key must not be created; the
/// INF's own defaults would also overwrite it at install. It stays a post-install step (mic-s10.ps1).
/// </summary>
public static class PhoneSettings
{
    public static IReadOnlyList<SlimOperation> For(GeometryType geometry)
    {
        ArgumentNullException.ThrowIfNull(geometry);
        if (geometry.Codename != "beyond1lte")
        {
            return [];
        }
        return
        [
            Dword(RegistryHive.System, @"ControlSet001\Services\mountmgr", "NoAutoMount", 1),
            Dword(RegistryHive.System, @"ControlSet001\Control\Session Manager\Power", "HiberbootEnabled", 0),
            Dword(RegistryHive.System, @"ControlSet001\Control\Power", "HibernateEnabled", 0),
            Dword(RegistryHive.System, @"ControlSet001\Control\Power", "HibernateEnabledDefault", 0),
            // The touch keyboard: on the Mali path its EdgeHTML UI thread waits forever for a composition frame report
            // and takes no key; EdgeHTML's software render (UseSWRender) types (notes/touch-keyboard.md). Default
            // user = every account OOBE creates; TouchKeyboardTapInvoke 2 opens it on a text-field tap.
            Dword(RegistryHive.DefaultUser, @"Software\Microsoft\Internet Explorer\Main", "UseSWRender", 1),
            Dword(RegistryHive.DefaultUser, @"Software\Microsoft\TabletTip\1.7", "TouchKeyboardTapInvoke", 2),
        ];
    }

    /// <summary>
    /// The driver packages for this layout. A package folder whose name ends in <c>-dual</c> is the
    /// dual-boot build of a driver (the S10's UFS driver with the board-3 fence that keeps Android's
    /// slot out of Windows' reach) and replaces the same-named package without the suffix in a dual
    /// layout; in a single layout it is left out. Everything else is injected as found.
    /// </summary>
    public static IReadOnlyList<DriverPackage> SelectDrivers(IReadOnlyList<DriverPackage> found, GeometryType geometry)
    {
        ArgumentNullException.ThrowIfNull(found);
        ArgumentNullException.ThrowIfNull(geometry);
        const string suffix = "-dual";
        if (geometry.Codename == "beyond1lte")
        {
            // The camera stack is not part of the S10 release (it needs Samsung's own ISP libraries
            // from the user's phone and is still experimental), and folders starting with '_' are
            // the kit's intermediate build outputs.
            found = found.Where(p => !p.Name.StartsWith('_') && !CameraPackages.Contains(p.Name)).ToList();
        }
        var dualNames = found.Where(p => p.Name.EndsWith(suffix, StringComparison.OrdinalIgnoreCase))
            .Select(p => p.Name[..^suffix.Length]).ToHashSet(StringComparer.OrdinalIgnoreCase);
        return geometry.Dual
            ? found.Where(p => !dualNames.Contains(p.Name)).ToList()
            : found.Where(p => !p.Name.EndsWith(suffix, StringComparison.OrdinalIgnoreCase)).ToList();
    }

    private static readonly HashSet<string> CameraPackages = new(StringComparer.OrdinalIgnoreCase)
    {
        "S10eCam", "S10eCamera", "S10eIsp", "S10eIspDma",
    };

    private static SetRegistryValue Dword(RegistryHive hive, string key, string name, uint value) =>
        new(hive, key, name, RegistryValueKind.DWord, value.ToString(System.Globalization.CultureInfo.InvariantCulture));
}
