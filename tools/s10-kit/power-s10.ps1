<#
  power-s10.ps1 (v2.0.6) - Galaxy S10: CPU / GPU clocks and temperatures through upstream's S10ePower (ACPM client) and
  S10eGovernor (load-following clocks, screen-off minimum, thermal guard at 83 C). Run ON THE PHONE, PowerShell as
  Administrator, from the kit folder that holds out\S10ePower\ (build-s10.cmd v1.13+).

    .\power-s10.ps1 test      1. installs S10ePower READ-ONLY (manual start) and checks the S10's ACPM channel table
                              (DVFS ch 0 and TMU ch 9 must be queue channels), 2. then with sends allowed: reads the
                              three temperatures, steps LITTLE / MID / GPU to their tops (1.95 / 2.314 GHz / 702 MHz)
                              for a 15 s cpustress, reads the temperatures again and puts the boot rates back.
                              Nothing starts by itself at the next boot.
    .\power-s10.ps1 enable    after a good "test": S10ePower + S10eGovernor start at every boot (the upstream S10e
                              settings: ceilings 1.95 / 2.314 GHz / 702 MHz, boost 1.742 / 2.106 GHz / 433 MHz)
    .\power-s10.ps1 disable   governor off, S10ePower read-only and manual - the next boot runs at the boot rates
    .\power-s10.ps1 status    services, temperatures and current clocks
    .\power-s10.ps1 gpuoc -Khz 806000   (or 754000; -Khz 0 = back to stock 702 MHz) - the YuROM Ultra GPU overclock:
                              S10ePower checks the ACPM G3D table layout exactly as that kernel does, points the
                              702 MHz level at PLL slot 0 (754 MHz, or rewritten to 806 MHz) WITHOUT changing its voltage,
                              then this script measures the real GPU clock (gpuclock.exe), runs gputest twice and keeps the
                              overclock only if nothing got worse; the governor's GPU ceiling follows. EXPERIMENTAL: 806 MHz
                              at 702 MHz's voltage depends on the chip ("silicon lottery"). Unload / disable = stock again.
    .\power-s10.ps1 cpuoc     (v1.4) the YuROM Ultra CPU "overclock" for the A55 cores: 2106 MHz is a level of the phone's
                              OWN ACPM table (frequency + Samsung's voltage for it) above the 1950 MHz the kernel normally
                              allows. Nothing is written to ACPM - S10ePower only allows that level after YuROM's checks
                              (it must be in the table, voltage <= 1175 mV and >= the 1950 MHz one). Then cpustress runs on
                              the A55s twice + all cores once; any error -> removed again. -Off = back to 1950 MHz.
                              v1.5: the highest level inside YuROM's voltage limit (this S10: 2002 MHz at 1137.5 mV -
                              2106 MHz needs 1206 mV, over YuROM's 1175). -Force = Samsung's table voltage up to 1250 mV:
                              A55 2106 MHz and A75 2400 MHz (1112.5 mV, MIF held at 2093 MHz) - more heat, your call.
                              (M4 big cores: not running under Windows.)
    .\power-s10.ps1 drain     (v1.4) battery: measures the discharge rate (mW, the battery driver's own reading) for
                              -Secs (default 60) per setting, screen on, hands off, charger UNPLUGGED: brightness 100 / 50 /
                              20 %, then the governor's idle memory clock (IdleMifMs) off vs on. Puts everything back.
                              v1.6 (where do the ~2.2 W go?): 30 s settle (the fuel gauge's AvgCurrent lags) and these
                              rows: baseline (50 %), brightness 0 %, all clocks at minimum with the panel on, panel dark
                              (panelon 0 = the screen-off state: governor minimum + DCS 28), baseline again (drift).
                              v1.7: the clocks-minimum row keeps the memory clock at 2093 MHz - 421 MHz with the panel on
                              made the S10 lag hard and draw horizontal stripes (2026-11-12) - and everything is put back
                              (governor, brightness, panel) even if the run is stopped with Ctrl+C.
                              v1.8: rows show the governor's Eco share (S10eGovernor EcoMs: no race to the ceiling
                              without touch); status shows the guard's peak temperatures / trips (S10ePower).
                              v1.9: drain first lists the DIAGNOSTIC background still on (gpu-watch / gpu-fill tasks,
                              UMD/shim logging variables) - the 18:23 log showed gpu-watch spawning PowerShell every
                              ~20 s (5-6 s CPU each) with Defender scanning each start: "gpu-s10.ps1 final" turns it off.
    .\power-s10.ps1 devices   (v2.0) where the ~2 W idle floor goes: the same discharge-rate rows with ONE device switched
                              off at a time (Wi-Fi, Bluetooth, audio + amplifier, video decoder, USB host, touch), then
                              all of them together, baseline before and after. Charger unplugged, hands off ~13 min.
                              Every device is switched back on at the end, also on Ctrl+C or an error.
    .\power-s10.ps1 pd        (v2.0.6) READ ONLY: which power domains of the SoC are ON (PMU status registers, read
                              through S10eDiag; the PMU is always on, no block register is touched). The ~2 W idle
                              floor (notes/clocks-dvfs.md 2026-11-13) is constant whatever the clocks: a block that
                              sboot / the UEFI left powered (NPU, DSP, IVA, ISP, the M4 cluster...) would explain it.
    (v2.0.5) S10ePower version 3 also serves the camera: S10eCamera 0.13 asks it for Android's camera ISP clock levels
                              (INTCAM 640 / CAM 680 MHz, ACPM sets the voltage) while a stream runs through Samsung's
                              ISP. To update an installed S10ePower: .\power-s10.ps1 enable (status lists the ISP levels).

  Every action writes C:\S10Prov\power-report.txt (send that file back). clocks.exe (live speeds) goes on the desktop.

  Why it is safe to try: the S10 is the same SoC as the S10e and its live device tree has the same values the driver
  hard-codes (checked 2026-11-11 against FdtBlob/beyond1lte.dtb): acpm_ipc reg 0x15900000 + 0x1000 / 0x2039000 +
  0x30000, initdata 0x7000; clock-controller acpm-ipc-channel 0 (DVFS); acpm_tmu channel 9; cluster0 cal-id
  0xB040002 1950000..442000 kHz, cluster1 0xB040003 2400000..507000; G3D cal-id 0xB04000A, gpu_dvfs_table 702000 ..
  156000 (the same 9 steps). The driver refuses any rate that is not on those ladders and caps them by temperature.
  Rescue if a boot goes wrong after "enable": TWRP is not needed - the services are plain services; boot, then
  .\power-s10.ps1 disable. If Windows does not come up at all: Safe Mode skips both (they are not boot-start).
#>
param([Parameter(Position = 0)][ValidateSet('test', 'enable', 'disable', 'status', 'gpuoc', 'cpuoc', 'drain', 'devices', 'pd')][string]$Action = 'status',
      [int]$Khz = 806000, [switch]$Off, [int]$Secs = 60, [switch]$Force)
$ErrorActionPreference = 'Stop'
$Report = 'C:\S10Prov\power-report.txt'
New-Item -ItemType Directory -Force (Split-Path $Report) | Out-Null
"power-s10.ps1 v2.0.6  $Action  $(Get-Date -Format s)" | Set-Content $Report -Encoding ascii
function Say($tag, $m, $c) { Write-Host "[$tag] $m" -ForegroundColor $c; "[$tag] $m" | Add-Content $Report }
function Ok($m)   { Say ' OK ' $m Green }
function Info($m) { Say 'INFO' $m Gray }
function Warn($m) { Say 'WARN' $m Yellow }
function Fail($m) { Say 'FAIL' $m Red; exit 1 }
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
      [Security.Principal.WindowsBuiltInRole]::Administrator)) { Fail 'run PowerShell as Administrator' }

