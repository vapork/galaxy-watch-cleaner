<#
.SYNOPSIS
    Galaxy Watch Cleaner & Optimizer
    Safe wireless ADB debloating, wakelock isolation, UI responsiveness tuning, and AOT speed compilation for Samsung Galaxy Watch 4 / 5 / 6 / 7 / Ultra (One UI Watch 5 - 8).

.DESCRIPTION
    Automates wireless ADB optimization without root:
      1. Auto-discovers already-paired Wear OS watches via `adb mdns services` / `adb devices`, or connects/pairs using `-Target` and `-PairCode`.
      2. Disables safe Tier 1 telemetry, unused Bixby listeners (when using Google Assistant / Gemini), duplicate TTS, Smart Switch watchers, and Android 16 AdServices/FederatedCompute stubs.
      3. Optionally strips unused Tier 2 user/Samsung apps and preloaded novelty watch faces while preserving Health, Health Monitor, Samsung Pay, Google Assistant hooks, Media Controls, and your active watch face.
      4. Restricts background/wakelock AppOps noise on GooglePartnerSetup and ROM-protected daemons.
      5. Tunes UI animation scales to 0.5x and AOT-compiles (`cmd package compile -m speed -f`) active watch apps & your current watch face to eliminate runtime JIT CPU & battery overhead.

.PARAMETER Target
    Wireless ADB endpoint (<WATCH_IP>:<PORT>) if not already listed in `adb devices`.

.PARAMETER PairTarget
    Wireless debugging pairing endpoint (<WATCH_IP>:<PAIR_PORT>) when pairing a PC for the first time.

.PARAMETER PairCode
    6-digit Wi-Fi pairing code shown in Wireless debugging -> Pair new device.

.PARAMETER All
    Runs SafeTelemetry, UnusedWatchFaces, TuneAnimations, and CompileAOT (leaves Tier 2 optional user apps untouched unless `-OptionalApps` is also passed).

.PARAMETER SafeTelemetry
    Disables packages in packages/tier1-telemetry-bixby.txt and isolates protected daemons via AppOps.

.PARAMETER OptionalApps
    Processes packages/tier2-optional-apps.txt (uninstalls 3rd-party packages for user 0; disables redundant Samsung apps). Review packages/tier2-optional-apps.txt first!

.PARAMETER UnusedWatchFaces
    Disables unused stock watch faces in packages/watchfaces-unused.txt while keeping your active watch face intact.

.PARAMETER TuneAnimations
    Sets window, transition, and animator scales to 0.5x for snappier responsiveness.

.PARAMETER CompileAOT
    Runs `cmd package compile -m speed -f` on installed third-party apps, your active watch face, Health Services, Samsung Health, Assistant, Maps, Messages, Pay, and Media Controller.

.PARAMETER Restore
    Re-enables packages from all package lists (`pm enable` + `cmd package install-existing`), resets GooglePartnerSetup AppOps, and restores 1.0x animation scales.

.EXAMPLE
    .\clean-galaxy-watch.ps1 -PairTarget <WATCH_IP>:<PAIR_PORT> -PairCode 123456 -Target <WATCH_IP>:<PORT> -All
    .\clean-galaxy-watch.ps1 -Target <WATCH_IP>:<PORT> -All -OptionalApps
#>

[CmdletBinding()]
param (
    [string]$Target = "",
    [string]$PairTarget = "",
    [string]$PairCode = "",
    [switch]$All,
    [switch]$SafeTelemetry,
    [switch]$OptionalApps,
    [switch]$UnusedWatchFaces,
    [switch]$TuneAnimations,
    [switch]$CompileAOT,
    [switch]$Restore
)

$ErrorActionPreference = "Continue"

function Write-Header($text) {
    Write-Host "`n========================================================" -ForegroundColor Cyan
    Write-Host "  $text" -ForegroundColor White
    Write-Host "========================================================" -ForegroundColor Cyan
}

function Write-Success($text) {
    Write-Host "  [+] $text" -ForegroundColor Green
}

function Write-Info($text) {
    Write-Host "  [*] $text" -ForegroundColor Yellow
}

