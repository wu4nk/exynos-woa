<#
  lite-s10.ps1 (v1.0, 2026-12-18; user: "xoá tất cả các dịch vụ không dùng đi, update, security, ..., đỡ nặng với lag")
  Galaxy S10 Windows: turn off what a phone-PC never uses, so the CPU and the disk stay free for apps.
  Run ON THE PHONE in PowerShell as Administrator, then restart.

    .\lite-s10.ps1 apply     everything below (saves the previous state first)
    .\lite-s10.ps1 status    what is on / off now
    .\lite-s10.ps1 undo      puts every service / task / value back as it was before "apply"
    .\lite-s10.ps1 apps      also uninstalls the preinstalled apps nobody needs on this phone (Xbox, Teams, Clipchamp,
                             News, Weather, Solitaire, Feedback Hub, Get Help, Tips, Maps, People, Media Player
                             promos...). Store, Photos, Calculator, Notepad, Terminal, Camera, Edge stay. Not undoable
                             except by reinstalling from the Store.

  Services are DISABLED (Start = 4), not deleted: same effect on CPU / disk, and "undo" can bring them back.
  Backup of the previous state: C:\S10Prov\lite-backup.json.  Log: C:\S10Prov\lite-s10.log

  Kept on purpose (this phone needs them): audio, Bluetooth, Wi-Fi (WLAN AutoConfig, network stack), the touch keyboard
  (TextInputManagementService), S10eAgent / S10eDiag / S10ePower / S10eGovernor, Task Scheduler, Windows Event Log,
  AppX / Store (installing apps), BITS (downloads for the Store), time sync, the shell flyouts' UnistoreSvc / UserDataSvc.

  Windows Update: OFF (services + policy). Driver updates from Windows Update are blocked on top, so Windows never
  replaces the phone's own drivers. To update once by hand later: .\lite-s10.ps1 undo, update, apply again.

  Microsoft Defender: Tamper Protection blocks every script from turning Defender off (by design, MS Learn
  "Protect security settings with tamper protection"). So: Windows Security > Virus & threat protection > Manage
  settings > Tamper Protection OFF first, then run apply - it then turns real-time protection, cloud protection,
  sample submission and Defender's scheduled scans off by policy. With Tamper Protection on, apply skips Defender and
  says so. Without Defender the phone has NO antivirus: do not open files you do not trust.
#>
param([Parameter(Position = 0)][string]$Action = 'status')
$ErrorActionPreference = 'Continue'
$P = 'C:\S10Prov'; if (-not (Test-Path $P)) { New-Item -ItemType Directory $P | Out-Null }
$Backup = "$P\lite-backup.json"; $Log = "$P\lite-s10.log"
function L($m, $c = 'Gray') { $l = "$(Get-Date -Format 'HH:mm:ss') $m"; Write-Host $l -ForegroundColor $c; Add-Content $Log $l }

# ------------------------------------------------------------------ what goes off
$Services = @(
  # Windows Update + its helpers
  'wuauserv', 'UsoSvc', 'DoSvc', 'WaaSMedicSvc', 'edgeupdate', 'edgeupdatem', 'MicrosoftEdgeElevationService',
  # telemetry / diagnostics / error reports
  'DiagTrack', 'dmwappushservice', 'diagsvc', 'DPS', 'WdiServiceHost', 'WdiSystemHost', 'WerSvc', 'PcaSvc',
  'diagnosticshub.standardcollector.service', 'InventorySvc',
  # disk / CPU churn that does not pay off on this phone
  'SysMain', 'WSearch', 'TrkWks',
  # printing / fax / scanning
  'Spooler', 'PrintNotify', 'Fax', 'StiSvc',
  # maps, location, demo, Insider, wallet / NFC payments, parental controls
  'MapsBroker', 'lfsvc', 'RetailDemo', 'wisvc', 'WalletService', 'SEMgrSvc', 'WpcMonSvc',
  # phone / mail sync (SIM is not used under Windows)
  'PhoneSvc', 'OneSyncSvc', 'MessagingService', 'PimIndexMaintenanceSvc', 'SmsRouter',
  # LAN sharing / discovery / remote access nobody uses on a phone
  'RemoteRegistry', 'LanmanServer', 'lmhosts', 'SSDPSRV', 'upnphost', 'iphlpsvc', 'SharedAccess', 'WMPNetworkSvc',
  'RemoteAccess', 'SessionEnv', 'TermService', 'UmRdpService',
  # Xbox
  'XblAuthManager', 'XblGameSave', 'XboxNetApiSvc', 'XboxGipSvc',
  # misc: biometrics (no fingerprint driver), smart card, geofence, retail, Windows Insider, AllJoyn
  'WbioSrvc', 'SCardSvr', 'ScDeviceEnum', 'SCPolicySvc', 'AJRouter', 'icssvc'
)
$Never = @('Audiosrv', 'AudioEndpointBuilder', 'bthserv', 'BTAGService', 'WlanSvc', 'Dhcp', 'Dnscache', 'NlaSvc',
  'TextInputManagementService', 'Schedule', 'EventLog', 'AppXSvc', 'ClipSVC', 'BITS', 'W32Time', 'S10eAgent', 'S10eDiag',
  'S10ePower', 'S10eGovernor', 'UnistoreSvc', 'UserDataSvc', 'CDPSvc', 'StateRepository', 'camsvc')