$Src = Join-Path $PSScriptRoot 'out\S10ePower'
$Dst = 'C:\S10Prov\power'
$PwrKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\S10ePower'
$GovKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\S10eGovernor'
$Ctl = Join-Path $Dst 's10epowerctl.exe'

function Run($exe, $argList) {
  $ErrorActionPreference = 'Continue'
  $o = & $exe @argList 2>&1 | ForEach-Object { "$_" }
  $ErrorActionPreference = 'Stop'
  $o | ForEach-Object { "    $_" | Add-Content $Report; Write-Host "    $_" }
  return $o
}
function Invoke-Sc($argList) { $ErrorActionPreference = 'Continue'; $o = & sc.exe @argList 2>&1 | Out-String; $ErrorActionPreference = 'Stop'; return $o }

function Copy-Files {
  if (-not (Test-Path (Join-Path $Src 'S10ePower.sys'))) { Fail "no $Src\S10ePower.sys - build the kit with build-s10.cmd v1.13+ and copy out\ next to this script" }
  New-Item -ItemType Directory -Force $Dst | Out-Null
  foreach ($s in 'S10eGovernor', 'S10ePower') { if (Get-Service $s -ErrorAction SilentlyContinue) { Invoke-Sc @('stop', $s) | Out-Null } }
  Start-Sleep -Seconds 1
  Copy-Item (Join-Path $Src '*') $Dst -Force
  $cer = Join-Path $PSScriptRoot 'out\kit-test-cert.cer'
  if (Test-Path $cer) { certutil -addstore -f Root $cer | Out-Null; certutil -addstore -f TrustedPublisher $cer | Out-Null }
  $lnk = Join-Path $env:PUBLIC 'Desktop\clocks.exe'
  Copy-Item (Join-Path $Dst 'clocks.exe') $lnk -Force -ErrorAction SilentlyContinue
  Ok "S10ePower files -> $Dst (clocks.exe on the desktop)"
}
function Ensure-Services([string]$Start) {
  if (-not (Get-Service S10ePower -ErrorAction SilentlyContinue)) {
    Invoke-Sc @('create', 'S10ePower', 'type=', 'kernel', "start=", $Start, 'binPath=', "$Dst\S10ePower.sys", 'DisplayName=', 'S10e Power (ACPM clocks)') | Out-Null
  } else { Invoke-Sc @('config', 'S10ePower', "start=", $Start, 'binPath=', "$Dst\S10ePower.sys") | Out-Null }
  if (-not (Get-Service S10eGovernor -ErrorAction SilentlyContinue)) {
    Invoke-Sc @('create', 'S10eGovernor', 'type=', 'own', "start=", $Start, 'binPath=', "$Dst\s10egovernor.exe", 'depend=', 'S10ePower', 'DisplayName=', 'S10e Governor') | Out-Null
  } else { Invoke-Sc @('config', 'S10eGovernor', "start=", $Start, 'binPath=', "$Dst\s10egovernor.exe", 'depend=', 'S10ePower') | Out-Null }
  if (-not (Get-Service S10ePower -ErrorAction SilentlyContinue)) { Fail 'sc create S10ePower failed' }
}
function Start-Power([int]$Send) {
  Set-ItemProperty $PwrKey AllowSend $Send -Type DWord
  Set-ItemProperty $PwrKey AllowTmu $Send -Type DWord
  if ((Get-Service S10ePower).Status -eq 'Running') { Invoke-Sc @('stop', 'S10ePower') | Out-Null; Start-Sleep -Seconds 1 }
  $o = Invoke-Sc @('start', 'S10ePower')
  Start-Sleep -Seconds 2
  if ((Get-Service S10ePower).Status -ne 'Running') { "    $o" | Add-Content $Report; Fail "S10ePower did not start: $($o.Trim())" }
}
function Show-Key {
  $k = Get-ItemProperty $PwrKey -ErrorAction SilentlyContinue
  foreach ($n in 'AcpmStatus', 'AllowSendActive', 'DvfsChannelOk', 'TmuChannelOk', 'AcpmApMax', 'AcpmChannelsOffset',
                 'AcpmPlugins', 'FvmapPlugin', 'FvmapOff', 'G3dOcCheck', 'G3dTopRate', 'G3dTopVolt', 'G3dPllLevels',
                 'G3dPms0', 'G3dPms1', 'GpuOc', 'GpuOcStatus', 'GpuOcActive', 'CpuOc', 'CpuOcStatus', 'CpuOcActive',
                 'LittleOcCheck', 'LittleOcUv', 'MidOcCheck', 'MidOcUv', 'CpuOcUv', 'CpuOcMidOk',
                 'TempPeakCpu', 'TempPeakG3d', 'GuardTrips', 'GuardPeak', 'IntcamCheck', 'CamCheck') {
    if ($null -ne $k.$n) { Info ("{0} = {1}" -f $n, $k.$n) }
  }
  foreach ($n in 'LittleLevels', 'MidLevels', 'IntcamTable', 'CamTable') {   # v1.4: the ACPM fvmap's CPU levels (rate kHz, voltage uV pairs); v2.0.5: + the camera ISP domains
    $b = $k.$n
    if ($b -is [byte[]]) {
      $l = for ($i = 0; $i + 7 -lt $b.Length; $i += 8) { '{0}/{1}' -f ([BitConverter]::ToUInt32($b, $i) / 1000), ([BitConverter]::ToUInt32($b, $i + 4) / 1000) }
      Info ("{0} (MHz/mV): {1}" -f $n, ($l -join ' '))
    }
  }
  return $k
}
function Gov([string]$What) {
  if (-not (Get-Service S10eGovernor -ErrorAction SilentlyContinue)) { return $false }
  $was = (Get-Service S10eGovernor).Status -eq 'Running'
  if ($What -eq 'stop' -and $was) { Invoke-Sc @('stop', 'S10eGovernor') | Out-Null; Start-Sleep -Seconds 2 }
  if ($What -eq 'start' -and -not $was) { Invoke-Sc @('start', 'S10eGovernor') | Out-Null; Start-Sleep -Seconds 2 }
  return $was
}
function GovParam([string]$Name, $Value) {
  if (-not (Test-Path "$GovKey\Parameters")) { New-Item -Force "$GovKey\Parameters" | Out-Null }
  if ($null -eq $Value) { Remove-ItemProperty "$GovKey\Parameters" $Name -ErrorAction SilentlyContinue }
  else { Set-ItemProperty "$GovKey\Parameters" $Name $Value -Type DWord }
}

