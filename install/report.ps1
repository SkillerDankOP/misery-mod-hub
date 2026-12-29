[CmdletBinding(PositionalBinding = $false)]
param(
    [string]$GamePath,
    [string]$Upload,
    [string]$Result,
    [string]$Copy
)
$ErrorActionPreference = 'Stop'

$item = Split-Path -Parent $PSScriptRoot
$executable = 'MISERY\Binaries\Win64\MISERY-Win64-Shipping.exe'
$saved = Join-Path $env:LOCALAPPDATA 'MISERY\Saved'
$pasteUrl = 'https://dpaste.com/api/v2/'
$pasteDays = 90
$logBudget = 60000
$startBudget = 6000
$crashCount = 3
$crashFrames = 45

function Test-Game([string]$path) {
    return $path -and (Test-Path -LiteralPath (Join-Path $path $executable))
}

function Get-SteamFolder {
    $steam = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if ($steam) { return [IO.Path]::GetFullPath($steam) }
    return $null
}

function Find-Game {
    if (Test-Game $GamePath) { return $GamePath }
    $sibling = [IO.Path]::GetFullPath((Join-Path $item '..\..\..\..\common\MISERY'))
    if (Test-Game $sibling) { return $sibling }
    $steam = Get-SteamFolder
    if (-not $steam) { return $null }
    $libraries = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (-not (Test-Path -LiteralPath $libraries)) { return $null }
    foreach ($match in [regex]::Matches((Get-Content -LiteralPath $libraries -Raw), '"path"\s+"([^"]+)"')) {
        $candidate = Join-Path ($match.Groups[1].Value -replace '\\\\', '\') 'steamapps\common\MISERY'
        if (Test-Game $candidate) { return $candidate }
    }
    return $null
}

function Find-OverrideUe4ss([string]$win64) {
    $override = Join-Path $win64 'override.txt'
    if (-not (Test-Path -LiteralPath $override -PathType Leaf)) { return $null }
    $target = "$(Get-Content -LiteralPath $override -TotalCount 1)".Trim()
    if (-not $target) { return $null }
    if (-not [IO.Path]::IsPathRooted($target)) { $target = [IO.Path]::GetFullPath((Join-Path $win64 $target)) }
    return $target
}

function Read-Shared([string]$path) {
    $stream = [IO.File]::Open($path, 'Open', 'Read', 'ReadWrite, Delete')
    try {
        $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8, $true)
        return $reader.ReadToEnd()
    } finally {
        $stream.Dispose()
    }
}

function Get-Tail([string]$text) {
    if ($text.Length -le $logBudget) { return $text }
    $start = $text.Length - $logBudget
    $cut = $text.IndexOf("`n", $start)
    if ($cut -ge 0) { $start = $cut + 1 }
    $kept = @($text.Substring(0, $start) -split "`r?`n" | Where-Object { $_ -match '\[MiseryModHub\]|\] UE4SS - v' }) -join "`n"
    if ($kept.Length -gt $startBudget) { $kept = $kept.Substring(0, $startBudget) }
    if ($kept) { $kept += "`n" }
    return $kept + "(other earlier lines cut)`n" + $text.Substring($start)
}

function Test-NonAscii([string]$text) {
    if (-not $text) { return 'unknown' }
    if ($text -match '[^\x00-\x7F]') { return 'yes' }
    return 'no'
}

