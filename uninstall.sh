#!/usr/bin/env bash
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/install.sh"
find_game "$@"

for entry in "${entries[@]}"; do
    link="$game_dir/$entry"
    if is_overlay_link "$entry" ||
        [[ "$entry" == dbo && -L "$link" && "$(readlink "$link")" == "$project_dir/dbo" ]]; then
        rm -- "$game_dir/$entry"
    fi
done
printf 'Removed Dungeonbound Overlay links from %s\n' "$game_dir"
