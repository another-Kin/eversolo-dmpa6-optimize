<#
.SYNOPSIS
    All-in-one, safe, reversible non-root ADB optimizer for Eversolo DMP-A6 (Android 11 / RK3568).

.DESCRIPTION
    Combines four modules into one self-contained PowerShell script with automatic JSON backup & restore:
      1. Bloat Disabler   - Disables unused factory/test/phone/print/screensaver packages
                            (plus DLNA, QPlay, and hidden Chrome unless kept via flags).
      2. Network Tweaks   - Stops useless cellular, background scan, captive-portal, and DoT
                            chatter; keeps Wi-Fi awake & bumps initial TCP window (safe for
                            new Wi-Fi networks, DHCP, IPv6 link-local, and multicast discovery).
      3. UI/UX Tweaks     - Instant animations (0.0), no heads-up banners or bubbles,
                            500 ms long-press (down from 2000 ms), 85% brightness, 30-min timeout.
      4. App Receiver Tune- Auto-detects TizenTube Cobalt and/or SmartTube if installed;
                            exempts them from Doze, allows background execution (so built-in
                            DIAL/Cast stays ready like Tidal/Qobuz Connect), runs DEX compile,
                            trims memory, and warns if 32-bit TizenTube is installed on arm64.

    NEVER touches: Roon, Tidal/Qobuz Connect, Eversolo player/settings, EQ/DSP, Eversignal,
    Bluetooth, CD playback/ripping, OTA updates, WebView, PrintSpooler, or UserDictionary.

.EXAMPLE
    .\DMP-A6-Optimize.ps1                         # Run everything (saves backup JSON)
    .\DMP-A6-Optimize.ps1 -WhatIfOnly             # Preview changes without modifying device
    .\DMP-A6-Optimize.ps1 -KeepDlna -KeepQplay    # Keep DLNA & QPlay enabled
    .\DMP-A6-Optimize.ps1 -KeepCaptivePortal      # Keep hotel/cafe Wi-Fi login pop-up
    .\DMP-A6-Optimize.ps1 -LaunchTizenTube        # Warm TizenTube Cobalt into background
    .\DMP-A6-Optimize.ps1 -Restore                # Revert using latest backup JSON
#>
[CmdletBinding()]
param(
    [string]$Serial = "",
    [switch]$WhatIfOnly,
    [switch]$Restore,
    [string]$BackupFile = "",
    [switch]$KeepDlna,
    [switch]$KeepQplay,
    [switch]$KeepChrome,
    [switch]$KeepCaptivePortal,
    [switch]$SkipNetwork,
    [switch]$SkipUi,
    [switch]$SkipApps,
    [switch]$LaunchTizenTube,
    [int]$BrightnessPercent = 85,
    [int]$ScreenTimeoutMinutes = 30
)

$ErrorActionPreference = "Stop"

function Resolve-Adb {
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $sdkAdb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
    if (Test-Path $sdkAdb) { return $sdkAdb }
    throw "adb.exe not found. Install Android Platform-Tools and add it to PATH."
}

function Connect-Device {
    param([string]$AdbPath, [string]$RequestedSerial)
    & $AdbPath start-server | Out-Null
    if ($RequestedSerial) { return $RequestedSerial }
    for ($i = 0; $i -lt 10; $i++) {
        $found = (& $AdbPath devices | Select-String '\tdevice$' | ForEach-Object { ($_ -split '\t')[0] } | Select-Object -First 1)
        if ($found) { return $found }
        Start-Sleep -Milliseconds 700
    }
    throw "No online ADB device found. Enable Wireless Debugging and run 'adb devices -l'."
}

function Invoke-AdbShell {
    param([string]$AdbPath, [string]$DevSerial, [string]$Script)
    $clean = $Script -replace "`r", ""
    $out = $clean | & $AdbPath -s $DevSerial shell
    if ($LASTEXITCODE -ne 0) {
        throw "adb shell failed (exit $LASTEXITCODE): $out"
    }
    return ($out -join "`n")
}

function Parse-KeyValues {
    param([string[]]$Lines, [string]$MarkerStart, [string]$MarkerEnd)
    $map = [ordered]@{}
    $inSec = $false
    foreach ($line in $Lines) {
        $t = $line.Trim()
        if ($t -eq $MarkerStart) { $inSec = $true; continue }
        if ($t -eq $MarkerEnd) { break }
        if ($inSec -and $t -match "^([^=]+)=(.*)$") {
            $map[$matches[1]] = $matches[2]
        }
    }
    return $map
}