switch ($Action) {
  'test' {
    Copy-Files
    Ensure-Services 'demand'
    Set-ItemProperty $GovKey Start 3 -Type DWord   # governor stays off during the test
    # stage 1: read-only (C0) - maps the ACPM SRAM and records the channel table, sends nothing
    Start-Power 0
    $k = Show-Key
    if ($k.AcpmStatus -and $k.AcpmStatus -ne 0) { Fail "ACPM SRAM not mapped (AcpmStatus $($k.AcpmStatus)) - stopping here, nothing was sent" }
    Ok 'stage 1 (read-only): ACPM SRAM mapped, channel table recorded'
    # stage 2: sends allowed (C1/C2) - the driver finds ch 0 / ch 9 in the live table itself and refuses otherwise
    Start-Power 1
    $k = Show-Key
    if ($k.DvfsChannelOk -ne 1) { Start-Power 0; Fail 'DVFS channel 0 is not a queue channel on this phone - back to read-only, send power-report.txt' }
    if ($k.TmuChannelOk -ne 1) { Warn 'TMU channel 9 not usable - no temperatures, so the driver keeps every clock at the boot rate (by design)' }
    Start-Sleep -Seconds 3
    Info 'state at the boot rates:'
    Run $Ctl @() | Out-Null
    foreach ($p in @(@('little', 1950000), @('mid', 2314000), @('g3d', 702000))) {
      Info "request $($p[0]) $($p[1]) kHz"
      Run $Ctl @('set', $p[0], "$($p[1])") | Out-Null
    }
    Run $Ctl @() | Out-Null
    $stress = Join-Path $Dst 'cpustress.exe'
    if (Test-Path $stress) { Info 'cpustress 15 s on all 6 cores (checks the cores stay correct at the top clocks):'; Run $stress @('15') | Out-Null }
    Info 'state after the load:'
    Run $Ctl @() | Out-Null
    foreach ($p in @(@('little', 1456000), @('mid', 1794000), @('g3d', 260000))) { Run $Ctl @('set', $p[0], "$($p[1])") | Out-Null }
    Ok 'boot rates restored. If the lines above show temperatures and cur = the requested rates (and cpustress PASS): .\power-s10.ps1 enable'
  }
  'enable' {
    Copy-Files
    Ensure-Services 'auto'
    Set-ItemProperty $PwrKey AllowSend 1 -Type DWord
    Set-ItemProperty $PwrKey AllowTmu 1 -Type DWord
    if (-not (Test-Path "$GovKey\Parameters")) { New-Item -Force "$GovKey\Parameters" | Out-Null }   # v-fix: -Force on an existing key wipes its values
    $gp = @{ MaxLittle = 1950000; MaxMid = 2314000; MaxG3d = 702000; BoostLittle = 1742000; BoostMid = 2314000; BoostG3d = 650000;   # v1.3: drag lag - touch = MID ceiling, GPU 650
             EffLittle = 1456000; GpuFloor = 260000 }
    # v1.2: keep the GPU overclock's ceiling (enable after gpuoc set MaxG3d back to 702000 - 806 was never used)
    $oc = (Get-ItemProperty $PwrKey -ErrorAction SilentlyContinue).GpuOc
    if ($oc -eq 754000 -or $oc -eq 806000) { $gp.MaxG3d = $oc; Info "GPU ceiling = the overclock ($oc kHz)" }
    $co = Get-ItemProperty $PwrKey -ErrorAction SilentlyContinue   # v1.5: keep cpuoc's ceilings
    if ($co.CpuOcActive -eq 2106000 -or $co.CpuOcActive -eq 2002000) { $gp.MaxLittle = $co.CpuOcActive; Info "A55 ceiling = $($co.CpuOcActive) kHz (cpuoc)" }
    if ($co.CpuOc -eq 2 -and $co.CpuOcMidOk -eq 1) { $gp.MaxMid = 2400000; Info 'A75 ceiling = 2400000 kHz (cpuoc -Force)' }
    foreach ($n in $gp.Keys) { Set-ItemProperty "$GovKey\Parameters" $n $gp[$n] -Type DWord }
    Start-Power 1
    $o = Invoke-Sc @('start', 'S10eGovernor')
    Start-Sleep -Seconds 3
    if ((Get-Service S10eGovernor).Status -ne 'Running') { Warn "S10eGovernor did not start: $($o.Trim())" } else { Ok 'S10eGovernor running' }
    Ok 'S10ePower + S10eGovernor start at every boot (upstream S10e ceilings). clocks.exe on the desktop shows the live speeds.'
  }
  'disable' {
    if (Get-Service S10eGovernor -ErrorAction SilentlyContinue) { Invoke-Sc @('stop', 'S10eGovernor') | Out-Null; Invoke-Sc @('config', 'S10eGovernor', 'start=', 'demand') | Out-Null }
    if (Get-Service S10ePower -ErrorAction SilentlyContinue) {
      Set-ItemProperty $PwrKey AllowSend 0 -Type DWord
      Invoke-Sc @('config', 'S10ePower', 'start=', 'demand') | Out-Null
    }
    Ok 'governor off, S10ePower read-only + manual - restart for the boot rates'
  }
  'gpuoc' {
    if ($Khz -ne 0 -and $Khz -ne 754000 -and $Khz -ne 806000) { Fail '-Khz must be 806000, 754000 or 0' }
    # v1.4: read BEFORE Copy-Files, which stops both services (v1.1-v1.3 never restarted the governor after gpuoc)
    $govWasOn = (Get-Service S10eGovernor -ErrorAction SilentlyContinue).Status -eq 'Running' -or (Get-Service S10eGovernor -ErrorAction SilentlyContinue).StartType -eq 'Automatic'
    Copy-Files
    if (-not (Get-Service S10ePower -ErrorAction SilentlyContinue)) { Ensure-Services 'demand' }
    if ($Khz -eq 0) { Remove-ItemProperty $PwrKey GpuOc -ErrorAction SilentlyContinue } else { Set-ItemProperty $PwrKey GpuOc $Khz -Type DWord }
    Start-Power 1
    $k = Show-Key
    if ($k.AcpmStatus -ne 0 -or $k.DvfsChannelOk -ne 1 -or $k.TmuChannelOk -ne 1) {
      Remove-ItemProperty $PwrKey GpuOc -ErrorAction SilentlyContinue; Start-Power 0
      Fail 'the ACPM channels are not all usable on this phone (see above) - back to read-only; run .\power-s10.ps1 test and send power-report.txt'
    }
    $vt = Join-Path $PSScriptRoot 'tools\validate'
    $gc = Join-Path $vt 'gpuclock.exe'; $gt = Join-Path $vt 'gputest.exe'
    if ($Khz -ne 0) {
      if ($k.GpuOcActive -ne $Khz) {
        Start-Power 1
        Fail ("overclock NOT applied (GpuOcStatus {0}, G3dOcCheck {1}): 0x10x = a table check failed (nothing written), 2 = sends off, 3 = no temperatures, 4 = read-back mismatch (restored). Send power-report.txt" -f $k.GpuOcStatus, $k.G3dOcCheck)
      }
      Ok ("ACPM G3D table patched: level 0 = {0} kHz at {1} uV (702 MHz's voltage), PLL slot 0 = 0x{2:x8}" -f $k.GpuOcActive, $k.G3dTopVolt, $(if ($Khz -eq 806000) { 0x007c0400 } else { 0x00740400 }))
    }
    $top = if ($Khz -eq 0) { 702000 } else { $Khz }
    Run $Ctl @('set', 'g3d', "$top") | Out-Null
    if (Test-Path $gc) { Info 'measured GPU clock (cycle counter):'; Run $gc @('1000', '3') | Out-Null } else { Warn "no $gc (gpu-validate kit) - clock not measured" }
    $bad = $false
    if ($Khz -ne 0 -and (Test-Path $gt)) {
      foreach ($r in 1, 2) {
        Info "gputest run $r at $top kHz:"
        $o = Run $gt @()
        $sum = $o | Where-Object { $_ -match '== (\d+) PASS' } | Select-Object -Last 1
        if (-not $sum -or [int]([regex]::Match($sum, '== (\d+) PASS').Groups[1].Value) -lt 91) { $bad = $true; Warn "gputest run ${r}: $sum (stock: 91 PASS)" }
      }
      Run $Ctl @() | Out-Null
      $tdr = Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Display'; StartTime = (Get-Date).AddMinutes(-5) } -ErrorAction SilentlyContinue
      if ($tdr) { $bad = $true; Warn "Display (TDR) events in the last 5 minutes: $(@($tdr).Count)" }
    }
    if ($bad) {
      Remove-ItemProperty $PwrKey GpuOc -ErrorAction SilentlyContinue
      Start-Power 1
      $top = 702000
      Warn 'unstable at this clock -> overclock removed, stock 702 MHz table back'
    }
    if (-not (Test-Path "$GovKey\Parameters")) { New-Item -Force "$GovKey\Parameters" | Out-Null }
    Set-ItemProperty "$GovKey\Parameters" MaxG3d $top -Type DWord
    if ($govWasOn) { $o = Invoke-Sc @('start', 'S10eGovernor'); Start-Sleep -Seconds 2; Info "governor restarted (GPU ceiling $top kHz)" }
    if (-not $bad -and $Khz -ne 0) { Ok "GPU overclock $Khz kHz kept (survives reboots while S10ePower starts with GpuOc set; .\power-s10.ps1 gpuoc -Khz 0 removes it)" }
    elseif ($Khz -eq 0) { Ok 'stock GPU table (702 MHz top)' }
  }
  'cpuoc' {
    $govWasOn = (Get-Service S10eGovernor -ErrorAction SilentlyContinue).Status -eq 'Running' -or (Get-Service S10eGovernor -ErrorAction SilentlyContinue).StartType -eq 'Automatic'
    Copy-Files      # stops both services
    if (-not (Get-Service S10ePower -ErrorAction SilentlyContinue)) { Ensure-Services 'demand' }
    if ($Off) {
      Remove-ItemProperty $PwrKey CpuOc -ErrorAction SilentlyContinue
      Start-Power 1
      GovParam MaxLittle 1950000
      GovParam MaxMid 2314000
      if ($govWasOn) { Gov 'start' | Out-Null }
      Ok 'A55 back to the stock 1950 MHz ceiling, A75 2314 MHz'
      break
    }
    Set-ItemProperty $PwrKey CpuOc $(if ($Force) { 2 } else { 1 }) -Type DWord
    Start-Power 1
    $k = Show-Key
    $top = [int]$k.CpuOcActive
    if ($top -ne 2106000 -and $top -ne 2002000) {
      Remove-ItemProperty $PwrKey CpuOc -ErrorAction SilentlyContinue; Start-Power 1
      if ($govWasOn) { Gov 'start' | Out-Null }
      Fail ("no A55 level above 1950 MHz allowed (CpuOcStatus {0}): 0x106 = not in this phone's ACPM table, 0x109 = voltage over the limit (-Force allows Samsung's own up to 1250 mV), 0x107 = the table does not match the A55 ladder, 2/3 = sends / temperatures off. Nothing changed. Send power-report.txt" -f $k.CpuOcStatus)
    }
    Ok ("A55 {0} MHz allowed: ACPM level with {1} mV (nothing written to ACPM)" -f ($top / 1000), ($k.CpuOcUv / 1000))
    Run $Ctl @('set', 'little', "$top") | Out-Null
    $mid2400 = $Force -and $k.CpuOcMidOk -eq 1
    if ($mid2400) { Run $Ctl @('set', 'mif', '2093000') | Out-Null; Run $Ctl @('set', 'mid', '2400000') | Out-Null; Info 'A75 at 2400 MHz too (-Force)' }
    $cli = Join-Path $Dst 'clockscli.exe'
    if (Test-Path $cli) { Info 'measured clocks:'; Run $cli @('1', '1') | Out-Null }
    $stress = Join-Path $Dst 'cpustress.exe'
    $bad = $false
    $runs = @(@('60', '0xf', 'A55 x4'), @('60', '0xf', 'A55 x4'))
    if ($mid2400) { $runs += ,@('60', '0x30', 'A75 x2 at 2400') }
    $runs += ,@('30', '0x3f', 'all 6 cores')
    foreach ($r in $runs) {
      Info "cpustress $($r[0]) s on $($r[2]) (A55 $($top / 1000) MHz):"
      $o = Run $stress @($r[0], $r[1])
      if (-not ($o -match '^PASS')) { $bad = $true; Warn "cpustress on $($r[2]): $(($o | Select-Object -Last 1))" }
      Run $Ctl @() | Out-Null
    }
    if ($bad) {
      Remove-ItemProperty $PwrKey CpuOc -ErrorAction SilentlyContinue
      Start-Power 1
      GovParam MaxLittle 1950000
      GovParam MaxMid 2314000
      Run $Ctl @('set', 'mid', '2314000') | Out-Null
      Warn 'computation errors -> removed, A55 back to 1950 MHz, A75 2314 MHz'
    } else {
      GovParam MaxLittle $top
      if ($mid2400) { GovParam MaxMid 2400000 }
      Ok ("kept: A55 ceiling {0} MHz{1} (survives reboots; .\power-s10.ps1 cpuoc -Off removes it)" -f ($top / 1000), $(if ($mid2400) { ', A75 2400 MHz' } else { '' }))
    }
    if ($govWasOn) { Gov 'start' | Out-Null; Info 'governor restarted' }
  }
  'drain' {
    $bs = Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $bs) { Fail 'no BatteryStatus (root\wmi) - battery driver not reporting' }
    if ($bs.PowerOnline) { Fail 'the charger is plugged in - unplug it (the discharge rate is only measured on battery)' }
    $br = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBrightness -ErrorAction SilentlyContinue | Select-Object -First 1
    $brm = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBrightnessMethods -ErrorAction SilentlyContinue | Select-Object -First 1
    $br0 = if ($br) { $br.CurrentBrightness } else { $null }
    $mif0 = (Get-ItemProperty "$GovKey\Parameters" -ErrorAction SilentlyContinue).IdleMifMs
    Add-Type -Namespace S10 -Name Es -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint f);'
    [void][S10.Es]::SetThreadExecutionState([uint32]2147483651)   # 0x80000003 = ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED (v1.5.1: a PowerShell 0x8... literal is a negative Int32)
    function Measure-Drain([string]$Name) {
      Start-Sleep -Seconds 30   # settle: MAX77705 AvgCurrent is a filtered average (v1.6)
      $v = @(); $t0 = Get-Date
      while (((Get-Date) - $t0).TotalSeconds -lt $Secs) {
        $b = Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($b -and $b.DischargeRate -gt 0) { $v += $b.DischargeRate }
        Start-Sleep -Seconds 5
      }
      $gp = Get-ItemProperty "$GovKey\Parameters" -ErrorAction SilentlyContinue
      if ($v.Count) { Ok ("{0,-26} {1,5:N0} mW avg ({2} samples, min {3} max {4}) | MID {5} G3D {6} MIF {7} kHz, Eco {8} %" -f $Name, ($v | Measure-Object -Average).Average, $v.Count, ($v | Measure-Object -Minimum).Minimum, ($v | Measure-Object -Maximum).Maximum, $gp.CurMid, $gp.CurG3d, $gp.CurMif, $gp.EcoPct) }
      else { Warn "${Name}: no discharge-rate reading" }
    }
        # v1.9: diagnostic background that costs power (gpu-s10.ps1 final turns all of it off)
    $bg = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -match '^S10 GPU (watch|fill)$' -and $_.State -ne 'Disabled' } | ForEach-Object { "task '$($_.TaskName)'" })
    $ev = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' -ErrorAction SilentlyContinue
    foreach ($n in 'MALIKM_TGSI_DIR', 'MALIUMD_TC_RESCUE', 'MALIUMD_NO_TC', 'GALLIUM_DRIVER', 'S10_THUMBS') { if ($ev.$n) { $bg += "machine $n" } }
    if ($bg.Count) { Warn ("diagnostic background ON: {0} -> .\gpu-s10.ps1 final, reboot, then measure" -f ($bg -join ', ')) } else { Ok 'no diagnostic background tasks / logging variables' }
    $top = Get-Process | Where-Object { $_.CPU } | Sort-Object CPU -Descending | Select-Object -First 6 | ForEach-Object { '{0} {1:N0}s' -f $_.Name, $_.CPU }
    Info "CPU time since start (top 6): $($top -join ', ')"
    Info "HANDS OFF for ~$([int](($Secs + 30) * 5 / 60) + 1) min: do not touch the phone (the screen goes dark for one row)."
    $pon = Join-Path $PSScriptRoot 'tools\validate\panelon.exe'
    function SetBr($l) { if ($brm) { Invoke-CimMethod -InputObject $brm -MethodName WmiSetBrightness -Arguments @{ Timeout = 0; Brightness = [byte]$l } | Out-Null } }
    $govOn = (Get-Service S10eGovernor -ErrorAction SilentlyContinue).Status -eq 'Running'
    $h = $null
    try {
    SetBr 50; Measure-Drain 'baseline (50 %, governor)'
    if ($brm) { SetBr 0; Measure-Drain 'brightness 0 %'; SetBr 50 } else { Warn 'no brightness control - row skipped' }
    if ($govOn -and (Test-Path $Ctl)) {
      Gov 'stop' | Out-Null
      # v1.7: MIF stays 2093 MHz - at 421 MHz with the panel on the S10 lagged and showed horizontal stripes
      foreach ($p in @(@('little', 442000), @('mid', 507000), @('g3d', 156000), @('mif', 2093000))) { Run $Ctl @('set', $p[0], "$($p[1])") | Out-Null }
      Measure-Drain 'CPU+GPU minimum, MIF 2093, panel on'
      Gov 'start' | Out-Null
    } else { Warn 'governor not running - clocks-minimum row skipped' }
    if (Test-Path $pon) {
      $h = Start-Process $pon -ArgumentList '0', "$($Secs + 40)" -NoNewWindow -PassThru
      Measure-Drain 'panel dark (screen-off state)'
      [void]$h.WaitForExit(($Secs + 60) * 1000)
    } else { Warn "no $pon - panel-dark row skipped" }
    Measure-Drain 'baseline again (drift check)'
    } finally {
      # v1.7: also on Ctrl+C / an error - the governor back on, the panel lit, brightness and the display timeout back
      if ($h -and -not $h.HasExited) { Stop-Process -Id $h.Id -Force -ErrorAction SilentlyContinue }   # the KMD relights the panel
      if ($govOn -and (Get-Service S10eGovernor -ErrorAction SilentlyContinue).Status -ne 'Running') { Gov 'start' | Out-Null; Info 'governor restarted' }
    if ($brm -and $null -ne $br0) { Invoke-CimMethod -InputObject $brm -MethodName WmiSetBrightness -Arguments @{ Timeout = 0; Brightness = [byte]$br0 } | Out-Null }
    [void][S10.Es]::SetThreadExecutionState([uint32]2147483648)
    }
    Ok 'settings restored (governor, panel, brightness) - send power-report.txt'
  }
  'devices' {
    $bs = Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $bs) { Fail 'no BatteryStatus (root\wmi) - battery driver not reporting' }
    if ($bs.PowerOnline) { Fail 'the charger is plugged in - unplug it (the discharge rate is only measured on battery)' }
    Add-Type -Namespace S10 -Name Es2 -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint f);'
    [void][S10.Es2]::SetThreadExecutionState([uint32]2147483651)
    function Rate([string]$Name) {
      Start-Sleep -Seconds 30
      $v = @(); $t0 = Get-Date
      while (((Get-Date) - $t0).TotalSeconds -lt $Secs) {
        $b = Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($b -and $b.DischargeRate -gt 0) { $v += $b.DischargeRate }
        Start-Sleep -Seconds 5
      }
      if (-not $v.Count) { Warn "${Name}: no reading"; return $null }
      $a = ($v | Measure-Object -Average).Average
      Ok ("{0,-34} {1,5:N0} mW avg ({2} samples, min {3} max {4})" -f $Name, $a, $v.Count, ($v | Measure-Object -Minimum).Minimum, ($v | Measure-Object -Maximum).Maximum)
      return $a
    }
    # project HIDs (firmware DSDT): WLAN SAMS9825, BTH0 SAMS9829, AUD0 SAMS9827 (ABOX + CS35L40), VIDC SAMS982A,
    # XHC0 PNP0D10, TSP0 SCSY0761. Storage, display / GPU, I2C, battery are never touched.
    # v2.0.4: touch and the USB host are NOT taken out any more - 2026-11-13 15:27 the phone powered off during a
    # v2.0.3 run and came back without touch; they are the input devices needed to recover.
    $cand = @(@('Wi-Fi', 'ACPI\SAMS9825\*'), @('Bluetooth', 'ACPI\SAMS9829\*'), @('audio + amplifier', 'ACPI\SAMS9827\*'),
              @('video decoder (MFC)', 'ACPI\SAMS982A\*'))
    $devs = @()
    foreach ($c in $cand) {
      $d = Get-PnpDevice -InstanceId $c[1] -ErrorAction SilentlyContinue | Where-Object Status -eq 'OK' | Select-Object -First 1
      if ($d) { $devs += [pscustomobject]@{ Name = $c[0]; Id = $d.InstanceId } } else { Info "$($c[0]): not running - skipped" }
    }
    $top = Get-Process | Where-Object { $_.CPU } | Sort-Object CPU -Descending | Select-Object -First 6 | ForEach-Object { '{0} {1:N0}s' -f $_.Name, $_.CPU }
    Info "CPU time since start (top 6): $($top -join ', ')"
    Info "HANDS OFF for ~$([int](($devs.Count + 3) * ($Secs + 35) / 60) + 1) min (touch is switched off for one row)."
    # v2.0.2: Disable-PnpDevice said "Not supported" for the Wi-Fi (WMI 0x8004100c) - fall back to pnputil, and a
    # device that cannot be switched off is skipped instead of ending the run
    # v2.0.3: Wi-Fi / audio / xHCI / touch are "critical system devices" (pnputil refuses to disable them; same on
    # 2026-11-05, notes/thermal-clocks.md 08:25) -> pnputil /remove-device (driver stopped, D0 exit) and
    # pnputil /scan-devices brings them back.
    $script:removed = @{}
    function DevOff($id) {
      try { Disable-PnpDevice -InstanceId $id -Confirm:$false -ErrorAction Stop; return $true } catch {}
      pnputil /disable-device "$id" 2>&1 | Out-Null
      Start-Sleep -Seconds 2
      if ((Get-PnpDevice -InstanceId $id -ErrorAction SilentlyContinue).Status -eq 'Error') { return $true }
      $o = pnputil /remove-device "$id" 2>&1 | Out-String
      Start-Sleep -Seconds 3
      $st = (Get-PnpDevice -InstanceId $id -ErrorAction SilentlyContinue).Status
      if ($st -ne 'OK') { $script:removed[$id] = $true; Info "  ($id removed - comes back with a device scan)"; return $true }
      Warn ("cannot switch off {0}: {1}" -f $id, ($o -replace '\s+', ' ').Trim()); return $false
    }
    function DevOn($id) {
      if ($script:removed[$id]) {
        pnputil /scan-devices 2>&1 | Out-Null
        for ($i = 0; $i -lt 15 -and (Get-PnpDevice -InstanceId $id -ErrorAction SilentlyContinue).Status -ne 'OK'; $i++) { Start-Sleep -Seconds 1 }
        $script:removed.Remove($id)
        return
      }
      try { Enable-PnpDevice -InstanceId $id -Confirm:$false -ErrorAction Stop } catch { pnputil /enable-device "$id" 2>&1 | Out-Null }
    }
    $downIds = @()   # v2.0.1: not $off - PowerShell names are case-insensitive, that is the -Off switch
    try {
      $base = Rate 'baseline'
      foreach ($d in $devs) {
        if (-not (DevOff $d.Id)) { continue }
        $downIds += $d.Id
        $r = Rate "$($d.Name) OFF"
        if ($null -ne $r -and $null -ne $base) { Info ("  -> {0}: {1:N0} mW" -f $d.Name, ($base - $r)) }
        DevOn $d.Id; $downIds = @($downIds | Where-Object { $_ -ne $d.Id })
      }
      foreach ($d in $devs) { if (DevOff $d.Id) { $downIds += $d.Id } }
      $all = Rate 'all of them OFF'
      if ($null -ne $all -and $null -ne $base) { Info ("  -> together: {0:N0} mW" -f ($base - $all)) }
    } finally {
      foreach ($id in $downIds) { DevOn $id }
      if ($downIds.Count) { Info "switched back on: $($downIds.Count) device(s)" }
    }
    try { $end = Rate 'baseline again (drift check)' } finally { [void][S10.Es2]::SetThreadExecutionState([uint32]2147483648) }
    foreach ($d in $devs) { $s2 = (Get-PnpDevice -InstanceId $d.Id -ErrorAction SilentlyContinue).Status; if ($s2 -ne 'OK') { Warn "$($d.Name) is '$s2' - reboot" } }
    Ok 'done - send power-report.txt'
  }
  'pd' {
    # PMU 0x15860000 status registers, from Samsung's GPL kernel for this SoC (SM-G973F,
    # drivers/soc/samsung/cal-if/exynos9820/flexpmu_cal_local_exynos9820.h: each domain's *_on sequence WAITs for
    # STATUS bit 0 = 1; flexpmu_cal_cpu_exynos9820.h: the cores' and clusters' STATUS, bit 0 = 1 powered).
    $diagExe = 'C:\S10Prov\S10eDiag\s10ediag.exe'
    if (-not (Test-Path $diagExe)) { Fail "no $diagExe (the key agent / S10eDiag is installed by install-in-windows.ps1)" }
    $regs = [ordered]@{
      'CLUSTER0_CPU0 (A55)' = 0x1004; 'CLUSTER0_CPU1 (A55)' = 0x1084; 'CLUSTER0_CPU2 (A55)' = 0x1104; 'CLUSTER0_CPU3 (A55)' = 0x1184
      'CLUSTER0_NONCPU' = 0x1204; 'CLUSTER1_CPU0 (A75)' = 0x1304; 'CLUSTER1_CPU1 (A75)' = 0x1384
      'CLUSTER2_CPU0 (M4)' = 0x1504; 'CLUSTER2_CPU1 (M4)' = 0x1584; 'CLUSTER2_NONCPU (M4 cluster)' = 0x1604
      'AUD' = 0x1904; 'NPU0' = 0x1d04; 'NPU1' = 0x1d84; 'DPU' = 0x1e04; 'DSPM' = 0x1e84; 'DSPS' = 0x1f04
      'EMBEDDED_G3D' = 0x2104; 'FSYS0A' = 0x2204; 'G2D' = 0x2304; 'G3D' = 0x2384; 'ISPHQ' = 0x2404; 'ISPLP' = 0x2484
      'ISPPRE' = 0x2504; 'IVA' = 0x2584; 'MFC' = 0x2604; 'VTS' = 0x2a84; 'VRA2' = 0x2b04
    }
    $used = @{ 'CLUSTER0_NONCPU' = 1; 'DPU' = 1; 'AUD' = 1; 'G3D' = 1; 'EMBEDDED_G3D' = 1; 'FSYS0A' = 1 }
    $on = @()
    foreach ($k in $regs.Keys) {
      $addr = 0x15860000 + $regs[$k]
      $o = (Run $diagExe @('peek', ('0x{0:x}' -f $addr), '4')) -join ' '
      if ($o -match ':\s+([0-9a-fA-F]{8})') {
        $v = [Convert]::ToUInt32($Matches[1], 16)
        $state = if ($v -band 1) { 'ON' } else { 'off' }
        Info ("{0,-30} 0x{1:x8} = {2:x8}  {3}" -f $k, $addr, $v, $state)
        if (($v -band 1) -and -not $used.ContainsKey($k) -and $k -notmatch 'CLUSTER0_CPU|CLUSTER1_CPU') { $on += $k }
      } else { Warn "$k : no answer ($o)" }
    }
    if ($on.Count) { Warn ("powered but not used by Windows: {0} - candidates for the idle floor" -f ($on -join ', ')) }
    else { Ok 'no unused domain is powered (the floor is elsewhere: PMIC rails, USB, panel, UFS link)' }
  }
  'status' {
    foreach ($s in 'S10ePower', 'S10eGovernor') {
      $v = Get-CimInstance Win32_BaseService -Filter "Name='$s'" -ErrorAction SilentlyContinue
      if ($v) { Info "$s : $($v.State), start $($v.StartMode)" } else { Info "$s : not installed" }
    }
    Show-Key | Out-Null
    if ((Get-Service S10ePower -ErrorAction SilentlyContinue).Status -eq 'Running') { Run $Ctl @() | Out-Null }
  }
}
Info "report: $Report"
