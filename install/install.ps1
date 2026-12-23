[CmdletBinding(PositionalBinding = $false)]
param(
    [string]$GamePath,
    [switch]$Uninstall,
    [switch]$Launch,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$Command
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

function Find-OverrideUe4ss([string]$win64) {
    $override = Join-Path $win64 'override.txt'
    if (-not (Test-Path -LiteralPath $override -PathType Leaf)) { return $null }
    $target = "$(Get-Content -LiteralPath $override -TotalCount 1)".Trim()
    if (-not $target) { return $null }
    if (-not [IO.Path]::IsPathRooted($target)) { $target = [IO.Path]::GetFullPath((Join-Path $win64 $target)) }
    if (Test-Path -LiteralPath (Join-Path $target 'UE4SS.dll')) { return $target }
    return $null
}

function Get-Ue4ssVersion([string]$folder) {
    $log = Join-Path $folder 'UE4SS.log'
    if (-not (Test-Path -LiteralPath $log -PathType Leaf)) { return $null }
    foreach ($line in (Get-Content -LiteralPath $log -TotalCount 20)) {
        if ($line -match 'UE4SS - v(\d+)\.(\d+)\.(\d+)') { return [version]"$($Matches[1]).$($Matches[2]).$($Matches[3])" }
    }
    return $null
}

function Get-Ue4ssSource {
    $bundled = Join-Path $payload 'ue4ss'
    if (Test-Path -LiteralPath $bundled) { return $bundled }
    $pin = Get-Content -LiteralPath (Join-Path $payload 'ue4ss.json') -Raw | ConvertFrom-Json
    $folder = Join-Path $env:TEMP "MiseryModHub-ue4ss-$($pin.sha256.Substring(0, 12))"
    $archive = "$folder.zip"
    Write-Host "Downloading UE4SS from $($pin.url)"
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    (New-Object Net.WebClient).DownloadFile($pin.url, $archive)
    $stream = [IO.File]::OpenRead($archive)
    try { $digest = -join ([Security.Cryptography.SHA256]::Create().ComputeHash($stream) | ForEach-Object { $_.ToString('x2') }) } finally { $stream.Dispose() }
    if ($digest -ne $pin.sha256) {
        Remove-Item -LiteralPath $archive -Force
        throw "UE4SS download does not match its checksum ($digest); try again later or install UE4SS 4.0.0 yourself"
    }
    if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($archive, $folder)
    Remove-Item -LiteralPath $archive -Force
    $ini = Join-Path $folder 'ue4ss\UE4SS-settings.ini'
    $text = [IO.File]::ReadAllText($ini)
    foreach ($setting in $pin.settings.PSObject.Properties) {
        $text = [regex]::Replace($text, "(?m)^$([regex]::Escape($setting.Name))[ \t]*=[^\r\n]*", "$($setting.Name) = $($setting.Value)")
    }
    [IO.File]::WriteAllText($ini, $text)
    return $folder
}

function Test-Ue4ssLoader([string]$win64) {
    foreach ($file in Get-ChildItem -LiteralPath $win64 -Filter '*.dll' -File | Where-Object { $_.Length -lt 2MB }) {
        try { $bytes = [IO.File]::ReadAllBytes($file.FullName) } catch { continue }
        if ([Text.Encoding]::Unicode.GetString($bytes).Contains('UE4SS.dll') -or [Text.Encoding]::ASCII.GetString($bytes).Contains('UE4SS.dll')) { return $true }
    }
    return $false
}

function Invoke-Install {
    $game = Find-Game
    $win64 = Join-Path $game 'MISERY\Binaries\Win64'
    $ue4ss = Join-Path $win64 'ue4ss'
    $record = Join-Path $ue4ss 'MiseryModHub-installed.txt'
    $standardHub = Join-Path $ue4ss 'Mods\MiseryModHub'
    $sideHub = Join-Path $win64 'UE4SSMods\MiseryModHub'
    $external = Find-OverrideUe4ss $win64
    $hub = if ($external -and -not (Test-Path -LiteralPath (Join-Path $ue4ss 'UE4SS.dll'))) { $sideHub } else { $standardHub }

    if ($Uninstall) {
        foreach ($folder in @($standardHub, $sideHub)) {
            if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
        }
        $sideRoot = Split-Path -Parent $sideHub
        if ((Test-Path -LiteralPath $sideRoot) -and -not (Get-ChildItem -LiteralPath $sideRoot -Force)) { Remove-Item -LiteralPath $sideRoot -Force }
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
        return
    }

    $loader = Join-Path $win64 'dwmapi.dll'
    $blocked = "UE4SS files were removed right after they were copied, usually by an antivirus. Add an exception for $win64 and run Install.cmd again."
    $running = Get-Ue4ssVersion $ue4ss
    if ((Test-Path -LiteralPath (Join-Path $ue4ss 'UE4SS.dll')) -and $running -and $running.Major -lt 4) {
        $source = Get-Ue4ssSource
        $replaced = 0
        foreach ($file in Get-ChildItem -LiteralPath $source -Recurse -File) {
            $relative = $file.FullName.Substring($source.Length + 1)
            $target = Join-Path $win64 $relative
            $exists = Test-Path -LiteralPath $target
            if ($exists -and $relative -like 'ue4ss\Mods\*') { continue }
            if ($exists -and -not (Test-Path -LiteralPath "$target.pre4")) { Copy-Item -LiteralPath $target -Destination "$target.pre4" }
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
            Copy-Item -LiteralPath $file.FullName -Destination $target -Force
            $replaced += 1
        }
        Write-Host "Upgraded UE4SS $running to 4.0.0 ($replaced files; replaced files kept as *.pre4, your mods in ue4ss\Mods kept)."
    } elseif (Test-Path -LiteralPath (Join-Path $ue4ss 'UE4SS.dll')) {
        if (Test-Ue4ssLoader $win64) {
            Write-Host 'UE4SS is already installed; keeping it.'
        } else {
            Copy-Item -LiteralPath (Join-Path (Get-Ue4ssSource) 'dwmapi.dll') -Destination $loader -Force
            if (-not (Test-Path -LiteralPath $loader)) { throw $blocked }
            Write-Host "Repaired UE4SS: put back dwmapi.dll, which starts it. If it goes missing again, add an antivirus exception for $win64."
        }
    } elseif ($external) {
        if (-not (Test-Ue4ssLoader $win64)) { Write-Host "Warning: dwmapi.dll, which starts UE4SS, is missing from $win64. Run the installer of the mod that UE4SS came with again." }
        $outside = Get-Ue4ssVersion $external
        if ($outside -and $outside.Major -lt 4) { Write-Host "Warning: UE4SS $outside in $external is older than 4.0.0, which MISERY Mod Hub needs; update it there." }
        Write-Host "UE4SS from $external is in use (for example MISERY UE4SS); keeping it and adding the Hub next to it."
    } else {
        $source = Get-Ue4ssSource
        New-Item -ItemType Directory -Force -Path $ue4ss | Out-Null
        foreach ($file in Get-ChildItem -LiteralPath $source -Recurse -File) {
            $relative = $file.FullName.Substring($source.Length + 1)
            $target = Join-Path $win64 $relative
            if (($relative -like 'ue4ss\Mods\*' -or $relative -eq 'ue4ss\UE4SS-settings.ini') -and (Test-Path -LiteralPath $target)) { continue }
            Add-Content -LiteralPath $record -Value $relative
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
            Copy-Item -LiteralPath $file.FullName -Destination $target -Force
        }
        $copied = @(Get-Content -LiteralPath $record | Select-Object -Unique)
        Set-Content -LiteralPath $record -Value $copied
        if (-not (Test-Path -LiteralPath $loader) -or -not (Test-Path -LiteralPath (Join-Path $ue4ss 'UE4SS.dll'))) { throw $blocked }
        Write-Host "Installed UE4SS ($($copied.Count) files)."
    }

    New-Item -ItemType Directory -Force -Path (Join-Path $hub 'Scripts') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $hub 'fonts') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $hub 'mods') | Out-Null
    Copy-Item -LiteralPath (Join-Path $payload 'bootstrap\main.lua') -Destination (Join-Path $hub 'Scripts\main.lua') -Force
    Set-Content -LiteralPath (Join-Path $hub 'enabled.txt') -Value ''
    $fromWorkshop = $item -match '\\steamapps\\workshop\\content\\'
    if (-not $fromWorkshop) {
        $core = Join-Path $hub 'core'
        if (Test-Path -LiteralPath $core) { Remove-Item -LiteralPath $core -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $core | Out-Null
        foreach ($name in @('misery-mod.lua', 'hub', 'CHANGES.txt')) {
            $source = Join-Path $item $name
            if (Test-Path -LiteralPath $source) { Copy-Item -LiteralPath $source -Destination $core -Recurse -Force }
        }
        Write-Host "Hub core copied into $core"
    }
    Write-Host "MISERY Mod Hub installed into $hub"
    Write-Host "Your own fonts go in $(Join-Path $hub 'fonts')"
    if ($fromWorkshop) {
        Write-Host 'Start the game; subscribed Hub mods load automatically.'
        if (-not $Launch) {
            Write-Host 'Optional: to repair the Hub on every start, paste this line into MISERY > Properties > Launch Options in Steam:'
            Write-Host "`"$(Join-Path $item 'Launch.cmd')`" %command%"
        }
    } else {
        Write-Host "Unzip Hub mods into $(Join-Path $hub 'mods'), one folder per mod, then start the game."
    }
}

function Get-QuotedArguments([string[]]$arguments) {
    return ($arguments | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
}

if (-not $Launch) {
    Invoke-Install
    exit 0
}

$log = Join-Path $env:LOCALAPPDATA 'MISERY\Saved\MiseryMods.hub.install.log'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $log) | Out-Null
if (-not $GamePath -and $Command) {
    $folder = Split-Path -Parent $Command[0]
    while ($folder -and -not (Test-Game $folder)) { $folder = Split-Path -Parent $folder }
    if ($folder) { $GamePath = $folder }
}
try {
    Invoke-Install *>&1 | ForEach-Object { "$_" } | Set-Content -LiteralPath $log -Encoding UTF8
} catch {
    Add-Content -LiteralPath $log -Value "Install step failed: $_" -Encoding UTF8
}
if (-not $Command) { exit 0 }
$start = @{ FilePath = $Command[0]; PassThru = $true; Wait = $true }
if ($Command.Count -gt 1) { $start.ArgumentList = Get-QuotedArguments $Command[1..($Command.Count - 1)] }
$process = Start-Process @start
exit $process.ExitCode
