#!/usr/bin/env bash
set -euo pipefail

fail() { printf '%s\n' "$*" >&2; exit 1; }
exists() { [[ -e "$1" || -L "$1" ]]; }
file() { [[ -f "$1" && ! -L "$1" ]]; }
directory() { [[ -d "$1" && ! -L "$1" ]]; }
template() { printf '[autoload]\n\nDboOverlay="*res://dbo/loader.gd"\n'; }

find_game() {
    local root library candidate vdf
    for root in "$HOME/.local/share/Steam" "$HOME/.steam/steam" \
        "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam" \
        "$HOME/Library/Application Support/Steam"; do
        vdf="$root/steamapps/libraryfolders.vdf"
        while IFS= read -r library; do
            candidate="$library/steamapps/common/Dungeonbound"
            if [[ -d "$candidate" ]]; then
                (cd -- "$candidate" && pwd -P)
                return
            fi
        done < <(
            printf '%s\n' "$root"
            if [[ -r "$vdf" ]]; then
                awk -F '"' '$2=="path" || ($2~/^[0-9]+$/ && $4!="") {
                    gsub(/\\\\/, "\\", $4); print $4
                }' "$vdf"
            fi
        )
    done
    fail 'Dungeonbound was not found. Pass its game directory as an argument.'
}

download_overlay() {
    local repo=https://github.com/KyleDerZweite/dungeonbound latest version archive digest actual entry
    latest=$(curl -fsSL -o /dev/null -w '%{url_effective}' "$repo/releases/latest") ||
        fail 'Could not download latest release information from GitHub.'
    version=${latest##*/}
    [[ "$latest" == "$repo/releases/tag/$version" && "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
        fail 'No stable overlay release was found.'
    archive="dungeonbound-overlay-$version.zip"
    curl -fsSL -o "$scratch/$archive" "$repo/releases/download/$version/$archive"
    curl -fsSL -o "$scratch/checksum" "$repo/releases/download/$version/$archive.sha256"
    digest=$(cat "$scratch/checksum")
    [[ "$digest" =~ ^([0-9a-f]{64})[[:blank:]][[:blank:]\*](.+)$ &&
        "${digest:66}" == "$archive" ]] || fail 'Invalid overlay checksum file.'
    digest=${BASH_REMATCH[1]}
    if command -v sha256sum >/dev/null; then
        actual=$(sha256sum < "$scratch/$archive")
    else
        actual=$(shasum -a 256 < "$scratch/$archive")
    fi
    [[ "${actual%% *}" == "$digest" ]] || fail 'Overlay checksum mismatch.'

    unzip -tq "$scratch/$archive" >/dev/null || fail 'Invalid overlay ZIP.'
    unzip -Z1 "$scratch/$archive" > "$scratch/entries"
    mkdir "$scratch/payload"
    while IFS= read -r entry; do
        # Stream files into explicit paths. ZIP metadata cannot create links.
        case "$entry" in
            override.cfg) ;;
            */) [[ "$entry" =~ ^dbo/([a-z0-9_-]+/)*$ ]] || fail "Unexpected ZIP entry: $entry"
                continue ;;
            *) [[ "$entry" =~ ^dbo/([a-z0-9_-]+/)*[a-z0-9_-]+\.gd$ ]] ||
                fail "Unexpected ZIP entry: $entry" ;;
        esac
        local target="$scratch/payload/$entry"
        exists "$target" && fail "Duplicate ZIP entry: $entry"
        mkdir -p -- "${target%/*}"
        unzip -p "$scratch/$archive" "$entry" > "$target"
    done < "$scratch/entries"
    file "$scratch/payload/dbo/loader.gd" && cmp -s "$scratch/payload/override.cfg" <(template) ||
        fail 'The overlay ZIP is missing its loader or exact override template.'
    printf '%s\n' "$version" > "$scratch/payload/version"
}

safe_tree() {
    local unsafe
    directory "$1" && unsafe=$(find "$1" ! -type f ! -type d -print) && [[ -z "$unsafe" ]]
}