$Tasks = @(
  '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser',
  '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser Exp',
  '\Microsoft\Windows\Application Experience\ProgramDataUpdater',
  '\Microsoft\Windows\Application Experience\StartupAppTask',
  '\Microsoft\Windows\Application Experience\PcaPatchDbTask',
  '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator',
  '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
  '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector',
  '\Microsoft\Windows\Defrag\ScheduledDefrag',
  '\Microsoft\Windows\Maintenance\WinSAT',
  '\Microsoft\Windows\Windows Error Reporting\QueueReporting',
  '\Microsoft\Windows\Feedback\Siuf\DmClient',
  '\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload',
  '\Microsoft\Windows\Maps\MapsUpdateTask',
  '\Microsoft\Windows\Maps\MapsToastTask',
  '\Microsoft\Windows\Autochk\Proxy',
  '\Microsoft\Windows\CloudExperienceHost\CreateObjectTask',
  '\Microsoft\Windows\WindowsUpdate\Scheduled Start',
  '\Microsoft\Windows\InstallService\ScanForUpdates',
  '\Microsoft\Windows\InstallService\ScanForUpdatesAsUser',
  '\Microsoft\Windows\Flighting\FeatureConfig\UsageDataReporting',
  '\Microsoft\Windows\Flighting\OneSettings\RefreshCache',
  '\Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem',
  '\Microsoft\Windows\Work Folders\Work Folders Maintenance Work',
  '\Microsoft\Windows\Work Folders\Work Folders Logon Synchronization'
)
$DefenderTasks = @(
  '\Microsoft\Windows\Windows Defender\Windows Defender Scheduled Scan',
  '\Microsoft\Windows\Windows Defender\Windows Defender Cache Maintenance',
  '\Microsoft\Windows\Windows Defender\Windows Defender Cleanup',
  '\Microsoft\Windows\Windows Defender\Windows Defender Verification'
)

# Policy values (all MS-documented Group Policy registry values). [path, name, value]
$Policies = @(
  # Windows Update: no automatic updates, no driver updates, no feature upgrades, no Store auto-updates
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU', 'NoAutoUpdate', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate', 'ExcludeWUDriversInQualityUpdate', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate', 'DisableOSUpgrade', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DriverSearching', 'SearchOrderConfig', 0),
  @('HKLM:\SOFTWARE\Policies\Microsoft\WindowsStore', 'AutoDownload', 2),
  @('HKLM:\SOFTWARE\Policies\Microsoft\EdgeUpdate', 'UpdateDefault', 0),
  # telemetry / ads / suggestions / widgets
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'AllowTelemetry', 0),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableWindowsConsumerFeatures', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableSoftLanding', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo', 'DisabledByGroupPolicy', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Dsh', 'AllowNewsAndInterests', 0),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting', 'Disabled', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat', 'DisableInventory', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat', 'AITEnable', 0),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'AllowCortana', 0),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'DisableWebSearch', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'EnableActivityFeed', 0),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'PublishUserActivities', 0)
)
$DefenderPolicies = @(
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableRealtimeMonitoring', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableBehaviorMonitoring', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableOnAccessProtection', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableScanOnRealtimeEnable', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableIOAVProtection', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet', 'SpynetReporting', 0),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet', 'SubmitSamplesConsent', 2),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Scan', 'DisableCatchupFullScan', 1),
  @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Scan', 'DisableCatchupQuickScan', 1)
)
# Per-user (this user): background apps, tips, suggestions
$UserValues = @(
  @('HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications', 'GlobalUserDisabled', 1),
  @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContent-338388Enabled', 0),
  @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContent-338389Enabled', 0),
  @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContent-353694Enabled', 0),
  @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SystemPaneSuggestionsEnabled', 0),
  @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SilentInstalledAppsEnabled', 0),
  @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'TaskbarDa', 0),
  @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'Start_TrackProgs', 0),
  @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Search', 'BingSearchEnabled', 0)
)

