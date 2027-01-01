# ============================================================
# EcoLearn - ablation experiment (navigation + video scenario)
#
# Measures which green technique causes which saving.
# Each run starts the app with a FORCED configuration
# (intent extra "eco_config"), so no manual switching is needed.
#
# Configurations (with -Design Full, n techniques):
#   none            baseline (Normal Mode)
#   <t>             one technique on      (n configs)
#   all-<t>         one technique off     (n configs, leave-one-out)
#   all             full Eco Mode
#
# Order: every repetition runs ALL configurations once, in a new
# random order (blocked randomisation), so battery level and
# phone temperature drift do not bias one configuration.
#
# Each run has two separately measured phases:
#   1. Navigation: open a lesson, expand a chapter, go back,
#      repeated -NavCycles times (same work in every run).
#   2. Video: app restarted, video opened, played -Duration s.
# Columns starting "Nav_" are navigation; the others are video.
#
# Per phase it records:
#   - CPU %            (top, every second)
#   - Memory PSS (KB)  (dumpsys meminfo, every 5 s)
#   - Estimated energy (dumpsys batterystats, mAh for this app)
#   - the app's own log (performance_log_v3.csv: execution time,
#     network bytes, RSS; every row carries the config code)
#
# Example:
#   .\ecolearn_ablation.ps1 -Repeats 10 -Duration 60
#   .\ecolearn_ablation.ps1 -Design OneOn -Repeats 10      # fewer configs
#
# BEFORE RUNNING (see EXPERIMENT.md)
#   1. Install a PROFILE build:  flutter run --profile   (then close it)
#   2. Log in once in the app.
#   3. Phone: LIGHT system theme, auto-brightness off, other apps
#      closed, same Wi-Fi for every run, battery 60-90 %.
#   4. Check the screen coordinates below for your device.
# ============================================================

param(
    # Techniques that ACT in this scenario. imageDownscale and
    # wifiOnlySync do nothing while watching a video, so they are
    # left out (they would only add configurations that measure
    # nothing). Use the image / quiz scenarios for those.
    [string[]]$Techniques = @(
        "localData", "optimisedMedia", "offlineCache",
        "darkTheme", "noAnimations"
    ),

    [ValidateSet("Full", "OneOn", "LeaveOneOut")]
    [string]$Design = "Full",

    # Repetitions of the whole set of configurations
    [int]$Repeats = 10,

    # Seconds of video measurement per run
    [int]$Duration = 60,

    # Navigation loops per run (about 4 s each; 8 = about 30 s)
    [int]$NavCycles = 8,

    [ValidateSet("Phone", "Emulator")]
    [string]$Device = "Phone",

    # Screen brightness during the test (0-255 on most phones)
    [int]$Brightness = 128,

    # Random seed, so the run order can be reported and repeated
    [int]$Seed = 2026
)

$ErrorActionPreference = "Stop"

# ============================================================
# CONFIGURATION
# ============================================================

$adb      = "C:\Users\user\AppData\Local\Android\Sdk\platform-tools\adb.exe"
$package  = "com.ecolearn.ecolearn_app"
$activity = "$package/.MainActivity"
$memoryEverySeconds = 5

# All techniques, in the same order as EcoTechnique in
# lib/config/eco_config.dart (used to build the config code).
$allTechniques = [ordered]@{
    localData      = "LD"
    optimisedMedia = "OM"
    offlineCache   = "OC"
    wifiOnlySync   = "WS"
    imageDownscale = "ID"
    darkTheme      = "DT"
    noAnimations   = "AN"
}

foreach ($t in $Techniques) {
    if (-not $allTechniques.Contains($t)) {
        Write-Host "ERROR: unknown technique '$t'."
        exit 1
    }
}

# ============================================================
# SCREEN COORDINATES (same as ecolearn_measure.ps1)
# ============================================================

if ($Device -eq "Phone") {
    $lessonsNavX = 410; $lessonsNavY = 2274
    $lessonX     = 663; $lessonY     = 574
    $chapterX    = 785; $chapterY    = 447
    $videoX      = 540; $videoY      = 1121
    $playX       = 551; $playY       = 1183
    $backX       = 77;  $backY       = 198
} else {
    $lessonsNavX = 418; $lessonsNavY = 2253
    $lessonX     = 504; $lessonY     = 444
    $chapterX    = 417; $chapterY    = 406
    $videoX      = 433; $videoY      = 646
    $playX       = 542; $playY       = 1159
    $backX       = 68;  $backY       = 193
}

