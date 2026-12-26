# Publish the bots from this laptop (the master copy) to GitHub so every family computer
# picks them up on its next "Update bots & play Dota". Run after any bot change.
param([string]$Message = 'Update bots', [switch]$NoPush) # -NoPush: commit here only, so the package can be checked first
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$liveBots = 'C:\Program Files (x86)\Steam\steamapps\common\dota 2 beta\game\dota\scripts\vscripts\bots'
$coachSrc = Join-Path (Split-Path -Parent $here) 'coach'

# bots: exactly what is installed here, minus backups and this laptop's live coach file
robocopy $liveBots (Join-Path $here 'bots') /MIR /XF coach_dials.lua test_mode.lua diag_mode.lua *.bak* *.tmp *.before* /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "bots copy failed ($LASTEXITCODE)" }

# coach programs (optional on other computers): code only, no logs or this laptop's settings
$coachDst = Join-Path $here 'coach'
New-Item -ItemType Directory -Force $coachDst | Out-Null
foreach ($f in 'coach.py', 'coach_rules.py', 'call.py', 'inject.lua') { Copy-Item -Force (Join-Path $coachSrc $f) $coachDst }
$d = Get-Content (Join-Path $coachSrc 'dials.json') -Raw | ConvertFrom-Json
$d | Add-Member -Force -NotePropertyName positions -NotePropertyValue @{ radiant = @{}; dire = @{} }
foreach ($n in @($d.PSObject.Properties.Name | Where-Object { $_ -like '_note*' })) { $d.PSObject.Properties.Remove($n) } # this laptop's own notes
foreach ($t in 'radiant', 'dire') { if ($d.$t -and $d.$t.team) { $d.$t.team.PSObject.Properties.Remove('call') } }
[IO.File]::WriteAllText((Join-Path $coachDst 'dials.json'), ($d | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding $false))

Set-Content -Encoding ascii (Join-Path $here 'VERSION.txt') (Get-Date -Format 'yyyy-MM-dd HH:mm')
Set-Location $here
git add -A
git commit -q -m $Message -m 'Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>'
if ($NoPush) { Write-Host 'Prepared, NOT pushed'; exit 0 }
git push -q origin main
Write-Host "Published $(Get-Content VERSION.txt)"

