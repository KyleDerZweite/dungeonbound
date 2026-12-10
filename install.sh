#!/usr/bin/env bash
set -euo pipefail

project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
steam_app=com.valvesoftware.Steam
flatpak_root="$HOME/.var/app/$steam_app/.local/share/Steam"
entries=(override.cfg dbo)

steam_libraries() {
    local root=$1 vdf="$1/steamapps/libraryfolders.vdf"
    printf '%s\n' "$root"
    if [[ -r "$vdf" ]]; then
        awk -F '"' '$2 == "path" || ($2 ~ /^[0-9]+$/ && $4 != "") {
            gsub(/\\\\/, "\\", $4)
            print $4
        }' "$vdf"
    fi
}

find_game() {
    local requested='' root library candidate
    if (( $# > 1 )); then
        printf 'Usage: %s [path/to/Dungeonbound]\n' "$0" >&2
        return 1
    fi
    if (( $# == 1 )); then
        if ! requested=$(cd -- "$1" && pwd -P); then
            return 1
        fi
    fi

    game_dir=$requested
    flatpak_steam=false
    for root in "$HOME/.local/share/Steam" "$HOME/.steam/steam" \
        "$flatpak_root" "$HOME/Library/Application Support/Steam"; do
        while IFS= read -r library; do
            candidate="$library/steamapps/common/Dungeonbound"
            [[ -d "$candidate" ]] || continue
            candidate=$(cd -- "$candidate" && pwd -P)
            [[ -z "$requested" || "$requested" == "$candidate" ]] || continue
            game_dir=$candidate
            if [[ "$root" == "$flatpak_root" ]]; then
                flatpak_steam=true
            fi
            return 0
        done < <(steam_libraries "$root")
    done

    if [[ -n "$requested" ]]; then
        if [[ "$requested" == "$flatpak_root/"* ]]; then
            flatpak_steam=true
        fi
        return 0
    fi
    printf 'Dungeonbound was not found. Pass its game directory as an argument.\n' >&2
    return 1
}

overlay_source() {
    if [[ "$1" == dbo ]]; then
        printf '%s/src\n' "$project_dir"
    else
        printf '%s/%s\n' "$project_dir" "$1"
    fi
}

is_overlay_link() {
    local entry=$1 link="$game_dir/$1"
    [[ -L "$link" && "$(readlink "$link")" == "$(overlay_source "$entry")" ]]
}

install_overlay() {
    find_game "$@"
    local entry link source
    for entry in "${entries[@]}"; do
        link="$game_dir/$entry"
        source=$(overlay_source "$entry")
        if [[ ! -e "$source" ]]; then
            printf 'Missing overlay source: %s\n' "$source" >&2
            return 1
        fi
        if ! is_overlay_link "$entry" && [[ -e "$link" || -L "$link" ]]; then
            printf 'Install path is already occupied: %s\n' "$link" >&2
            return 1
        fi
    done

    if "$flatpak_steam"; then
        flatpak override --user --filesystem="$project_dir:ro" "$steam_app"
    fi

    # BSD ln has no -T. In both cases, keep ln from following directory symlinks.
    local -a ln_options=(-sT)
    if [[ "$(uname -s)" == Darwin ]]; then
        ln_options=(-sh)
    fi
    local -a created=()
    local installed
    for entry in "${entries[@]}"; do
        if is_overlay_link "$entry"; then
            continue
        fi
        if ! ln "${ln_options[@]}" "$(overlay_source "$entry")" "$game_dir/$entry"; then
            for installed in ${created[@]+"${created[@]}"}; do
                if is_overlay_link "$installed"; then
                    rm -- "$game_dir/$installed"
                fi
            done
            return 1
        fi
        created+=("$entry")
    done
    printf 'Installed Dungeonbound Overlay in %s\n' "$game_dir"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    install_overlay "$@"
fi