function Write-Failure($text) {
    Write-Host "  [-] $text" -ForegroundColor Red
}

if (-not (Get-Command adb -ErrorAction SilentlyContinue)) {
    Write-Failure "ADB (Android Debug Bridge) was not found in PATH. Install Android SDK Platform Tools first."
    exit 1
}

if ($PairTarget -and $PairCode) {
    Write-Header "Pairing Wireless ADB ($PairTarget)"
    & adb pair $PairTarget $PairCode
}

if ($Target) {
    Write-Info "Connecting to $Target..."
    & adb connect $Target | Out-Null
}

function Get-WatchDevice {
    $devicesRaw = & adb devices
    $lines = $devicesRaw | Where-Object { $_ -match "\s+device$" }
    if ($lines.Count -eq 0) {
        # Attempt mDNS auto-discovery if already paired
        $mdnsRaw = & adb mdns services 2>&1
        foreach ($m in $mdnsRaw) {
            if ($m -match "_adb-tls-connect\._tcp\s+(\S+)") {
                $discovered = $matches[1].Trim()
                Write-Info "Discovered paired watch via mDNS at $discovered. Connecting..."
                & adb connect $discovered | Out-Null
            }
        }
        $devicesRaw = & adb devices
        $lines = $devicesRaw | Where-Object { $_ -match "\s+device$" }
    }

    if ($lines.Count -eq 0) {
        Write-Failure "No active Wear OS device connected over ADB."
        Write-Info "On your watch: Settings -> Developer options -> Wireless debugging (keep screen awake), then re-run with -Target <WATCH_IP>:<PORT>."
        exit 1
    }

    $deviceList = @()
    foreach ($l in $lines) {
        $deviceList += ($l -split "\s+")[0]
    }
    if ($deviceList.Count -eq 1) {
        return $deviceList[0]
    }

    Write-Info "Multiple ADB devices detected:"
    for ($i = 0; $i -lt $deviceList.Count; $i++) {
        Write-Host "    [$($i+1)] $($deviceList[$i])"
    }
    $sel = Read-Host "Select watch device number (1-$($deviceList.Count))"
    return $deviceList[[int]$sel - 1]
}

$watch = Get-WatchDevice
Write-Header "Galaxy Watch Cleaner - Target: $watch"

function Exec-AdbShell($cmd) {
    $out = & adb -s $watch shell $cmd 2>&1
    return ($out | Out-String).Trim()
}

$model = Exec-AdbShell "getprop ro.product.model"
$androidVer = Exec-AdbShell "getprop ro.build.version.release"
$oneUi = Exec-AdbShell "getprop ro.build.version.oneui"
$hw = Exec-AdbShell "getprop ro.hardware"
Write-Info "Model: $model | Android: $androidVer | One UI: $oneUi | SoC: $hw"

if (-not ($All -or $SafeTelemetry -or $OptionalApps -or $UnusedWatchFaces -or $TuneAnimations -or $CompileAOT -or $Restore)) {
    Write-Host "`nSelect an optimization option:" -ForegroundColor Yellow
    Write-Host "  [1] Recommended Clean & Optimize (Safe Telemetry + Unused Watch Faces + 0.5x Animations + AOT Speed)"
    Write-Host "  [2] Full Clean (Recommended + Optional Apps from packages/tier2-optional-apps.txt)"
    Write-Host "  [3] Safe Telemetry, Bixby, Demo & AdServices Debloat Only"
    Write-Host "  [4] Remove Unused Preloaded Watch Faces Only"
    Write-Host "  [5] AOT Speed Compile Active Watch Apps + Watch Face"
    Write-Host "  [6] Restore All Packages & Reset Animation Scales"
    Write-Host "  [0] Exit"
    $choice = Read-Host "`nEnter choice"

    switch ($choice) {
        "1" { $All = $true }
        "2" { $All = $true; $OptionalApps = $true }
        "3" { $SafeTelemetry = $true }
        "4" { $UnusedWatchFaces = $true }
        "5" { $CompileAOT = $true }
        "6" { $Restore = $true }
        default { exit 0 }
    }
}