function Hide-Personal([string]$text) {
    $userFolder = [Environment]::GetFolderPath('UserProfile')
    if ($userFolder) {
        foreach ($form in @($userFolder, $userFolder.Replace('\', '/'))) {
            $text = [regex]::Replace($text, [regex]::Escape($form), '%USERPROFILE%', 'IgnoreCase')
        }
    }
    $text = [regex]::Replace($text, '(?i)([a-z]:[\\/]users[\\/])(?!public[\\/"]|default[\\/"]|all users[\\/"])[^\\/\r\n"]+', '${1}<user>')
    $name = $env:USERNAME
    if ($name -and $name.Length -ge 3) {
        $text = [regex]::Replace($text, '(?<![\p{L}\p{N}])' + [regex]::Escape($name) + '(?![\p{L}\p{N}])', '<user>', 'IgnoreCase')
    }
    return $text
}

function Get-WindowsVersion {
    $parts = @()
    try { $parts += (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).Caption } catch { $parts += [Environment]::OSVersion.VersionString }
    $current = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    if ($current) {
        if ($current.DisplayVersion) { $parts += $current.DisplayVersion }
        $parts += "build $($current.CurrentBuild).$($current.UBR)"
    }
    $parts += $(if ([Environment]::Is64BitOperatingSystem) { '64-bit' } else { '32-bit' })
    return $parts -join ', '
}

function Get-HubVersion {
    $manifest = Join-Path $item 'misery-mod.lua'
    if (-not (Test-Path -LiteralPath $manifest)) { $manifest = Join-Path $item 'core\misery-mod.lua' }
    if (-not (Test-Path -LiteralPath $manifest)) { return 'unknown (no misery-mod.lua next to Report.cmd)' }
    $match = [regex]::Match((Get-Content -LiteralPath $manifest -Raw), 'version\s*=\s*"([^"]+)"')
    if ($match.Success) { return $match.Groups[1].Value }
    return 'unknown'
}

function Get-LogFolders([string]$game) {
    $folders = @()
    $contents = @(Split-Path -Parent $item)
    if ($game) {
        $win64 = Join-Path $game 'MISERY\Binaries\Win64'
        $folders += (Join-Path $win64 'ue4ss'), $win64, (Join-Path $win64 'UE4SSMods')
        $override = Find-OverrideUe4ss $win64
        if ($override) { $folders += $override }
        $contents += [IO.Path]::GetFullPath((Join-Path $game '..\..\workshop\content\2119830'))
    }
    foreach ($content in ($contents | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $content -PathType Container)) { continue }
        foreach ($entry in Get-ChildItem -LiteralPath $content -Directory -ErrorAction SilentlyContinue) {
            $folders += $entry.FullName, (Join-Path $entry.FullName 'ue4ss')
        }
    }
    return $folders
}

function Get-Ue4ssLogs([string]$game) {
    $seen = @{}
    $logs = @()
    foreach ($folder in Get-LogFolders $game) {
        $path = Join-Path $folder 'UE4SS.log'
        $key = $path.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        if (Test-Path -LiteralPath $path -PathType Leaf) { $logs += $path }
    }
    return $logs
}

function Add-Section([Text.StringBuilder]$builder, [string]$title, [string]$path) {
    [void]$builder.AppendLine('')
    [void]$builder.AppendLine("===== $title =====")
    if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) {
        [void]$builder.AppendLine("not found: $path")
        return
    }
    $file = Get-Item -LiteralPath $path
    [void]$builder.AppendLine("$path, $($file.Length) bytes, changed $($file.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))")
    try { [void]$builder.AppendLine((Get-Tail (Read-Shared $path))) } catch { [void]$builder.AppendLine("cannot read: $($_.Exception.Message)") }
}

function Get-CrashField([string]$text, [string]$name) {
    return [Net.WebUtility]::HtmlDecode([regex]::Match($text, "(?s)<$name>(.*?)</$name>").Groups[1].Value).Trim()
}

