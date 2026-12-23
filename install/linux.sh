#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
item="$(dirname "$here")"
payload="$here/payload"
executable='MISERY/Binaries/Win64/MISERY-Win64-Shipping.exe'
launch_option='WINEDLLOVERRIDES="dwmapi=n,b" %command%'
uninstall=0
game=''

while [ $# -gt 0 ]; do
    case "$1" in
        --uninstall) uninstall=1 ;;
        --game) game="${2:?--game needs the folder that contains MISERY.exe}"; shift ;;
        *) echo "Unknown option: $1 (use --game FOLDER or --uninstall)" >&2; exit 2 ;;
    esac
    shift
done

is_game() { [ -n "$1" ] && [ -f "$1/$executable" ]; }

find_game() {
    if [ -n "$game" ]; then
        if is_game "$game"; then echo "$game"; return; fi
        echo "No MISERY install at $game" >&2; return 1
    fi
    local candidate root vdf path
    candidate="$(cd "$item/../../../.." 2>/dev/null && pwd)/common/MISERY" || candidate=''
    if is_game "$candidate"; then echo "$candidate"; return; fi
    for root in "$HOME/.steam/steam" "$HOME/.local/share/Steam" "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"; do
        vdf="$root/steamapps/libraryfolders.vdf"
        [ -f "$vdf" ] || continue
        while IFS= read -r path; do
            candidate="$path/steamapps/common/MISERY"
            if is_game "$candidate"; then echo "$candidate"; return; fi
        done < <(sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' "$vdf")
    done
    echo 'MISERY not found. Run again with --game "<folder that contains MISERY.exe>".' >&2
    return 1
}

find_override_ue4ss() {
    local override="$1/override.txt" target
    [ -f "$override" ] || return 0
    target="$(head -n 1 "$override" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    [ -n "$target" ] || return 0
    case "$target" in
        [Zz]:\\*) target="${target:2}" ;;
        [A-Za-z]:*) return 0 ;;
        *) target="$1/$target" ;;
    esac
    target="${target//\\//}"
    if [ -f "$target/UE4SS.dll" ]; then (cd "$target" && pwd); fi
}

ue4ss_major() {
    local log="$1/UE4SS.log"
    [ -f "$log" ] || return 0
    head -n 20 "$log" | sed -n 's/.*UE4SS - v\([0-9]\{1,\}\)\.[0-9]\{1,\}\.[0-9]\{1,\}.*/\1/p' | head -n 1 || true
}

ue4ss_source() {
    if [ -d "$payload/ue4ss" ]; then echo "$payload/ue4ss"; return; fi
    command -v python3 >/dev/null || { echo 'Downloading UE4SS needs python3; install UE4SS 4.0.0 yourself or install python3.' >&2; return 1; }
    python3 - "$payload/ue4ss.json" "${TMPDIR:-/tmp}" <<'PY'
import hashlib, json, re, shutil, sys, urllib.request, zipfile
from pathlib import Path
pin = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
folder = Path(sys.argv[2]) / f"MiseryModHub-ue4ss-{pin['sha256'][:12]}"
archive = folder.with_suffix(".zip")
print(f"Downloading UE4SS from {pin['url']}", file=sys.stderr)
with urllib.request.urlopen(pin["url"]) as response, open(archive, "wb") as out:
    shutil.copyfileobj(response, out)
digest = hashlib.sha256(archive.read_bytes()).hexdigest()
if digest != pin["sha256"]:
    archive.unlink()
    sys.exit(f"UE4SS download does not match its checksum ({digest}); try again later or install UE4SS 4.0.0 yourself")
shutil.rmtree(folder, ignore_errors=True)
with zipfile.ZipFile(archive) as bundle:
    bundle.extractall(folder)
archive.unlink()
ini = folder / "ue4ss" / "UE4SS-settings.ini"
text = ini.read_text(encoding="utf-8")
for name, value in pin.get("settings", {}).items():
    text = re.sub(rf"(?m)^{re.escape(name)}[ \t]*=[^\r\n]*", f"{name} = {value}", text)
ini.write_text(text, encoding="utf-8")
print(folder)
PY
}

payload_files() { (cd "$1" && find . -type f | sed 's|^\./||'); }

remove_empty_parents() {
    local win64="$1" folder relative
    shift
    for relative in "$@"; do
        folder="$(dirname "$win64/$relative")"
        while [ "${#folder}" -gt "${#win64}" ]; do
            echo "$folder"
            folder="$(dirname "$folder")"
        done
    done | sort -u | awk '{ print length, $0 }' | sort -rn | cut -d' ' -f2- | while IFS= read -r folder; do
        rmdir "$folder" 2>/dev/null || true
    done
}