verify_owned() {
    local version
    directory "$state" && file "$state/version" && file "$state/override.cfg" &&
        safe_tree "$state/dbo" && file "$state/dbo/loader.gd" &&
        [[ -z "$(find "$state" -mindepth 1 -maxdepth 1 ! -name version ! -name override.cfg ! -name dbo ! -name original.cfg -print)" ]] ||
        fail 'The overlay receipt is invalid.'
    version=$(cat "$state/version")
    [[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] &&
        cmp -s "$state/override.cfg" <(template) || fail 'The overlay receipt is invalid.'
    if exists "$state/original.cfg"; then
        file "$state/original.cfg" && cmp -s "$state/original.cfg" <(template) ||
            fail 'The saved override is invalid.'
    fi
    file "$game/override.cfg" && cmp -s "$game/override.cfg" "$state/override.cfg" &&
        safe_tree "$game/dbo" && diff -qr "$game/dbo" "$state/dbo" >/dev/null ||
        fail 'The installed overlay differs from its receipt. No files were changed.'
}

cleanup() {
    local status=$? entry rollback_failed=false
    trap - EXIT
    if [[ -n "$transaction" ]]; then
        if ! file "$transaction/committed" && file "$transaction/incoming"; then
            while IFS= read -r entry; do
                if ! exists "$transaction/new/$entry" && exists "$game/$entry"; then
                    mv -- "$game/$entry" "$transaction/new/$entry" || rollback_failed=true
                fi
            done < "$transaction/incoming"
            for entry in override.cfg dbo "$state_name"; do
                if exists "$transaction/old/$entry" &&
                    { exists "$game/$entry" || ! mv -- "$transaction/old/$entry" "$game/$entry"; }; then
                    rollback_failed=true
                fi
            done
        fi
        if "$rollback_failed"; then
            printf 'Rollback failed. Recovery files are in %s\n' "$transaction" >&2
            status=1
        else
            rm -rf -- "$transaction"
        fi
    fi
    rm -rf -- "$scratch"
    exit "$status"
}

[[ $# -ge 1 && $# -le 2 && ( "$1" == install || "$1" == uninstall ) ]] ||
    fail "Usage: bash $0 install|uninstall [path/to/Dungeonbound]"
action=$1
if [[ $# == 2 ]]; then
    game=$(cd -- "$2" && pwd -P)
else
    game=$(find_game)
fi
state_name=.dungeonbound-overlay-release
state="$game/$state_name"
scratch=$(mktemp -d "${TMPDIR:-/tmp}/dbo-release.XXXXXXXX")
transaction=''
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

if [[ "$action" == install ]]; then
    download_overlay
fi

# A fixed transaction directory excludes another invocation while paths change.
mkdir -- "$game/$state_name.lock" ||
    fail "Could not acquire the overlay transaction directory in $game. See interrupted-install recovery in the user guide."
transaction="$game/$state_name.lock"
printf '%s\n' "$$" > "$transaction/pid"
previous=()
adopt=false
if exists "$state"; then
    verify_owned
    previous=(override.cfg dbo "$state_name")
elif [[ "$action" == uninstall ]]; then
    printf 'No release overlay is installed in %s\n' "$game"
    exit 0
else
    for entry in dbo .dungeonbound-overlay-override.cfg.copy .dungeonbound-overlay-dbo.copy; do
        exists "$game/$entry" && fail "Install path is already occupied: $game/$entry"
    done
    if exists "$game/override.cfg"; then
        file "$game/override.cfg" && cmp -s "$game/override.cfg" <(template) ||
            fail 'The existing override.cfg differs from the overlay template or is unsafe.'
        if [[ ! -t 0 ]] || ! read -r -p 'Adopt the existing overlay override.cfg? Type yes to continue: ' answer ||
            [[ "$answer" != yes ]]; then
            fail 'Override adoption declined.'
        fi
        adopt=true
        previous=(override.cfg)
    fi
fi

mkdir -- "$transaction/old" "$transaction/new"
incoming=()
if [[ "$action" == install ]]; then
    cp -R -- "$scratch/payload" "$transaction/new/$state_name"
    if "$adopt"; then
        cp -p -- "$game/override.cfg" "$transaction/new/$state_name/original.cfg"
    elif exists "$state/original.cfg"; then
        cp -p -- "$state/original.cfg" "$transaction/new/$state_name/original.cfg"
    fi
    cp -p -- "$scratch/payload/override.cfg" "$transaction/new/override.cfg"
    cp -R -- "$scratch/payload/dbo" "$transaction/new/dbo"
    incoming=("$state_name" dbo override.cfg)
elif exists "$state/original.cfg"; then
    cp -p -- "$state/original.cfg" "$transaction/new/override.cfg"
    incoming=(override.cfg)
fi

for entry in ${incoming[@]+"${incoming[@]}"}; do
    printf '%s\n' "$entry"
done > "$transaction/incoming"

for entry in ${previous[@]+"${previous[@]}"}; do
    mv -- "$game/$entry" "$transaction/old/$entry"
done
for entry in ${incoming[@]+"${incoming[@]}"}; do
    ! exists "$game/$entry" || fail "Install path is already occupied: $game/$entry"
    mv -- "$transaction/new/$entry" "$game/$entry"
done
: > "$transaction/committed"

if [[ "$action" == install ]]; then
    printf 'Installed Dungeonbound Overlay %s in %s\n' "$(cat "$state/version")" "$game"
else
    printf 'Uninstalled Dungeonbound Overlay from %s\n' "$game"
fi