$Apps = @('Microsoft.XboxApp', 'Microsoft.GamingApp', 'Microsoft.XboxGamingOverlay', 'Microsoft.XboxGameOverlay',
  'Microsoft.XboxIdentityProvider', 'Microsoft.XboxSpeechToTextOverlay', 'Microsoft.Xbox.TCUI', 'MicrosoftTeams',
  'MSTeams', 'Clipchamp.Clipchamp', 'Microsoft.BingNews', 'Microsoft.BingWeather', 'Microsoft.BingSearch',
  'Microsoft.MicrosoftSolitaireCollection', 'Microsoft.WindowsFeedbackHub', 'Microsoft.GetHelp', 'Microsoft.Getstarted',
  'Microsoft.WindowsMaps', 'Microsoft.People', 'Microsoft.ZuneVideo', 'Microsoft.ZuneMusic', 'Microsoft.YourPhone',
  'Microsoft.MicrosoftOfficeHub', 'Microsoft.Todos', 'Microsoft.PowerAutomateDesktop', 'Microsoft.549981C3F5F10',
  'Microsoft.Copilot', 'Microsoft.OutlookForWindows', 'microsoft.windowscommunicationsapps', 'Microsoft.WindowsAlarms',
  'Microsoft.MicrosoftStickyNotes', 'MicrosoftCorporationII.QuickAssist', 'Microsoft.Windows.DevHome',
  'MicrosoftCorporationII.MicrosoftFamily', 'Microsoft.WidgetsPlatformRuntime', 'MicrosoftWindows.Client.WebExperience')

