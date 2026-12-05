# Dota family bots updater: downloads the newest bots, installs them, then starts Dota.
# Run by the "Update bots & play Dota" desktop shortcut. Safe to run any time Dota is closed.
param([switch]$NoLaunch)
$ErrorActionPreference = 'Stop'
$repoZip = 'https://codeload.github.com/remington-lis/dota-family-bots/zip/refs/heads/main'
$work = Join-Path $env:LOCALAPPDATA 'DotaBotsUpdater'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$log = Join-Path $work 'update.log'
function Say($m) { $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m"; Write-Host $m; Add-Content -Path $log -Value $line }

# 1. Find Dota 2 (any Steam library on this computer)
function Find-Dota {
    $steam = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    $libs = @()
    if ($steam) {
        $libs += ($steam -replace '/', '\')
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            $libs += (Select-String -Path $vdf -Pattern '"path"\s+"([^"]+)"' | ForEach-Object { $_.Matches[0].Groups[1].Value -replace '\\\\', '\' })
        }
    }
    $libs += 'C:\Program Files (x86)\Steam'
    foreach ($l in ($libs | Select-Object -Unique)) {
        if (Test-Path (Join-Path $l 'steamapps\common\dota 2 beta')) {
            $d = Join-Path $l 'steamapps\common\dota 2 beta\game\dota\scripts\vscripts'
            New-Item -ItemType Directory -Force -Path $d | Out-Null
            return $d
        }
    }
    throw 'Could not find Dota 2. Is it installed through Steam?'
}

try {
    if (Get-Process dota2 -ErrorAction SilentlyContinue) {
        Say 'Dota is already running - close it first so the bots can update.'
        Start-Sleep 6
        exit 1
    }
    $vscripts = Find-Dota
    $bots = Join-Path $vscripts 'bots'
    Say "Dota bots folder: $bots"

    # 2. Download the newest version
    $zip = Join-Path $work 'latest.zip'
    $unz = Join-Path $work 'latest'
    Say 'Downloading the newest bots...'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri $repoZip -OutFile $zip -UseBasicParsing
    if (Test-Path $unz) { Remove-Item -Recurse -Force $unz }
    Expand-Archive -Path $zip -DestinationPath $unz -Force
    $src = Get-ChildItem $unz -Directory | Select-Object -First 1
    $srcBots = Join-Path $src.FullName 'bots'
    if (-not (Test-Path (Join-Path $srcBots 'hero_selection.lua'))) { throw 'Download looks incomplete - keeping the current bots.' }
    $ver = Get-Content (Join-Path $src.FullName 'VERSION.txt') -ErrorAction SilentlyContinue | Select-Object -First 1
    # keep this updater itself current for next time
    $newUpdater = Join-Path $src.FullName 'updater\update-bots.ps1'
    if (Test-Path $newUpdater) { Copy-Item -Force $newUpdater (Join-Path $work 'update-bots.ps1') }

    # 3. One-time backup of whatever bots were there before the first update
    $firstBackup = Join-Path $vscripts 'bots_before_family_updater'
    if ((Test-Path $bots) -and -not (Test-Path $firstBackup)) {
        Copy-Item -Recurse -Force $bots $firstBackup
        Say "Backed up the old bots to $firstBackup"
    }

    # 4. Install: mirror the new bots in, keeping this computer's own coach file
    robocopy $srcBots $bots /MIR /XF coach_dials.lua /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Copy failed (robocopy code $LASTEXITCODE)" }
    Say "Bots updated to version: $ver"
} catch {
    Say "UPDATE FAILED: $($_.Exception.Message) - playing with the bots already installed."
    Start-Sleep 4
}

# 5. Start Dota
if (-not $NoLaunch) { Start-Process 'steam://rungameid/570' }