function Read-PackageList($relativePath) {
    $full = Join-Path $PSScriptRoot $relativePath
    if (-not (Test-Path $full)) {
        Write-Failure "Package list not found: $full"
        return @()
    }
    $list = @()
    foreach ($line in (Get-Content $full)) {
        $clean = ($line -split "#")[0].Trim()
        if ($clean -ne "") { $list += $clean }
    }
    return $list
}

function Disable-PackageSafely($pkg) {
    $installed = Exec-AdbShell "pm list packages $pkg"
    if ($installed -notmatch "package:$([regex]::Escape($pkg))(\r|\n|$)") {
        return
    }
    $res = Exec-AdbShell "pm disable-user --user 0 $pkg"
    if ($res -match "disabled-user" -or $res -match "new state") {
        Write-Success "Disabled: $pkg"
    } else {
        Exec-AdbShell "cmd appops set $pkg RUN_IN_BACKGROUND ignore" | Out-Null
        Exec-AdbShell "cmd appops set $pkg RUN_ANY_IN_BACKGROUND ignore" | Out-Null
        Exec-AdbShell "cmd appops set $pkg WAKE_LOCK ignore" | Out-Null
        Write-Info "$pkg is protected — isolated via AppOps."
    }
    Exec-AdbShell "am force-stop $pkg" | Out-Null
}

# 1. TIER 1: SAFE TELEMETRY, BIXBY, DEMO & ADSERVICES
if ($All -or $SafeTelemetry) {
    Write-Header "Removing Safe Telemetry, Unused Bixby & AdServices"
    foreach ($pkg in (Read-PackageList "packages\tier1-telemetry-bixby.txt")) {
        Disable-PackageSafely $pkg
    }
    Write-Info "Restricting background alarms/wakelocks on GooglePartnerSetup..."
    Exec-AdbShell "cmd appops set com.google.android.partnersetup RUN_IN_BACKGROUND ignore" | Out-Null
    Exec-AdbShell "cmd appops set com.google.android.partnersetup WAKE_LOCK ignore" | Out-Null
    Write-Success "Tier 1 cleanup complete."
}

# 2. TIER 2: OPTIONAL APPS
if ($OptionalApps) {
    Write-Header "Removing Optional / Redundant Watch Apps"
    $thirdPartyRaw = Exec-AdbShell "pm list packages -3"
    foreach ($pkg in (Read-PackageList "packages\tier2-optional-apps.txt")) {
        if ($thirdPartyRaw -match "package:$([regex]::Escape($pkg))(\r|\n|$)") {
            $uRes = Exec-AdbShell "pm uninstall --user 0 $pkg"
            if ($uRes -match "Success") {
                Write-Success "Uninstalled (--user 0): $pkg"
            } else {
                Disable-PackageSafely $pkg
            }
        } else {
            Disable-PackageSafely $pkg
        }
    }
    Write-Success "Tier 2 optional app cleanup complete."
}

# 3. UNUSED WATCH FACES (PROTECTS ACTIVE WATCH FACE)
if ($All -or $UnusedWatchFaces) {
    Write-Header "Disabling Unused Preloaded Watch Faces"
    $wallDump = Exec-AdbShell "dumpsys wallpaper | grep mWallpaperComponent="
    foreach ($pkg in (Read-PackageList "packages\watchfaces-unused.txt")) {
        if ($wallDump -match [regex]::Escape($pkg)) {
            Write-Info "Skipping active watch face: $pkg"
            continue
        }
        Disable-PackageSafely $pkg
    }
    Write-Success "Unused watch face cleanup complete."
}

# 4. UI ANIMATION SCALES (0.5x)
if ($All -or $TuneAnimations) {
    Write-Header "Tuning UI Animation Scales (0.5x)"
    Exec-AdbShell "settings put global window_animation_scale 0.5" | Out-Null
    Exec-AdbShell "settings put global transition_animation_scale 0.5" | Out-Null
    Exec-AdbShell "settings put global animator_duration_scale 0.5" | Out-Null
    Write-Success "Animation scales set to 0.5x."
}

