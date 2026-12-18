<#
  perf-s10.ps1 (v1.0, 2026-12-18) - Galaxy S10: why does Windows feel slow, and the safe fixes.
  Run ON THE PHONE in PowerShell as Administrator (from the kit folder).

    .\perf-s10.ps1 check     READ ONLY. Writes perf-report.txt next to this script:
                             GPU driver mode (Basic Display or Mali full adapter, OfferRotation), UFS driver version,
                             disk speed (uncached reads: 1 MiB sequential, 64 KiB, 4 KiB random - the numbers that
                             decide app start time), processors Windows runs on, power plan, Defender real-time,
                             s10erotate query, top CPU users over 10 s.
    .\perf-s10.ps1 rotate    MaliG76Wddm Parameters\OfferRotation = 1 (landscape; validated on the S10e,
                             notes/gpu-hw-path.md 19:01). Restart, then: Bixby long press, "s10erotate toggle", or
                             Settings > Display > Display orientation (Windows reverts by itself after 15 s if
                             the screen goes wrong and you do not press Keep). Undo: rotate-off.
    .\perf-s10.ps1 smooth    Less work per frame for the GPU (this user): transparency effects off, window /
                             menu animations off. Font smoothing and thumbnails stay. Undo: smooth-off.

  Nothing here touches the UFS driver, the firmware or the partitions.
#>
param([Parameter(Position = 0)][string]$Action = 'check')
$ErrorActionPreference = 'Continue'
$Report = Join-Path $PSScriptRoot 'perf-report.txt'
$GP = 'HKLM:\SYSTEM\CurrentControlSet\Services\MaliG76Wddm\Parameters'

function Say($tag, $m, $c) { $l = "[$tag] $m"; Write-Host $l -ForegroundColor $c; Add-Content $Report $l }
function Ok($m)   { Say ' OK ' $m Green }
function Info($m) { Say 'INFO' $m Gray }
function Warn($m) { Say 'WARN' $m Yellow }

function Is-Admin {
  ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
}

Add-Type -TypeDefinition @'
using System; using System.Diagnostics; using System.Runtime.InteropServices; using Microsoft.Win32.SafeHandles;
public static class S10Disk {
  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
  static extern SafeFileHandle CreateFile(string n, uint a, uint s, IntPtr sa, uint c, uint f, IntPtr t);
  [DllImport("kernel32.dll")] static extern IntPtr VirtualAlloc(IntPtr a, UIntPtr n, uint t, uint p);
  [DllImport("kernel32.dll")] static extern bool VirtualFree(IntPtr a, UIntPtr n, uint t);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool ReadFile(SafeFileHandle h, IntPtr b, int n, out int r, IntPtr o);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetFilePointerEx(SafeFileHandle h, long d, out long n, uint m);
  // Uncached (FILE_FLAG_NO_BUFFERING) reads into a page-aligned buffer: what the disk path really delivers.
  public static string Seq(string p, int bs, long max) {
    var h = CreateFile(p, 0x80000000, 7, IntPtr.Zero, 3, 0x20000000, IntPtr.Zero);
    if (h.IsInvalid) return "open failed " + Marshal.GetLastWin32Error();
    IntPtr b = VirtualAlloc(IntPtr.Zero, (UIntPtr)(uint)bs, 0x3000, 4); long tot = 0; int n = 0, r;
    var sw = Stopwatch.StartNew();
    while (tot < max) { if (!ReadFile(h, b, bs, out r, IntPtr.Zero) || r <= 0) break; tot += r; n++; }
    double s = sw.Elapsed.TotalSeconds; VirtualFree(b, UIntPtr.Zero, 0x8000); h.Close();
    if (n == 0) return "no data read";
    return String.Format("sequential {0,7} B reads: {1,6:N1} MiB/s, {2,7:N0} us each ({3} reads)", bs, tot / 1048576.0 / s, s * 1e6 / n, n);
  }
  public static string Rand(string p, long len, int count) {
    var h = CreateFile(p, 0x80000000, 7, IntPtr.Zero, 3, 0x20000000, IntPtr.Zero);
    if (h.IsInvalid) return "open failed " + Marshal.GetLastWin32Error();
    IntPtr b = VirtualAlloc(IntPtr.Zero, (UIntPtr)4096u, 0x3000, 4); var rnd = new Random(1);
    long blocks = len / 4096; var lat = new double[count]; int r; long np; var all = Stopwatch.StartNew();
    for (int i = 0; i < count; i++) {
      SetFilePointerEx(h, (long)(rnd.NextDouble() * blocks) * 4096, out np, 0);
      var sw = Stopwatch.StartNew(); ReadFile(h, b, 4096, out r, IntPtr.Zero); lat[i] = sw.Elapsed.TotalMilliseconds;
    }
    double s = all.Elapsed.TotalSeconds; VirtualFree(b, UIntPtr.Zero, 0x8000); h.Close(); Array.Sort(lat);
    return String.Format("random 4 KiB reads: {0,6:N0} per s, median {1:N3} ms, p99 {2:N3} ms, worst {3:N1} ms",
      count / s, lat[count / 2], lat[count * 99 / 100], lat[count - 1]);
  }
}
public static class S10Ui {
  [DllImport("user32.dll", SetLastError = true)] public static extern bool SystemParametersInfo(uint a, uint u, IntPtr p, uint w);
}
'@