# ============================================================
# CONFIGURATIONS
# ============================================================

# Returns the set of techniques that are ON for a config string
function Get-EnabledSet {
    param([string]$Config)
    $all = @($allTechniques.Keys)
    if ($Config -eq "none") { return @() }
    if ($Config -eq "all")  { return $all }
    if ($Config.StartsWith("all-")) {
        $off = $Config.Substring(4).Split(",")
        return @($all | Where-Object { $off -notcontains $_ })
    }
    return @($Config.Split(","))
}

function Get-ConfigCode {
    param([string]$Config)
    $on = Get-EnabledSet -Config $Config
    $parts = foreach ($k in $allTechniques.Keys) {
        if ($on -contains $k) { $allTechniques[$k] } else { ".." }
    }
    return ($parts -join "-")
}

$configs = New-Object System.Collections.Generic.List[string]
$configs.Add("none")
if ($Design -in @("Full", "OneOn")) {
    foreach ($t in $Techniques) { $configs.Add($t) }
}
if ($Design -in @("Full", "LeaveOneOut")) {
    foreach ($t in $Techniques) { $configs.Add("all-$t") }
}
$configs.Add("all")

# ============================================================
# OUTPUT
# ============================================================

$timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$outputDir = Join-Path $PSScriptRoot "automated_results"
if (!(Test-Path $outputDir)) {
    New-Item -ItemType Directory -Path $outputDir | Out-Null
}

$samplesCsv = Join-Path $outputDir "Ablation_Samples_${Device}_${timestamp}.csv"
$summaryCsv = Join-Path $outputDir "Ablation_Summary_${Device}_${timestamp}.csv"
$appLogCsv  = Join-Path $outputDir "Ablation_AppLog_${Device}_${timestamp}.csv"

# ============================================================
# HELPERS
# ============================================================

function Tap-Screen {
    param([int]$X, [int]$Y, [int]$Wait = 2)
    & $adb shell input tap $X $Y
    Start-Sleep -Seconds $Wait
}

# Returns @{ App = app CPU %; Device = whole-phone CPU % (0-100) }
#
# App CPU is only the EcoLearn process. Video decoding runs in
# Android's media/codec processes, NOT in the app, so for video the
# app CPU misses most of the cost. Device CPU (from the header of
# the same "top" output) includes it. Report both.
function Get-CpuPercent {
    param([string]$AppPid)
    # Two frames 1 s apart; the second frame is a proper
    # 1-second measurement.
    $lines = (& $adb shell top -b -n 2 -d 1 -p $AppPid 2>$null) -split "`r?`n"
    $app = $null
    $device = $null
    foreach ($line in $lines) {
        # Header, e.g. "800%cpu  35%user  0%nice  20%sys 740%idle ..."
        if ($line -match "(\d+)%cpu\s.*?(\d+)%idle") {
            $total = [double]$Matches[1]
            $idle  = [double]$Matches[2]
            if ($total -gt 0) {
                $device = [math]::Round(($total - $idle) / $total * 100, 2)
            }
        }
        if ($line -match "^\s*$AppPid\s+") {
            $parts = ($line.Trim()) -split "\s+"
            if ($parts.Count -gt 8 -and $parts[8] -match '^\d+(\.\d+)?$') {
                $app = [double]$parts[8]   # keep the LAST match (frame 2)
            }
        }
    }
    return @{ App = $app; Device = $device }
}

function Get-MemoryPssKb {
    $text = (& $adb shell dumpsys meminfo $package 2>$null) -join "`n"
    if ($text -match "TOTAL PSS:\s+(\d+)") { return [int]$Matches[1] }
    if ($text -match "(?m)^\s*TOTAL\s+(\d+)") { return [int]$Matches[1] }
    return $null
}

# App UID in batterystats form, e.g. 10234 -> u0a234
function Get-BatteryStatsUid {
    # Most reliable: "package:com.ecolearn.ecolearn_app uid:10234"
    $line = (& $adb shell pm list packages -U $package 2>$null) -join "`n"
    if ($line -match "uid:(\d+)") {
        return "u0a{0}" -f ([int]$Matches[1] - 10000)
    }
    # Other Android versions: userId=10234 or appId=10234
    $text = (& $adb shell dumpsys package $package 2>$null) -join "`n"
    if ($text -match "(?:userId|appId)=(\d+)") {
        return "u0a{0}" -f ([int]$Matches[1] - 10000)
    }
    return $null
}

