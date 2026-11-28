param(
    [string]$GamePath,
    [switch]$Uninstall
)
$ErrorActionPreference = 'Stop'

$item = Split-Path -Parent $PSScriptRoot
$payload = Join-Path $PSScriptRoot 'payload'
$executable = 'MISERY\Binaries\Win64\MISERY-Win64-Shipping.exe'

function Test-Game([string]$path) {
    return $path -and (Test-Path -LiteralPath (Join-Path $path $executable))
}

function Find-Game {
    if ($GamePath) {
        if (Test-Game $GamePath) { return $GamePath }
        throw "No MISERY install at $GamePath"
    }
    $steamapps = [IO.Path]::GetFullPath((Join-Path $item '..\..\..\..'))
    $sibling = Join-Path $steamapps 'common\MISERY'
    if (Test-Game $sibling) { return $sibling }
    $steam = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if ($steam) {
        $libraries = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $libraries) {
            foreach ($match in [regex]::Matches((Get-Content -LiteralPath $libraries -Raw), '"path"\s+"([^"]+)"')) {
                $candidate = Join-Path ($match.Groups[1].Value -replace '\\\\', '\') 'steamapps\common\MISERY'
                if (Test-Game $candidate) { return $candidate }
            }
        }
    }
    throw 'MISERY not found. Run again with -GamePath "<folder that contains MISERY.exe>".'
}

$game = Find-Game
$win64 = Join-Path $game 'MISERY\Binaries\Win64'
$ue4ss = Join-Path $win64 'ue4ss'
$hub = Join-Path $ue4ss 'Mods\MiseryModHub'
$record = Join-Path $ue4ss 'MiseryModHub-installed.txt'

if ($Uninstall) {
    if (Test-Path -LiteralPath $hub) { Remove-Item -LiteralPath $hub -Recurse -Force }
    if (Test-Path -LiteralPath $record) {
        $files = Get-Content -LiteralPath $record
        foreach ($relative in $files) {
            $path = Join-Path $win64 $relative
            if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path -Force }
        }
        Remove-Item -LiteralPath $record -Force
        $folders = @()
        foreach ($relative in $files) {
            $folder = Split-Path -Parent (Join-Path $win64 $relative)
            while ($folder.Length -gt $win64.Length) {
                $folders += $folder
                $folder = Split-Path -Parent $folder
            }
        }
        foreach ($folder in ($folders | Select-Object -Unique | Sort-Object -Property Length -Descending)) {
            if ((Test-Path -LiteralPath $folder) -and -not (Get-ChildItem -LiteralPath $folder -Force)) { Remove-Item -LiteralPath $folder -Force }
        }
        Write-Host 'Removed MISERY Mod Hub and the UE4SS files it installed.'
    } else {
        Write-Host 'Removed MISERY Mod Hub. UE4SS was installed by something else and stays.'
    }
    exit 0
}

if (Test-Path -LiteralPath (Join-Path $ue4ss 'UE4SS.dll')) {
    Write-Host 'UE4SS is already installed; keeping it.'
} else {
    $source = Join-Path $payload 'ue4ss'
    $copied = @()
    foreach ($file in Get-ChildItem -LiteralPath $source -Recurse -File) {
        $relative = $file.FullName.Substring($source.Length + 1)
        $target = Join-Path $win64 $relative
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
        Copy-Item -LiteralPath $file.FullName -Destination $target -Force
        $copied += $relative
    }
    Set-Content -LiteralPath $record -Value $copied
    Write-Host "Installed UE4SS ($($copied.Count) files)."
}

New-Item -ItemType Directory -Force -Path (Join-Path $hub 'Scripts') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $hub 'fonts') | Out-Null
Copy-Item -LiteralPath (Join-Path $payload 'bootstrap\main.lua') -Destination (Join-Path $hub 'Scripts\main.lua') -Force
Set-Content -LiteralPath (Join-Path $hub 'enabled.txt') -Value ''
Write-Host "MISERY Mod Hub installed into $win64"
Write-Host 'Start the game; subscribed Hub mods load automatically.'