function Add-Crashes([Text.StringBuilder]$builder) {
    [void]$builder.AppendLine('')
    [void]$builder.AppendLine('===== Game crashes, newest first =====')
    $folder = Join-Path $saved 'Crashes'
    $files = @()
    if (Test-Path -LiteralPath $folder -PathType Container) {
        $files = @(Get-ChildItem -LiteralPath $folder -Recurse -Filter 'CrashContext.runtime-xml' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    }
    if ($files.Count -eq 0) {
        [void]$builder.AppendLine("no crash files in $folder")
        return
    }
    foreach ($file in ($files | Select-Object -First $crashCount)) {
        try {
            $text = Read-Shared $file.FullName
            $when = $file.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
            [void]$builder.AppendLine("$when, $(Get-CrashField $text 'SecondsSinceStart') seconds after the game started, out of memory: $(Get-CrashField $text 'MemoryStats\.bIsOOM')")
            [void]$builder.AppendLine((Get-CrashField $text 'ErrorMessage'))
            $frames = @((Get-CrashField $text 'PCallStack') -split "`r?`n" | Where-Object { $_.Trim() })
            foreach ($frame in ($frames | Select-Object -First $crashFrames)) {
                [void]$builder.AppendLine('  ' + ($frame.Trim() -replace '^(.+?)\s+0x[0-9a-fA-F]+\s+\+\s+([0-9a-fA-F]+)$', '$1+$2'))
            }
        } catch {
            [void]$builder.AppendLine("cannot read: $($_.Exception.Message)")
        }
        [void]$builder.AppendLine('')
    }
    [void]$builder.AppendLine("crash files in total: $($files.Count)")
}

function New-Report {
    $game = Find-Game
    $steam = Get-SteamFolder
    $userFolder = [Environment]::GetFolderPath('UserProfile')
    $builder = New-Object Text.StringBuilder
    [void]$builder.AppendLine("MISERY Mod Hub report, $((Get-Date).ToString('yyyy-MM-dd HH:mm'))")
    [void]$builder.AppendLine("Hub version: $(Get-HubVersion)")
    [void]$builder.AppendLine("Hub Workshop folder: $item")
    [void]$builder.AppendLine("Windows: $(Get-WindowsVersion)")
    [void]$builder.AppendLine("PowerShell: $($PSVersionTable.PSVersion)")
    [void]$builder.AppendLine("Steam: $steam")
    if ($game) {
        $win64 = Join-Path $game 'MISERY\Binaries\Win64'
        $library = [IO.Path]::GetFullPath((Join-Path $game '..\..\..'))
        [void]$builder.AppendLine("Game folder: $game")
        [void]$builder.AppendLine("Steam library: $library")
        $override = Find-OverrideUe4ss $win64
        $own = Test-Path -LiteralPath (Join-Path $win64 'ue4ss\UE4SS.dll')
        $ue4ss = if ($own) { Join-Path $win64 'ue4ss' } elseif ($override) { "$override (override.txt, e.g. MISERY UE4SS)" } else { 'not installed' }
        [void]$builder.AppendLine("UE4SS: $ue4ss")
        if ($override -and -not (Test-Path -LiteralPath (Join-Path $override 'UE4SS.dll'))) { [void]$builder.AppendLine("override.txt points at a folder without UE4SS.dll: $override") }
        [void]$builder.AppendLine("UE4SS loader dwmapi.dll: $(if (Test-Path -LiteralPath (Join-Path $win64 'dwmapi.dll')) { 'present' } else { 'missing' })")
        foreach ($hub in @((Join-Path $win64 'ue4ss\Mods\MiseryModHub'), (Join-Path $win64 'UE4SSMods\MiseryModHub'))) {
            if (Test-Path -LiteralPath $hub) {
                $enabled = Test-Path -LiteralPath (Join-Path $hub 'enabled.txt')
                $script = Test-Path -LiteralPath (Join-Path $hub 'Scripts\main.lua')
                [void]$builder.AppendLine("Hub installed at $hub (enabled.txt $(if ($enabled) { 'yes' } else { 'no' }), Scripts\main.lua $(if ($script) { 'yes' } else { 'no' }))")
            }
        }
    } else {
        $library = $null
        [void]$builder.AppendLine('Game folder: not found')
    }
    [void]$builder.AppendLine("Non-ASCII letters: game folder $(Test-NonAscii $game), Steam library $(Test-NonAscii $library), Windows user folder $(Test-NonAscii $userFolder), Hub Workshop folder $(Test-NonAscii $item)")
    Add-Section $builder 'Install log' (Join-Path $saved 'MiseryMods.hub.install.log')
    Add-Section $builder 'Last in-game Hub report' (Join-Path $saved 'MiseryMods.hub.diagnostics.txt')
    Add-Crashes $builder
    $logs = @(Get-Ue4ssLogs $game)
    if ($logs.Count -eq 0) {
        [void]$builder.AppendLine('')
        [void]$builder.AppendLine('===== UE4SS.log =====')
        [void]$builder.AppendLine('no UE4SS.log found in the game folder or Workshop items')
    }
    foreach ($log in $logs) { Add-Section $builder 'UE4SS.log' $log }
    return Hide-Personal $builder.ToString()
}

function Write-Text([string]$path, [string]$text, [bool]$mark) {
    $temporary = "$path.tmp"
    [IO.File]::WriteAllText($temporary, $text, (New-Object Text.UTF8Encoding($mark)))
    Move-Item -LiteralPath $temporary -Destination $path -Force
}

function Send-Report([string]$text) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $body = 'content=' + [Net.WebUtility]::UrlEncode($text) + "&expiry_days=$pasteDays&title=" + [Net.WebUtility]::UrlEncode('MISERY Mod Hub report')
    $response = Invoke-WebRequest -UseBasicParsing -Method Post -Uri $pasteUrl -UserAgent 'MiseryModHub-report' -ContentType 'application/x-www-form-urlencoded' -Body $body -TimeoutSec 60
    $content = $response.Content
    if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
    $link = "$content".Trim()
    if ($link -notmatch '^https://dpaste\.com/\w+$') { throw "unexpected answer from dpaste.com: $link" }
    return $link
}

