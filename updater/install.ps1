# One-time setup on a family computer: installs the updater and a desktop shortcut.
# Run in PowerShell:
#   irm https://raw.githubusercontent.com/remington-lis/dota-family-bots/main/updater/install.ps1 | iex
$ErrorActionPreference = 'Stop'
$work = Join-Path $env:LOCALAPPDATA 'DotaBotsUpdater'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$updater = Join-Path $work 'update-bots.ps1'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/remington-lis/dota-family-bots/main/updater/update-bots.ps1' -OutFile $updater -UseBasicParsing

$desktop = [Environment]::GetFolderPath('Desktop')
$ws = New-Object -ComObject WScript.Shell
$lnk = $ws.CreateShortcut((Join-Path $desktop 'Update bots & play Dota.lnk'))
$lnk.TargetPath = 'powershell.exe'
$lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$updater`""
$lnk.WorkingDirectory = $work
$lnk.IconLocation = 'shell32.dll,238'
$lnk.Save()

Write-Host 'Installed the desktop shortcut. Updating the bots now (Dota will not start this time)...'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $updater -NoLaunch
Write-Host 'Done. From now on, start Dota with the "Update bots & play Dota" shortcut on the desktop.'