function Check {
  Set-Content $Report "perf-s10 v1.0 check  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
  $os = Get-CimInstance Win32_OperatingSystem
  Info ("Windows {0} build {1}, RAM {2:N1} GB, free {3:N1} GB" -f $os.Caption, $os.BuildNumber,
        ($os.TotalVisibleMemorySize / 1MB), ($os.FreePhysicalMemory / 1MB))

  # --- display / GPU
  $vc = Get-CimInstance Win32_VideoController
  foreach ($v in $vc) { Info ("display adapter: {0}  driver {1}  {2}x{3}" -f $v.Name, $v.DriverVersion, $v.CurrentHorizontalResolution, $v.CurrentVerticalResolution) }
  if (($vc | Where-Object { $_.Name -match 'Basic Display' }) -and -not ($vc | Where-Object { $_.Name -match 'Mali' })) {
    Warn 'Microsoft Basic Display: everything is drawn by the CPU (slow, no rotation). Mali driver not running.'
  }
  if (Test-Path $GP) {
    $p = Get-ItemProperty $GP
    Info ("MaliG76Wddm: FullAdapter {0}  GpuEnable {1}  Wddm2 {2}  DirectFlip {3}  OfferRotation {4}" -f `
          $p.FullAdapter, $p.GpuEnable, $p.Wddm2, $p.DirectFlip, $p.OfferRotation)
    if ($p.FullAdapter -ne 1 -or $p.GpuEnable -ne 1) { Warn 'Mali GPU half is OFF -> the desktop is drawn on the CPU (gpu-s10.ps1 final).' }
    if ($p.OfferRotation -ne 1) { Warn 'OfferRotation is not 1 -> portrait only. Fix: .\perf-s10.ps1 rotate, restart.' }
  } else { Warn 'MaliG76Wddm service not installed.' }
  $rot = Join-Path $env:WINDIR 'System32\s10erotate.exe'
  if (Test-Path $rot) { $q = & $rot query 2>&1; Info ("s10erotate query: {0} (exit {1})" -f ($q -join ' '), $LASTEXITCODE) }
  else { Warn 's10erotate.exe not in System32 (key agent / rotate tool not installed).' }

  # --- disk
  $ufs = Get-CimInstance Win32_PnPSignedDriver | Where-Object { $_.DeviceName -match 'UFS|Exynos9820Ufs' -or $_.InfName -match 'exynos9820ufs' }
  foreach ($u in $ufs) { Info ("UFS driver: {0}  version {1}  {2}" -f $u.DeviceName, $u.DriverVersion, $u.InfName) }
  if (-not $ufs) { Warn 'UFS driver entry not found by name.' }
  $big = Get-ChildItem "$env:WINDIR\System32" -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -gt 64MB } |
         Sort-Object Length -Descending | Select-Object -First 1
  if (-not $big) { $big = Get-ChildItem "$env:WINDIR\System32\*.dll" | Sort-Object Length -Descending | Select-Object -First 1 }
  Info ("disk test file: {0} ({1:N0} MiB)" -f $big.FullName, ($big.Length / 1MB))
  $lim = [math]::Min($big.Length, 128MB) - ([math]::Min($big.Length, 128MB) % 1MB)
  Info ([S10Disk]::Seq($big.FullName, 1048576, $lim))
  Info ([S10Disk]::Seq($big.FullName, 65536, [math]::Min($lim, 32MB)))
  Info ([S10Disk]::Rand($big.FullName, $big.Length, 2000))
  Info 'reference: S10e on the async UFS driver = 1 MiB 240-500 MiB/s, 4 KiB median ~0.2 ms; the old polled driver = 50-120 MiB/s, ~0.3 ms.'

  # --- CPU / power
  $cs = Get-CimInstance Win32_ComputerSystem
  Info ("processors Windows runs on: {0}" -f $cs.NumberOfLogicalProcessors)
  $plan = (powercfg /getactivescheme) -join ' '
  Info "power plan: $plan"
  $ov = (powercfg /getactivescheme) -match 'Power saver'
  if ($ov) { Warn 'Power saver plan active (caps the CPU).' }
  try { $bs = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' -ErrorAction Stop).ActiveOverlayAcPowerScheme; if ($bs) { Info "power mode overlay: $bs" } } catch {}
  foreach ($s in 'S10ePower', 'S10eGovernor', 'S10eAgent', 'S10eDiag') {
    $svc = Get-Service $s -ErrorAction SilentlyContinue
    if ($svc) { Info ("service {0}: {1}" -f $s, $svc.Status) } else { Warn "service $s not installed" }
  }
  try {
    $mp = Get-MpComputerStatus -ErrorAction Stop
    Info ("Defender real-time: {0}" -f $mp.RealTimeProtectionEnabled)
    if ($mp.RealTimeProtectionEnabled) { Warn 'Defender real-time scans every file an app opens (slower app starts on this disk).' }
  } catch {}
  $tr = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction SilentlyContinue).EnableTransparency
  Info ("transparency effects: {0}" -f $(if ($tr -eq 0) { 'off' } else { 'on' }))

  # --- who uses the CPU
  Info 'top CPU users over 10 s:'
  $a = Get-Process | Select-Object Id, ProcessName, @{n = 'c'; e = { $_.TotalProcessorTime.TotalSeconds } }
  Start-Sleep 10
  $b = Get-Process | Select-Object Id, ProcessName, @{n = 'c'; e = { $_.TotalProcessorTime.TotalSeconds } }
  $d = foreach ($x in $b) { $o = $a | Where-Object Id -eq $x.Id; if ($o -and $x.c -gt $o.c) { [pscustomobject]@{ n = $x.ProcessName; s = $x.c - $o.c } } }
  $d | Sort-Object s -Descending | Select-Object -First 8 | ForEach-Object { Info ("  {0,-28} {1,5:N1} s CPU" -f $_.n, $_.s) }
  Ok "report: $Report  - send this file."
}

switch ($Action.ToLower()) {
  'check' { Check }
  'rotate' {
    Set-Content $Report "perf-s10 v1.0 rotate  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    if (-not (Is-Admin)) { Warn 'run PowerShell as Administrator'; break }
    if (-not (Test-Path $GP)) { Warn 'MaliG76Wddm not installed - Basic Display cannot rotate.'; break }
    Set-ItemProperty $GP OfferRotation 1 -Type DWord
    Ok 'OfferRotation = 1. Restart Windows, then rotate: Bixby long press, s10erotate toggle, or Settings > Display.'
  }
  'rotate-off' {
    if (-not (Is-Admin)) { Warn 'run PowerShell as Administrator'; break }
    $r = Join-Path $env:WINDIR 'System32\s10erotate.exe'; if (Test-Path $r) { & $r 0 | Out-Null }
    Set-ItemProperty $GP OfferRotation 0 -Type DWord; Ok 'OfferRotation = 0 (portrait only). Restart.'
  }
  'smooth' {
    $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    if (-not (Test-Path $k)) { New-Item -Force $k | Out-Null }
    Set-ItemProperty $k EnableTransparency 0 -Type DWord
    # SPI_SETCLIENTAREAANIMATION 0x1043 (MS Learn SystemParametersInfo): "Animation effects" in Settings; SPIF_UPDATEINIFILE|SENDCHANGE
    [void][S10Ui]::SystemParametersInfo(0x1043, 0, [IntPtr]::Zero, 3)
    $ani = 'HKCU:\Control Panel\Desktop\WindowMetrics'; Set-ItemProperty $ani MinAnimate '0'
    Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' TaskbarAnimations 0 -Type DWord
    Write-Host '[ OK ] transparency off, animations off (this user). Sign out and in for the taskbar.' -ForegroundColor Green
  }
  'smooth-off' {
    Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' EnableTransparency 1 -Type DWord
    [void][S10Ui]::SystemParametersInfo(0x1043, 0, [IntPtr]1, 3)
    Set-ItemProperty 'HKCU:\Control Panel\Desktop\WindowMetrics' MinAnimate '1'
    Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' TaskbarAnimations 1 -Type DWord
    Write-Host '[ OK ] transparency and animations back on.' -ForegroundColor Green
  }
  default { Write-Host 'usage: .\perf-s10.ps1 check | rotate | rotate-off | smooth | smooth-off' }
}