function Get-UploadProblem($failure) {
    $answer = "$($failure.ErrorDetails.Message)" -replace '<[^>]+>', ' ' -replace '\b\d{1,3}(\.\d{1,3}){3}\b', '<ip>' -replace '\s+', ' '
    if ($answer -match 'IP address.*blocked') { return 'dpaste.com blocks your internet address, which often happens with a VPN. Turn the VPN off and try again.' }
    $answer = $answer.Trim()
    if ($answer.Length -gt 300) { $answer = $answer.Substring(0, 300) }
    if ($answer) { return "$($failure.Exception.Message) dpaste.com says: $answer" }
    return $failure.Exception.Message
}

if ($Copy) {
    Set-Clipboard -Value ([IO.File]::ReadAllText($Copy))
    exit 0
}

if ($Upload) {
    try {
        $line = Send-Report (Hide-Personal ([IO.File]::ReadAllText($Upload)))
    } catch {
        $line = "error: $(Get-UploadProblem $_)" -replace '\s+', ' '
    }
    if ($Result) { Write-Text $Result $line $false } else { Write-Output $line }
    exit 0
}

$text = New-Report
$target = Join-Path ([Environment]::GetFolderPath('Desktop')) 'MISERY Mod Hub report.txt'
try {
    Write-Text $target $text $true
} catch {
    New-Item -ItemType Directory -Force -Path $saved | Out-Null
    $target = Join-Path $saved 'MiseryMods.hub.report.txt'
    Write-Text $target $text $true
}
Write-Host "Report saved to $target"
Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $target + '"')
Write-Host ''
Write-Host 'You can upload the report to dpaste.com and get a link to paste into a Workshop comment or GitHub issue.'
Write-Host "Anyone with the link can read it, and dpaste.com deletes it after $pasteDays days. Your Windows user name and user folder are already hidden."
$answer = "$(Read-Host 'Upload the report? [y/N]')".Trim().ToLowerInvariant()
if (@('y', 'yes', [string][char]0x434, [string][char]0x434 + [char]0x430, [string][char]0x43D) -contains $answer) {
    try {
        $link = Send-Report $text
        try { Set-Clipboard -Value $link; $copied = ' (copied to the clipboard)' } catch { $copied = '' }
        Write-Host "Uploaded${copied}: $link"
    } catch {
        Write-Host "Upload failed: $(Get-UploadProblem $_)"
        Write-Host "Or copy the whole text from Notepad to pastebin.com and post that link. The file is $target"
    }
} else {
    Write-Host "Not uploaded. Attach the file to your report: $target"
}
