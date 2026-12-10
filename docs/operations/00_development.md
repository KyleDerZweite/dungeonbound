# Development

Install the overlay from the checkout you intend to test using the
[installation guide](../user/00_overlay_and_planner.md#install-the-overlay).
The overlay runs inside the Steam game's Godot process. For runtime changes,
verify the affected screen in the game and check the Godot log for script
errors. Press F5 to reload overlay scripts. Restart the game after changing
the loader. If the Windows installer used copies, uninstall and reinstall
after changing any overlay file.

## Build Planner

From the repository root, serve the site with Python 3.

```sh
python3 -m http.server --bind 127.0.0.1 --directory apps 8000
```

Open `http://127.0.0.1:8000/planner/`. The planner loads its bundled catalog
from `apps/planner/items.json` over HTTP. Opening the HTML file directly may
require importing the catalog manually. To try a fresh in-game export, copy
`dbo_items.json` and `dbo_sprites/` into `apps/planner/` or use the planner's
import controls. The served planner checks `dbo_items.json` before the
bundled catalog.

When changing the shared build format, check that a planner code imports in
the overlay and that an existing code and share link still load.

## Release packages

Pushing a `vX.Y.Z` Git tag creates a GitHub Release with
`dungeonbound-overlay-vX.Y.Z.zip` and `dungeonbound-overlay-vX.Y.Z.zip.sha256`.
The ZIP contains `override.cfg` and the overlay scripts under `dbo/`.
Download both files to the same folder and run
`sha256sum -c dungeonbound-overlay-vX.Y.Z.zip.sha256` to verify the ZIP.

With `zip` installed, build the same files locally from an existing tag by running
`bash scripts/package-overlay.sh vX.Y.Z OUTPUT_DIR` from the repository root.

## Local Settings tests over MCP

Install the overlay from this checkout. If you linked the bridge from the old
`dev/mcp/` directory, remove that link and update the configured MCP server
path. From the repository root, link the
development bridge into the game directory next to `override.cfg`.

```sh
ln -s "$PWD/apps/mcp/bridge.gd" "/path/to/Dungeonbound/dbo_mcp_bridge.gd"
```

Generate a local token with `openssl rand -hex 32`. To start the bridge for one
test session, set this Steam launch option on Linux or Proton, replacing
`YOUR_LOCAL_TOKEN` with that value.

```text
DBO_MCP_TOKEN=YOUR_LOCAL_TOKEN %command%
```

In T3, add a project-local MCP server named `dungeonbound` with the stdio
transport on the same machine as the game. Use the absolute path to
[uv](https://docs.astral.sh/uv/) as the command. Set the arguments to `run`,
`--script`, and the absolute path to `apps/mcp/server.py` in this checkout.
Pass the same `DBO_MCP_TOKEN` as a protected environment value for the server.

The bridge listens on `127.0.0.1:49731`. To use another port, set
`DBO_MCP_PORT` to the same value in the Steam launch options and MCP
environment. Remove the launch option when finished. The development bridge
lives outside the release package and only starts when its token is set.

Call `status` first. If it reports no listener, check whether the game is
running with the updated loader and check the Godot log for `DBO MCP`. If it
reports a connected bridge and ready loader, use `inspect_settings` to see
whether the native Options panel and its DBO Settings entry are visible. Leave
the main menu's Options panel open when testing that entry. In a run,
`inspect_settings` can also find the in-game DBO button.

Call `open_settings` with `main_menu` or `in_game`, then use `search_settings`
to check the displayed controls. An empty query restores the selected tab.
Call `close_settings` to dismiss the flyout. These tools leave saved game and
overlay settings untouched.

On Linux, run the headless fixture through MCP with
`uv run --script apps/mcp/smoke.py /absolute/path/to/godot`.