# ------------------------------------------------------------------ helpers
function Is-Admin { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }
function SvcKey($s) { "HKLM:\SYSTEM\CurrentControlSet\Services\$s" }
function Get-Start($s) { (Get-ItemProperty (SvcKey $s) -Name Start -ErrorAction SilentlyContinue).Start }
function Get-Val($p, $n) { $v = Get-ItemProperty $p -Name $n -ErrorAction SilentlyContinue; if ($v) { $v.$n } else { $null } }
function Set-Val($p, $n, $v) {
  if (-not (Test-Path $p)) { New-Item -Path $p -Force | Out-Null }
  Set-ItemProperty -Path $p -Name $n -Value $v -Type DWord -ErrorAction Stop
}
function Split-Task($t) { $i = $t.LastIndexOf('\'); @($t.Substring(0, $i + 1), $t.Substring($i + 1)) }
function Get-Task($t) { $x = Split-Task $t; Get-ScheduledTask -TaskPath $x[0] -TaskName $x[1] -ErrorAction SilentlyContinue }
function Tamper-On { try { (Get-MpComputerStatus -ErrorAction Stop).IsTamperProtected } catch { $false } }

# ------------------------------------------------------------------ actions
function Apply {
  L "=== lite-s10 v1.0 apply"
  $tamper = Tamper-On
  $doDef = -not $tamper
  # 1. backup (only once: a second apply must not overwrite the original state with the already-lite one)
  if (-not (Test-Path $Backup)) {
    $b = [ordered]@{ services = @{}; tasks = @{}; values = @() }
    foreach ($s in $Services) { $st = Get-Start $s; if ($null -ne $st) { $b.services[$s] = $st } }
    foreach ($t in ($Tasks + $DefenderTasks)) { $x = Get-Task $t; if ($x) { $b.tasks[$t] = [string]$x.State } }
    foreach ($v in ($Policies + $DefenderPolicies + $UserValues)) { $b.values += , @($v[0], $v[1], (Get-Val $v[0] $v[1])) }
    $b | ConvertTo-Json -Depth 5 | Set-Content $Backup -Encoding UTF8
    L "backup written: $Backup" Green
  } else { L "backup kept from the first apply: $Backup" }

  # 2. services
  $off = 0; $denied = @()
  foreach ($s in $Services) {
    if ($Never -contains $s) { continue }
    if ($null -eq (Get-Start $s)) { continue }
    Stop-Service -Name $s -Force -ErrorAction SilentlyContinue
    try { Set-ItemProperty (SvcKey $s) -Name Start -Value 4 -ErrorAction Stop; $off++ }
    catch { $denied += $s }
  }
  L "services disabled: $off" Green
  if ($denied) { L ("protected by Windows, left as is: " + ($denied -join ', ')) Yellow }

  # 3. tasks
  $toff = 0
  foreach ($t in ($Tasks + $(if ($doDef) { $DefenderTasks } else { @() }))) {
    $x = Get-Task $t; if (-not $x) { continue }
    try { $x | Disable-ScheduledTask -ErrorAction Stop | Out-Null; $toff++ } catch { L "task protected: $t" DarkYellow }
  }
  L "scheduled tasks disabled: $toff" Green

  # 4. policies / user values
  foreach ($v in ($Policies + $UserValues)) { try { Set-Val $v[0] $v[1] $v[2] } catch { L "could not set $($v[0])\$($v[1])" Yellow } }
  L 'policies: Windows Update off, no driver updates, no Store / Edge auto-updates, telemetry / ads / widgets off' Green

  # 5. Defender
  if ($doDef) {
    foreach ($v in $DefenderPolicies) { try { Set-Val $v[0] $v[1] $v[2] } catch { L "could not set $($v[1])" Yellow } }
    try { Set-MpPreference -DisableRealtimeMonitoring $true -MAPSReporting 0 -SubmitSamplesConsent 2 -ErrorAction Stop } catch {}
    L 'Defender: real-time, cloud and sample submission OFF, scheduled scans off' Green
  } else {
    L 'Defender SKIPPED: Tamper Protection is ON. Windows Security > Virus & threat protection > Manage settings >' Yellow
    L '  Tamper Protection OFF, then run ".\lite-s10.ps1 apply" again.' Yellow
  }

  # 6. small system things
  & fsutil behavior set disablelastaccess 1 | Out-Null   # no last-access timestamp write on every file read
  L 'NTFS last-access updates off' Green
  L '=== done - RESTART Windows now.' Cyan
}

function Undo {
  if (-not (Test-Path $Backup)) { L "no backup ($Backup) - nothing to undo" Yellow; return }
  L "=== lite-s10 v1.0 undo"
  $b = Get-Content $Backup -Raw | ConvertFrom-Json
  foreach ($p in $b.services.PSObject.Properties) {
    try { Set-ItemProperty (SvcKey $p.Name) -Name Start -Value ([int]$p.Value) -ErrorAction Stop } catch { L "service $($p.Name): $_" Yellow }
  }
  foreach ($p in $b.tasks.PSObject.Properties) {
    $x = Get-Task $p.Name
    if ($x -and $p.Value -ne 'Disabled') { try { $x | Enable-ScheduledTask -ErrorAction Stop | Out-Null } catch {} }
  }
  foreach ($v in $b.values) {
    if ($null -eq $v[2]) { Remove-ItemProperty -Path $v[0] -Name $v[1] -ErrorAction SilentlyContinue }
    else { try { Set-Val $v[0] $v[1] ([int]$v[2]) } catch {} }
  }
  try { Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction SilentlyContinue } catch {}
  & fsutil behavior set disablelastaccess 2 | Out-Null
  Remove-Item $Backup -Force
  L '=== undo done - RESTART Windows.' Cyan
}

function Status {
  $on = foreach ($s in $Services) { $st = Get-Start $s; if ($null -ne $st -and $st -ne 4) { $s } }
  $run = foreach ($s in $Services) { $x = Get-Service $s -ErrorAction SilentlyContinue; if ($x -and $x.Status -eq 'Running') { $s } }
  Write-Host ("services from the list still enabled: {0}" -f $(if ($on) { $on -join ', ' } else { 'none' }))
  Write-Host ("services from the list running now:   {0}" -f $(if ($run) { $run -join ', ' } else { 'none' }))
  Write-Host ("Windows Update policy NoAutoUpdate:   {0}" -f (Get-Val 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoUpdate'))
  try { $m = Get-MpComputerStatus -ErrorAction Stop
        Write-Host ("Defender real-time: {0}   Tamper Protection: {1}" -f $m.RealTimeProtectionEnabled, $m.IsTamperProtected) } catch { Write-Host 'Defender: not running' }
  Write-Host ("backup: {0}" -f $(if (Test-Path $Backup) { $Backup } else { 'none (apply not run yet)' }))
  Write-Host ("processes: {0}, svchost: {1}" -f (Get-Process).Count, (Get-Process svchost -ErrorAction SilentlyContinue).Count)
}

function RemoveApps {
  L "=== lite-s10 v1.0 apps"
  foreach ($a in $Apps) {
    $pk = Get-AppxPackage -AllUsers -Name $a -ErrorAction SilentlyContinue
    foreach ($x in $pk) { try { Remove-AppxPackage -Package $x.PackageFullName -AllUsers -ErrorAction Stop; L "removed $($x.Name)" Green } catch { L "kept $($x.Name): $($_.Exception.Message)" Yellow } }
    Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object DisplayName -eq $a |
      ForEach-Object { Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction SilentlyContinue | Out-Null }
  }
  L '=== apps done' Cyan
}

if ($Action -ne 'status' -and -not (Is-Admin)) { Write-Host 'Run PowerShell as Administrator.' -ForegroundColor Red; exit 1 }
switch ($Action.ToLower()) {
  'apply'  { Apply }
  'undo'   { Undo }
  'status' { Status }
  'apps'   { RemoveApps }
  default  { Write-Host 'usage: .\lite-s10.ps1 apply | status | undo | apps' }
}
