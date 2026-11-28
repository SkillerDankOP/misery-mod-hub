param(
    [Parameter(Mandatory = $true)][string]$Id,
    [string]$Name,
    [string]$Destination,
    [string]$GamePath
)
$ErrorActionPreference = 'Stop'

if ($Id -notmatch '^[A-Za-z][A-Za-z0-9_]{2,40}$') {
    throw 'The id must start with a letter and use 3 to 41 letters, digits or underscores, for example MyStashTools.'
}
if (-not $Name) { $Name = ($Id -creplace '([a-z0-9])([A-Z])', '$1 $2') -replace '_', ' ' }

$template = Join-Path $PSScriptRoot 'HelloHub'
$executable = 'MISERY\Binaries\Win64\MISERY-Win64-Shipping.exe'

function Test-Game([string]$path) {
    return $path -and (Test-Path -LiteralPath (Join-Path $path $executable))
}

function Find-Game {
    if ($GamePath) {
        if (Test-Game $GamePath) { return $GamePath }
        throw "No MISERY install at $GamePath"
    }
    $steam = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (-not $steam) { return $null }
    $libraries = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (-not (Test-Path -LiteralPath $libraries)) { return $null }
    foreach ($match in [regex]::Matches((Get-Content -LiteralPath $libraries -Raw), '"path"\s+"([^"]+)"')) {
        $candidate = Join-Path ($match.Groups[1].Value -replace '\\\\', '\') 'steamapps\common\MISERY'
        if (Test-Game $candidate) { return $candidate }
    }
    return $null
}

if (-not $Destination) {
    $game = Find-Game
    if ($game) {
        $hub = Join-Path $game 'MISERY\Binaries\Win64\ue4ss\Mods\MiseryModHub'
        if (-not (Test-Path -LiteralPath $hub)) { throw "MISERY Mod Hub is not installed in $game. Run Install.cmd from its Workshop folder first." }
        $Destination = Join-Path $hub 'mods'
    } else {
        $Destination = (Get-Location).Path
    }
}

$target = Join-Path $Destination $Id
if (Test-Path -LiteralPath $target) { throw "$target already exists." }
New-Item -ItemType Directory -Force -Path $Destination | Out-Null
Copy-Item -LiteralPath $template -Destination $target -Recurse

$utf8 = New-Object System.Text.UTF8Encoding($false)
foreach ($file in Get-ChildItem -LiteralPath $target -Recurse -File -Filter '*.lua') {
    $text = [IO.File]::ReadAllText($file.FullName, $utf8)
    $text = $text.Replace('"HelloHub"', '"' + $Id + '"').Replace('"Hello Hub"', '"' + $Name.Replace('"', "'") + '"')
    if ($file.Name -eq 'misery-mod.lua') { $text = $text -replace 'version = "[^"]*"', 'version = "0.1.0"' }
    [IO.File]::WriteAllText($file.FullName, $text, $utf8)
}

Write-Host "Created $Name ($Id) in $target"
Write-Host 'Start the game, then check ue4ss\UE4SS.log or Settings > Mods > Mod log for the load line.'