game="$(find_game)"
win64="$game/MISERY/Binaries/Win64"
ue4ss="$win64/ue4ss"
record="$ue4ss/MiseryModHub-installed.txt"
standard_hub="$ue4ss/Mods/MiseryModHub"
side_hub="$win64/UE4SSMods/MiseryModHub"
external="$(find_override_ue4ss "$win64")"
if [ -n "$external" ] && [ ! -f "$ue4ss/UE4SS.dll" ]; then hub="$side_hub"; else hub="$standard_hub"; fi

if [ "$uninstall" = 1 ]; then
    rm -rf "$standard_hub" "$side_hub"
    rmdir "$(dirname "$side_hub")" 2>/dev/null || true
    if [ -f "$record" ]; then
        mapfile -t files < <(tr -d '\r' < "$record" | tr '\\' '/' | sed '/^$/d')
        for relative in "${files[@]}"; do rm -f "$win64/$relative"; done
        rm -f "$record"
        remove_empty_parents "$win64" "${files[@]}"
        echo 'Removed MISERY Mod Hub and the UE4SS files it installed.'
    else
        echo 'Removed MISERY Mod Hub. UE4SS was installed by something else and stays.'
    fi
    echo 'Clear the WINEDLLOVERRIDES launch option in Steam unless another UE4SS mod needs it.'
    exit 0
fi

running="$(ue4ss_major "$ue4ss")"
if [ -f "$ue4ss/UE4SS.dll" ] && [ -n "$running" ] && [ "$running" -lt 4 ]; then
    files_from="$(ue4ss_source)"
    replaced=0
    while IFS= read -r relative; do
        target="$win64/$relative"
        if [ -e "$target" ]; then
            case "$relative" in ue4ss/Mods/*) continue ;; esac
            [ -e "$target.pre4" ] || cp -p "$target" "$target.pre4"
        fi
        mkdir -p "$(dirname "$target")"
        cp -f "$files_from/$relative" "$target"
        replaced=$((replaced + 1))
    done < <(payload_files "$files_from")
    echo "Upgraded UE4SS $running.x to 4.0.0 ($replaced files; replaced files kept as *.pre4, your mods in ue4ss/Mods kept)."
elif [ -f "$ue4ss/UE4SS.dll" ]; then
    if [ -f "$win64/dwmapi.dll" ]; then
        echo 'UE4SS is already installed; keeping it.'
    else
        files_from="$(ue4ss_source)"
        cp -f "$files_from/dwmapi.dll" "$win64/dwmapi.dll"
        echo 'Repaired UE4SS: put back dwmapi.dll, which starts it.'
    fi
elif [ -n "$external" ]; then
    outside="$(ue4ss_major "$external")"
    if [ -n "$outside" ] && [ "$outside" -lt 4 ]; then echo "Warning: UE4SS in $external is older than 4.0.0, which MISERY Mod Hub needs; update it there."; fi
    echo "UE4SS from $external is in use (for example MISERY UE4SS); keeping it and adding the Hub next to it."
else
    files_from="$(ue4ss_source)"
    mkdir -p "$ue4ss"
    while IFS= read -r relative; do
        case "$relative" in ue4ss/Mods/*|ue4ss/UE4SS-settings.ini) if [ -e "$win64/$relative" ]; then continue; fi ;; esac
        printf '%s\r\n' "${relative//\//\\}" >> "$record"
        mkdir -p "$(dirname "$win64/$relative")"
        cp -f "$files_from/$relative" "$win64/$relative"
    done < <(payload_files "$files_from")
    sort -u -o "$record" "$record"
    echo 'Installed UE4SS.'
fi

mkdir -p "$hub/Scripts" "$hub/fonts" "$hub/mods"
cp -f "$payload/bootstrap/main.lua" "$hub/Scripts/main.lua"
printf '\r\n' > "$hub/enabled.txt"
from_workshop=0
case "$item" in */steamapps/workshop/content/*) from_workshop=1 ;; esac
if [ "$from_workshop" = 0 ]; then
    rm -rf "$hub/core"
    mkdir -p "$hub/core"
    for name in misery-mod.lua hub CHANGES.txt; do
        if [ -e "$item/$name" ]; then cp -R "$item/$name" "$hub/core/"; fi
    done
    echo "Hub core copied into $hub/core"
fi
echo "MISERY Mod Hub installed into $hub"
echo "Your own fonts go in $hub/fonts"
if [ "$from_workshop" = 1 ]; then
    echo 'Start the game; subscribed Hub mods load automatically.'
else
    echo "Unzip Hub mods into $hub/mods, one folder per mod, then start the game."
fi
echo
echo 'Proton loads UE4SS only with this launch option. In Steam, open MISERY > Properties > Launch Options and paste:'
echo "  $launch_option"