# Estimated energy of this app since the last reset (mAh).
# This is Android's power-model ESTIMATE, not a hardware
# measurement.
#
# Android updates the per-app estimate in batches, so right after
# a run the app's line is sometimes missing. Therefore:
#   - up to 4 attempts, 3 s apart
#   - reads the normal text report, and as a backup the
#     machine-readable "--checkin" report (line "...,pwi,uid,<mAh>")
#   - if all attempts fail, the raw report is saved in
#     automated_results\debug_batterystats_run<N>.txt for checking
function Get-EstimatedMah {
    param([string]$BsUid, [string]$RunNo = "0")
    if (-not $BsUid) { return $null }

    # u0a234 -> 10234 (numeric UID used by --checkin)
    $numericUid = 10000 + [int]($BsUid.Substring(3))

    $text = ""
    for ($attempt = 1; $attempt -le 4; $attempt++) {
        $text = (& $adb shell dumpsys batterystats 2>$null) -join "`n"
        if ($text -match "(?im)^\s*uid\s+${BsUid}:\s+([\d.]+)") {
            return [double]$Matches[1]
        }

        $check = (& $adb shell dumpsys batterystats --checkin 2>$null) -join "`n"
        if ($check -match "(?m)^9,${numericUid},l,pwi,uid,([\d.]+)") {
            return [double]$Matches[1]
        }

        Start-Sleep -Seconds 3
    }

    # Still nothing: keep the raw report so the cause can be checked
    try {
        $debugFile = Join-Path $outputDir "debug_batterystats_run$RunNo.txt"
        $text | Out-File -FilePath $debugFile -Encoding utf8
        Write-Host "  (no energy value - raw report saved to $debugFile)"
    } catch { }
    return $null
}

function Get-BatteryLevel {
    $text = (& $adb shell dumpsys battery 2>$null) -join "`n"
    if ($text -match "(?m)^\s*level:\s*(\d+)") { return [int]$Matches[1] }
    return $null
}

function Start-App {
    param([string]$Config)
    # -S = force-stop first, so every run starts the same way
    & $adb shell am start -S -n $activity --es eco_config $Config | Out-Null
    Start-Sleep -Seconds 5
}

function Open-VideoScenario {
    param([string]$Config)

    Start-App -Config $Config

    Tap-Screen -X $lessonsNavX -Y $lessonsNavY -Wait 3
    Tap-Screen -X $lessonX -Y $lessonY -Wait 3
    Tap-Screen -X $chapterX -Y $chapterY -Wait 3

    # A first open may download the file, so wait longer
    Tap-Screen -X $videoX -Y $videoY -Wait 8

    # Autoplay is off in every configuration (Chewie default),
    # so play is always pressed.
    Tap-Screen -X $playX -Y $playY -Wait 2
}