# 5. AOT SPEED COMPILATION
if ($All -or $CompileAOT) {
    Write-Header "AOT Speed Compiling Active Watch Apps (Exynos Optimization)"
    $targets = New-Object System.Collections.Generic.HashSet[string]

    # Detect active watch face package automatically
    $wallDump = Exec-AdbShell "dumpsys wallpaper | grep mWallpaperComponent="
    if ($wallDump -match "ComponentInfo\{([^/]+)/") {
        $wfPkg = $matches[1].Trim()
        if ($wfPkg -ne "com.samsung.android.wearable.sysui") {
            [void]$targets.Add($wfPkg)
        }
    }

    # Core kept Wear OS / Samsung packages that ship speed-profile / install-dm
    $corePackages = @(
        "com.samsung.android.wear.shealth",
        "com.samsung.android.shealthmonitor",
        "com.google.android.wearable.healthservices",
        "com.google.android.wearable.assistant",
        "com.google.android.wearable.dwf.receiver",
        "com.google.android.apps.messaging",
        "com.google.android.apps.maps",
        "com.samsung.android.samsungpay.gear",
        "com.samsung.android.mediacontroller",
        "com.samsung.android.app.routines"
    )
    foreach ($c in $corePackages) { [void]$targets.Add($c) }

    # Any enabled third-party apps
    $userApps = Exec-AdbShell "pm list packages -3 -e"
    foreach ($line in ($userApps -split "`n")) {
        if ($line -match "package:(\S+)") {
            [void]$targets.Add($matches[1].Trim())
        }
    }

    foreach ($pkg in $targets) {
        $exists = Exec-AdbShell "pm list packages -e $pkg"
        if ($exists -notmatch "package:$([regex]::Escape($pkg))(\r|\n|$)") { continue }
        Write-Info "Compiling $pkg to native ARM code (-m speed)... (30-90s on large APKs)"
        $res = Exec-AdbShell "cmd package compile -m speed -f $pkg"
        if ($res -match "Success") {
            Write-Success "$pkg -> [status=speed]"
        } else {
            Write-Info "$pkg result: $res"
        }
    }
    Write-Success "AOT compilation complete."
}

# 6. RESTORE
if ($Restore) {
    Write-Header "Restoring Packages & Stock Animation Scales"
    $allFiles = @("packages\tier1-telemetry-bixby.txt", "packages\tier2-optional-apps.txt", "packages\watchfaces-unused.txt")
    foreach ($f in $allFiles) {
        foreach ($pkg in (Read-PackageList $f)) {
            Exec-AdbShell "cmd package install-existing $pkg" | Out-Null
            Exec-AdbShell "pm enable $pkg" | Out-Null
            Exec-AdbShell "cmd appops set $pkg RUN_IN_BACKGROUND default" | Out-Null
            Exec-AdbShell "cmd appops set $pkg RUN_ANY_IN_BACKGROUND default" | Out-Null
            Exec-AdbShell "cmd appops set $pkg WAKE_LOCK default" | Out-Null
        }
    }
    Exec-AdbShell "cmd appops set com.google.android.partnersetup RUN_IN_BACKGROUND default" | Out-Null
    Exec-AdbShell "cmd appops set com.google.android.partnersetup WAKE_LOCK default" | Out-Null
    Exec-AdbShell "settings put global window_animation_scale 1.0" | Out-Null
    Exec-AdbShell "settings put global transition_animation_scale 1.0" | Out-Null
    Exec-AdbShell "settings put global animator_duration_scale 1.0" | Out-Null
    Write-Success "Stock packages & 1.0x animations restored. (Play Store user apps can be reinstalled from Play Store if uninstalled.)"
}

Write-Header "System Health Summary"
Write-Host (Exec-AdbShell "head -n 6 /proc/meminfo") -ForegroundColor Cyan
Write-Host (Exec-AdbShell "df -h /data") -ForegroundColor Cyan
Write-Success "Done! Remember to turn off Wireless debugging on your watch to save battery."