function Parse-ListSection {
    param([string[]]$Lines, [string]$MarkerStart, [string]$MarkerEnd)
    $items = @()
    $inSec = $false
    foreach ($line in $Lines) {
        $t = $line.Trim()
        if ($t -eq $MarkerStart) { $inSec = $true; continue }
        if ($t -eq $MarkerEnd) { break }
        if ($inSec -and $t) { $items += $t }
    }
    return $items
}

if ($BrightnessPercent -lt 10 -or $BrightnessPercent -gt 100) {
    throw "BrightnessPercent must be between 10 and 100."
}
if ($ScreenTimeoutMinutes -lt 1 -or $ScreenTimeoutMinutes -gt 240) {
    throw "ScreenTimeoutMinutes must be between 1 and 240."
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$adb = Resolve-Adb
$Serial = Connect-Device -AdbPath $adb -RequestedSerial $Serial

# ---------------------------------------------------------------------------
# Restore Mode
# ---------------------------------------------------------------------------
if ($Restore) {
    if (-not $BackupFile) {
        $latest = Get-ChildItem $scriptDir -Filter "dmpa6-backup-*.json" -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if (-not $latest) {
            throw "No dmpa6-backup-*.json found in $scriptDir. Pass -BackupFile explicitly."
        }
        $BackupFile = $latest.FullName
    }
    if (-not (Test-Path $BackupFile)) { throw "Backup file not found: $BackupFile" }

    $bk = Get-Content $BackupFile -Raw | ConvertFrom-Json
    $cmds = New-Object System.Collections.Generic.List[string]

    foreach ($pkg in $bk.disabledPackages) {
        $cmds.Add('pm enable ' + $pkg + ' >/dev/null 2>&1; echo "ENABLE:' + $pkg + '"')
    }
    foreach ($ns in @("global", "secure", "system")) {
        $sec = $bk.originalSettings.$ns
        if (-not $sec) { continue }
        foreach ($prop in $sec.PSObject.Properties) {
            $k = $prop.Name
            $v = [string]$prop.Value
            if ($v -eq "null" -or [string]::IsNullOrWhiteSpace($v)) {
                $cmds.Add('settings delete ' + $ns + ' ' + $k + ' >/dev/null 2>&1; echo "RESTORE:' + $ns + '.' + $k + '=null"')
            } else {
                $cmds.Add('settings put ' + $ns + ' ' + $k + ' ' + $v + ' && echo "RESTORE:' + $ns + '.' + $k + '=' + $v + '"')
            }
        }
    }
    if ($bk.originalSettings.system -and $bk.originalSettings.system.screen_brightness_float) {
        $bf = [string]$bk.originalSettings.system.screen_brightness_float
        if ($bf -ne "null" -and -not [string]::IsNullOrWhiteSpace($bf)) {
            $cmds.Add('cmd display set-brightness ' + $bf + ' 2>/dev/null || true')
        }
    }
    foreach ($app in $bk.tunedApps) {
        if (-not ($bk.originallyWhitelistedApps -contains $app)) {
            $cmds.Add('dumpsys deviceidle whitelist -' + $app + ' >/dev/null 2>&1 || true')
        }
        $cmds.Add('cmd appops set ' + $app + ' RUN_IN_BACKGROUND default 2>/dev/null || true')
        $cmds.Add('cmd appops set ' + $app + ' RUN_ANY_IN_BACKGROUND default 2>/dev/null || true')
        $cmds.Add('cmd appops set ' + $app + ' REQUEST_INSTALL_PACKAGES default 2>/dev/null || true')
        $cmds.Add('am set-standby-bucket ' + $app + ' working_set 2>/dev/null || true')
        $cmds.Add('echo "RESTORE_APP:' + $app + '"')
    }

    Write-Host "Restoring from $BackupFile on $Serial..."
    $out = Invoke-AdbShell -AdbPath $adb -DevSerial $Serial -Script ($cmds -join "`n")
    Write-Host $out
    Write-Host "Restore complete."
    exit 0
}

# ---------------------------------------------------------------------------
# Build Target Lists
# ---------------------------------------------------------------------------
$packagesToDisable = New-Object System.Collections.Generic.List[string]
if (-not $KeepDlna)   { $packagesToDisable.Add("com.zxt.dlna") }
if (-not $KeepQplay)  { $packagesToDisable.Add("com.zidoo.qplay") }
if (-not $KeepChrome) { $packagesToDisable.Add("com.android.chrome") }

# Safe factory, print, carrier, and daydream bloat (never touches audio, EQ, BT, OTA, PrintSpooler, or UserDictionary).
foreach ($p in @(
    "com.cghs.stresstest",
    "com.DeviceTest",
    "com.zidoo.test",
    "com.android.providers.calendar",
    "com.android.bips",
    "com.android.printservice.recommendation",
    "com.android.bookmarkprovider",
    "com.android.dreams.basic",
    "com.android.dreams.phototable",
    "com.android.egg",
    "com.android.settings.intelligence",
    "com.android.smspush",
    "com.android.mms.service",
    "com.android.simappdialog",
    "com.android.providers.blockednumber"
)) {
    $packagesToDisable.Add($p)
}

$globalTargets = [ordered]@{}
$secureTargets = [ordered]@{}
$systemTargets = [ordered]@{}

if (-not $SkipNetwork) {
    $globalTargets["wifi_sleep_policy"]                       = "2"
    $globalTargets["wifi_scan_always_enabled"]                = "0"
    $globalTargets["ble_scan_always_enabled"]                 = "0"
    $globalTargets["wifi_wakeup_enabled"]                     = "0"
    $globalTargets["mobile_data_always_on"]                   = "0"
    $globalTargets["mobile_data"]                             = "0"
    $globalTargets["private_dns_mode"]                        = "off"
    $globalTargets["tcp_default_init_rwnd"]                   = "60"
    $globalTargets["network_recommendations_enabled"]         = "0"
    $globalTargets["wifi_networks_available_notification_on"] = "0"
    $secureTargets["adaptive_connectivity_enabled"]           = "0"
    if (-not $KeepCaptivePortal) {
        $globalTargets["captive_portal_mode"]              = "0"
        $globalTargets["captive_portal_detection_enabled"] = "0"
    }
}

$brightnessFloat = [math]::Round($BrightnessPercent / 100.0, 2).ToString([System.Globalization.CultureInfo]::InvariantCulture)
$brightnessInt = [string][int][math]::Round(255 * ($BrightnessPercent / 100.0))
$timeoutMs = [string]($ScreenTimeoutMinutes * 60 * 1000)

if (-not $SkipUi) {
    $globalTargets["window_animation_scale"]         = "0.0"
    $globalTargets["transition_animation_scale"]     = "0.0"
    $globalTargets["animator_duration_scale"]        = "0.0"
    $globalTargets["heads_up_notifications_enabled"] = "0"
    $globalTargets["notification_bubbles"]           = "0"
    $secureTargets["long_press_timeout"]             = "500"
    $systemTargets["screen_brightness"]              = $brightnessInt
    $systemTargets["screen_brightness_float"]        = $brightnessFloat
    $systemTargets["screen_off_timeout"]             = $timeoutMs
}

$optionalReceiverApps = @(
    "io.gh.reisxd.tizentube.cobalt",
    "org.smarttube.stable"
)

# ---------------------------------------------------------------------------
# [1/4] Capture Snapshot & Save Backup
# ---------------------------------------------------------------------------
Write-Host "[1/4] Capturing pre-optimization snapshot from $Serial..."

$gKeys = ($globalTargets.Keys -join " ")
$sKeys = ($secureTargets.Keys -join " ")
$yKeys = ($systemTargets.Keys -join " ")

$probeScript = @"
echo "MODEL=`$(getprop ro.product.model)"
echo "ANDROID=`$(getprop ro.build.version.release)"
echo "ABIS=`$(getprop ro.product.cpu.abilist)"
echo "---ENABLED---"
pm list packages -e | sed 's/^package://'
echo "---END_ENABLED---"
echo "---GLOBAL---"
for k in $gKeys; do echo "`$k=`$(settings get global `$k)"; done
echo "---END_GLOBAL---"
echo "---SECURE---"
for k in $sKeys; do echo "`$k=`$(settings get secure `$k)"; done
echo "---END_SECURE---"
echo "---SYSTEM---"
for k in $yKeys; do echo "`$k=`$(settings get system `$k)"; done
echo "---END_SYSTEM---"
echo "---WHITELIST---"
dumpsys deviceidle whitelist | awk -F, '/^user,/ {print `$2}'
echo "---END_WHITELIST---"
echo "---APPS---"
for p in io.gh.reisxd.tizentube.cobalt org.smarttube.stable; do
  if pm path "`$p" >/dev/null 2>&1; then
    abi=`$(dumpsys package "`$p" | grep -m1 'primaryCpuAbi=' | cut -d= -f2 | tr -d ' \r')
    echo "`$p=`$abi"
  fi
done
echo "---END_APPS---"
"@

$snapRaw = Invoke-AdbShell -AdbPath $adb -DevSerial $Serial -Script $probeScript
$snapLines = $snapRaw -split "`n"

$enabledPkgs = Parse-ListSection -Lines $snapLines -MarkerStart "---ENABLED---" -MarkerEnd "---END_ENABLED---"
$origGlobal  = Parse-KeyValues   -Lines $snapLines -MarkerStart "---GLOBAL---"  -MarkerEnd "---END_GLOBAL---"
$origSecure  = Parse-KeyValues   -Lines $snapLines -MarkerStart "---SECURE---"  -MarkerEnd "---END_SECURE---"
$origSystem  = Parse-KeyValues   -Lines $snapLines -MarkerStart "---SYSTEM---"  -MarkerEnd "---END_SYSTEM---"
$origWhite   = Parse-ListSection -Lines $snapLines -MarkerStart "---WHITELIST---" -MarkerEnd "---END_WHITELIST---"
$foundApps   = Parse-KeyValues   -Lines $snapLines -MarkerStart "---APPS---"    -MarkerEnd "---END_APPS---"

$willDisable = @($packagesToDisable | Where-Object { $enabledPkgs -contains $_ })
$willTuneApps = if ($SkipApps) { @() } else { @($foundApps.Keys) }

if ($WhatIfOnly) {
    Write-Host "[WhatIfOnly] Device: $Serial"
    Write-Host "  Would disable ($($willDisable.Count) pkgs): $($willDisable -join ', ')"
    Write-Host "  Would set global: $($globalTargets.Keys -join ', ')"
    Write-Host "  Would set secure: $($secureTargets.Keys -join ', ')"
    Write-Host "  Would set system: $($systemTargets.Keys -join ', ') ($BrightnessPercent% brightness, ${ScreenTimeoutMinutes}m timeout)"
    Write-Host "  Would tune apps:  $(if ($willTuneApps.Count) { $willTuneApps -join ', ' } else { '(none detected)' })"
    exit 0
}

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$backupPath = Join-Path $scriptDir "dmpa6-backup-$stamp.json"
$backupObj = [ordered]@{
    timestamp                 = (Get-Date).ToString("o")
    originalSettings          = [ordered]@{
        global = $origGlobal
        secure = $origSecure
        system = $origSystem
    }
    disabledPackages          = $willDisable
    tunedApps                 = $willTuneApps
    originallyWhitelistedApps = $origWhite
}
$backupObj | ConvertTo-Json -Depth 5 | Set-Content -Path $backupPath -Encoding UTF8
Write-Host "      Backup saved -> $backupPath"

# ---------------------------------------------------------------------------
# [2/4] Apply Package Disables, Network, UI/UX, and App Receiver Tuning
# ---------------------------------------------------------------------------
Write-Host "[2/4] Applying optimizations..."
$cmds = New-Object System.Collections.Generic.List[string]

foreach ($pkg in $willDisable) {
    $cmds.Add('r=$(pm disable-user --user 0 ' + $pkg + ' 2>&1 | tr "\n" " "); echo "DISABLE:' + $pkg + ' -> $r"')
    $cmds.Add('am force-stop ' + $pkg + ' 2>/dev/null || true')
}
foreach ($k in $globalTargets.Keys) {
    $v = $globalTargets[$k]
    $cmds.Add('settings put global ' + $k + ' ' + $v + ' && echo "GLOBAL:' + $k + '=' + $v + '"')
}
foreach ($k in $secureTargets.Keys) {
    $v = $secureTargets[$k]
    $cmds.Add('settings put secure ' + $k + ' ' + $v + ' && echo "SECURE:' + $k + '=' + $v + '"')
}
foreach ($k in $systemTargets.Keys) {
    $v = $systemTargets[$k]
    $cmds.Add('settings put system ' + $k + ' ' + $v + ' && echo "SYSTEM:' + $k + '=' + $v + '"')
}
if (-not $SkipUi) {
    $cmds.Add('cmd display set-brightness ' + $brightnessFloat + ' 2>/dev/null || true')
}

foreach ($app in $willTuneApps) {
    $cmds.Add('dumpsys deviceidle whitelist +' + $app + ' >/dev/null 2>&1 || true')
    $cmds.Add('cmd appops set ' + $app + ' RUN_IN_BACKGROUND allow 2>/dev/null || true')
    $cmds.Add('cmd appops set ' + $app + ' RUN_ANY_IN_BACKGROUND allow 2>/dev/null || true')
    $cmds.Add('cmd appops set ' + $app + ' REQUEST_INSTALL_PACKAGES ignore 2>/dev/null || true')
    $cmds.Add('am set-standby-bucket ' + $app + ' active 2>/dev/null || true')
    $cmds.Add('cmd package compile -m speed -f ' + $app + ' >/dev/null 2>&1 || true')
    if ($app -eq "org.smarttube.stable") {
        $cmds.Add('cmd appops set ' + $app + ' SYSTEM_ALERT_WINDOW allow 2>/dev/null || true')
    }
    if ($app -eq "io.gh.reisxd.tizentube.cobalt" -and $LaunchTizenTube) {
        $cmds.Add('if [ -z "$(pidof ' + $app + ')" ]; then am start -n ' + $app + '/dev.cobalt.app.MainActivity >/dev/null; sleep 6; input keyevent KEYCODE_HOME; sleep 2; fi')
    }
    $cmds.Add('if [ -n "$(pidof ' + $app + ')" ]; then am send-trim-memory ' + $app + ' RUNNING_MODERATE 2>/dev/null || true; fi')
    $cmds.Add('echo "APP_TUNED:' + $app + '"')
}

$applyOut = Invoke-AdbShell -AdbPath $adb -DevSerial $Serial -Script ($cmds -join "`n")
Write-Host $applyOut

# ---------------------------------------------------------------------------
# [3/4] Verify Core Services & Live State
# ---------------------------------------------------------------------------
Write-Host "[3/4] Verifying core services & live state..."
$verifyScript = @'
echo "=== CORE_SERVICES ==="
ps -A -o PID,NAME | grep -iE 'raat_server|zitc_server|ziqbz_server|musicserver|audioserver|com\.eversolo\.eq|com\.malbers\.eversignal|tizentube|smarttube' || true
echo "=== DISPLAY_BRIGHTNESS ==="
dumpsys display | grep -iE 'mScreenBrightness=' | head -n 2 || true
echo "=== FREE_RAM ==="
cat /proc/meminfo | grep -E 'MemTotal|MemAvailable'
echo "=== DIAL_8012 ==="
cat /proc/net/tcp /proc/net/tcp6 | grep -i ':1F4C' | head -n 1 || echo "CLOSED (open TizenTube Cobalt once to start)"
'@
$verifyOut = Invoke-AdbShell -AdbPath $adb -DevSerial $Serial -Script $verifyScript
Write-Host $verifyOut

# Helpful hint if 32-bit TizenTube Cobalt is installed on 64-bit DMP-A6
if ($foundApps.Contains("io.gh.reisxd.tizentube.cobalt") -and $foundApps["io.gh.reisxd.tizentube.cobalt"] -eq "armeabi-v7a") {
    Write-Host ""
    Write-Host "TIP: TizenTube Cobalt is installed as 32-bit (armeabi-v7a). Install cobalt-arm64.apk (v2.0.3+) over it"
    Write-Host "     with 'adb install -r cobalt-arm64.apk' to cut startup CPU ~45% and dirty RAM ~27%."
}

Write-Host ""
Write-Host "[4/4] Done! Revert everything anytime with:"
Write-Host "  powershell -NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`" -Restore -BackupFile `"$backupPath`""