# Runs the navigation loop ON THE PHONE in the background, so
# the screens keep changing while CPU and memory are sampled.
# Start on the Lessons page. A chapter expands in place (it is
# not a new page), so one "back" returns to the lesson list.
function Start-NavigationLoop {
    $steps = "input tap $lessonX $lessonY; sleep 1; " +
             "input tap $chapterX $chapterY; sleep 1; " +
             "input keyevent 4; sleep 1"
    $count = (1..$NavCycles) -join " "
    $cmd = "for i in $count; do $steps; done"
    return Start-Process -FilePath $adb -ArgumentList "shell `"$cmd`"" -NoNewWindow -PassThru
}

# Samples CPU and memory for one phase. The phase ends after
# -Seconds, or, if -Loop is given, when that process has finished.
function Measure-Phase {
    param(
        [string]$Phase, [string]$AppPid, [hashtable]$RunInfo,
        [int]$Seconds = 0, $Loop = $null
    )
    $cpuValues = @()
    $devValues = @()
    $memValues = @()
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $i = 0
    while ($(if ($Loop) { -not $Loop.HasExited } else { $sw.Elapsed.TotalSeconds -lt $Seconds })) {
        $i++
        $cpuResult = Get-CpuPercent -AppPid $AppPid
        $cpu = $cpuResult.App
        $dev = $cpuResult.Device
        $mem = $null
        if (($i % $memoryEverySeconds) -eq 1) { $mem = Get-MemoryPssKb }

        if ($null -ne $cpu) { $cpuValues += $cpu }
        if ($null -ne $dev) { $devValues += $dev }
        if ($null -ne $mem) { $memValues += $mem }

        $samples.Add([PSCustomObject]@{
            Run                = $RunInfo.Run
            Repeat             = $RunInfo.Repeat
            Config             = $RunInfo.Config
            Code               = $RunInfo.Code
            Phase              = $Phase
            Second             = [math]::Round($sw.Elapsed.TotalSeconds, 1)
            CPU_Percent        = $cpu
            Device_CPU_Percent = $dev
            PSS_KB             = $mem
        })
    }
    return @{
        CpuAvg  = if ($cpuValues.Count) { ($cpuValues | Measure-Object -Average).Average } else { $null }
        CpuMax  = if ($cpuValues.Count) { ($cpuValues | Measure-Object -Maximum).Maximum } else { $null }
        DevAvg  = if ($devValues.Count) { ($devValues | Measure-Object -Average).Average } else { $null }
        MemAvg  = if ($memValues.Count) { ($memValues | Measure-Object -Average).Average } else { $null }
        MemMax  = if ($memValues.Count) { ($memValues | Measure-Object -Maximum).Maximum } else { $null }
        Count   = $cpuValues.Count
        Seconds = [math]::Round($sw.Elapsed.TotalSeconds, 1)
    }
}

function Get-AppPid {
    $id = ((& $adb shell pidof $package 2>$null) -join " ").Trim()
    if ([string]::IsNullOrWhiteSpace($id)) { return $null }
    return ($id -split "\s+")[0]
}

# ============================================================
# CHECK DEVICE
# ============================================================

& $adb get-state 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host "ERROR: Android device not detected. Run: adb devices"
    exit 1
}

$bsUid = Get-BatteryStatsUid
if (-not $bsUid) {
    Write-Host "WARNING: app UID not found - energy estimate will be empty."
    Write-Host "Check with: adb shell pm list packages -U $package"
} else {
    Write-Host "App UID for batterystats: $bsUid"
}

$totalRuns = $configs.Count * $Repeats
$minutes   = [math]::Ceiling($totalRuns * ($Duration + 35 + 4 * $NavCycles + 20) / 60)

Write-Host ""
Write-Host "============================================"
Write-Host " EcoLearn ablation (navigation + video)"
Write-Host " Design: $Design | Configs: $($configs.Count) | Repeats: $Repeats"
Write-Host " Runs: $totalRuns | about $minutes minutes"
Write-Host " Seed: $Seed"
Write-Host "============================================"
foreach ($c in $configs) { Write-Host ("  {0,-24} {1}" -f $c, (Get-ConfigCode $c)) }
Write-Host ""
Write-Host "Phone in LIGHT theme, auto-brightness off, logged in?"
Read-Host "Press Enter to start"

# Fixed brightness for every run (restored at the end)
$oldBrightnessMode = (& $adb shell settings get system screen_brightness_mode).Trim()
$oldBrightness     = (& $adb shell settings get system screen_brightness).Trim()
& $adb shell settings put system screen_brightness_mode 0
& $adb shell settings put system screen_brightness $Brightness

# Let batterystats count while the USB cable is connected.
# (The phone is still powered by USB, so the BATTERY % is not
# meaningful in this test; use the separate battery-drain test.)
& $adb shell dumpsys battery unplug | Out-Null

# Start with an empty app log on the phone
$phoneLog = "/sdcard/Android/data/$package/files/performance_log_v3.csv"
try { & $adb shell rm -f $phoneLog 2>$null | Out-Null } catch { }

$samples = New-Object System.Collections.Generic.List[object]
$summary = New-Object System.Collections.Generic.List[object]
$rng = New-Object System.Random($Seed)

try {
    # --------------------------------------------------------
    # WARM-UP (not recorded): one run per configuration, so the
    # SQLite data, Firestore cache and the cached files (original
    # AND optimised) exist before measuring. Every measured run is
    # then a "warm" run, the same for all configurations.
    # --------------------------------------------------------
    Write-Host "Warm-up: one unrecorded run per configuration..."
    foreach ($c in $configs) {
        Write-Host "  warm-up $c"
        Open-VideoScenario -Config $c
        Start-Sleep -Seconds 10
        Tap-Screen -X $backX -Y $backY -Wait 2
    }
    # The warm-up rows are removed from the app log
    try { & $adb shell rm -f $phoneLog 2>$null | Out-Null } catch { }

    # --------------------------------------------------------
    # MEASURED RUNS
    # --------------------------------------------------------
    $runNo = 0
    for ($rep = 1; $rep -le $Repeats; $rep++) {

        # New random order for this repetition
        $order = @($configs | Sort-Object { $rng.Next() })

        for ($pos = 0; $pos -lt $order.Count; $pos++) {
            $config = $order[$pos]
            $code   = Get-ConfigCode -Config $config
            $runNo++

            Write-Host ""
            Write-Host ("---- Run {0}/{1} | rep {2} | {3} ({4}) ----" -f $runNo, $totalRuns, $rep, $config, $code)

            $batteryStart = Get-BatteryLevel
            $runInfo = @{ Run = $runNo; Repeat = $rep; Config = $config; Code = $code }

            # ---------- Phase 1: navigation ----------
            Start-App -Config $config
            Tap-Screen -X $lessonsNavX -Y $lessonsNavY -Wait 3

            $appPid = Get-AppPid
            if (-not $appPid) {
                Write-Host "ERROR: EcoLearn is not running. Run skipped."
                continue
            }

            & $adb shell dumpsys batterystats --reset | Out-Null
            $navLoop = Start-NavigationLoop
            $nav = Measure-Phase -Phase "Navigation" -AppPid $appPid -RunInfo $runInfo -Loop $navLoop
            $navMah = Get-EstimatedMah -BsUid $bsUid -RunNo "${runNo}_nav"

            # ---------- Phase 2: video ----------
            # Restarts the app, so navigation cannot affect it
            Open-VideoScenario -Config $config

            $appPid = Get-AppPid
            if (-not $appPid) {
                Write-Host "ERROR: EcoLearn is not running. Run skipped."
                continue
            }

            # Reset after Play: this mAh covers playback only
            & $adb shell dumpsys batterystats --reset | Out-Null
            Start-Sleep -Seconds 3

            $video = Measure-Phase -Phase "Video" -AppPid $appPid -RunInfo $runInfo -Seconds $Duration

            # Leaving the video page writes the "Video Session" row
            Tap-Screen -X $backX -Y $backY -Wait 2

            $mah = Get-EstimatedMah -BsUid $bsUid -RunNo "${runNo}_video"
            $batteryEnd = Get-BatteryLevel

            $summary.Add([PSCustomObject]@{
                Run              = $runNo
                Repeat           = $rep
                Position         = $pos + 1
                Config           = $config
                Code             = $code
                CPU_Avg_Percent  = $video.CpuAvg
                CPU_Max_Percent  = $video.CpuMax
                Device_CPU_Avg_Percent = $video.DevAvg
                PSS_Avg_KB       = $video.MemAvg
                PSS_Max_KB       = $video.MemMax
                Est_Energy_mAh   = $mah
                Battery_Start    = $batteryStart
                Battery_End      = $batteryEnd
                CPU_Samples      = $video.Count
                Actual_Seconds   = $video.Seconds
                Nav_CPU_Avg_Percent        = $nav.CpuAvg
                Nav_CPU_Max_Percent        = $nav.CpuMax
                Nav_Device_CPU_Avg_Percent = $nav.DevAvg
                Nav_PSS_Avg_KB             = $nav.MemAvg
                Nav_PSS_Max_KB             = $nav.MemMax
                Nav_Est_Energy_mAh         = $navMah
                Nav_CPU_Samples            = $nav.Count
                Nav_Seconds                = $nav.Seconds
                Time             = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
            })

            Write-Host ("Navigation: app CPU {0:N2} % | device CPU {1:N2} % | PSS {2:N0} KB | est. {3} mAh" -f $nav.CpuAvg, $nav.DevAvg, $nav.MemAvg, $navMah)
            Write-Host ("Video     : app CPU {0:N2} % | device CPU {1:N2} % | PSS {2:N0} KB | est. {3} mAh" -f $video.CpuAvg, $video.DevAvg, $video.MemAvg, $mah)

            # Save after every run, so a crash loses nothing
            $summary | Export-Csv -Path $summaryCsv -NoTypeInformation
        }
    }
}
finally {
    & $adb shell dumpsys battery reset | Out-Null
    & $adb shell settings put system screen_brightness_mode $oldBrightnessMode
    & $adb shell settings put system screen_brightness $oldBrightness

    $samples | Export-Csv -Path $samplesCsv -NoTypeInformation
    $summary | Export-Csv -Path $summaryCsv -NoTypeInformation

    try { & $adb pull $phoneLog $appLogCsv 2>$null | Out-Null }
    catch { Write-Host "Could not copy the app log: $_" }
}

Write-Host ""
Write-Host "============================================"
Write-Host " DONE"
Write-Host "============================================"
Write-Host "Per-run summary    : $summaryCsv"
Write-Host "Per-second samples : $samplesCsv"
Write-Host "App log            : $appLogCsv"
Write-Host ""
Write-Host "Analyse with:  python analyse_ablation.py `"$summaryCsv`""
