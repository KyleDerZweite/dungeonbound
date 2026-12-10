# Dungeonbound

A Godot 4 overlay for Dungeonbound that shows gear recommendations, combat
estimates, and character stats. The Auto-Sorter previews inventory placements
and, in Solo-PvE and Co-op, can apply them in one click.

## Quick start

1. Install Dungeonbound through Steam, then clone this repository with the
   [GitHub CLI](https://cli.github.com/).

   ```sh
   gh repo clone KyleDerZweite/dungeonbound
   cd dungeonbound
   ```

2. Run the installer for your platform, then launch Dungeonbound. If you use
   Flatpak Steam, restart Steam first so it can read the checkout.

   | Platform | Command |
   | --- | --- |
   | Windows (PowerShell) | `powershell -ExecutionPolicy Bypass -File .\install.ps1` |
   | Linux, Steam Deck, and macOS | `./install.sh` |

If Steam detection fails, pass the game folder to the installer. Append
`-GameDir "C:\path\to\Dungeonbound"` on Windows or
`"/path/to/Dungeonbound"` on Linux and macOS.

Open **DBO Settings** in the main menu's settings, or use the in-game **dbo**
button. **Search settings** filters controls across all tabs. Clear the query
to return to the selected tab. If the Windows installer uses copies, uninstall
and reinstall after updating the checkout.

Under **dbo → General**, Auto-Collect, Smart Auto-Pick and Auto-Continue are
off by default. Each acts once per loot screen after a short countdown shown
above its target. Auto-Collect presses CLAIM ALL and pauses when drops remain.
Auto-Pick takes the overlay's BEST "Pick one" option and pauses in draft runs
or when the scores are close. Auto-Continue presses CONTINUE only when no drops,
pick, shop or altar are left. They also run in Co-op
whenever the button they press is visible and enabled.

## Build Planner

1. Open the planner at `docs/planner/index.html` in your browser, pick a hero,
   place items on the 8×8 grid and mark each one **core** or **flex**. Click
   **Copy Build Code** to copy a `DB1:...` code (a share link works too).
2. In the game, open **dbo → General** and click **Paste Build Code**. The
   status line shows the build name, hero and item counts, or why the code was
   rejected. **Clear** removes the build, and **Build highlighting** turns it
   off without forgetting it.
3. Shop cards, "Pick one" options and loot drops in the build get a badge in
   their top-right corner: `CORE` (gold) for core items, `BUILD` (teal) for
   flex items, and `MERGE` (amber) when you own the item below its target
   level. Smart Auto-Pick adds a bonus to options with build items, so it
   prefers them when the scores are otherwise close.
4. Press **Shift+F8** or click **Export Game Data (Shift+F8)** under **DBO → Debug**.
   The export writes `dbo_items.json` and `dbo_sprites/` next to the game executable.
   Copy both into `docs/planner/` to use them when serving the planner.
   In a browser, you can also use **Import items.json** to select `dbo_items.json`
   and **Import sprites** to select the PNG files in `dbo_sprites/`.

## Hotkeys

| Key | Action |
| --- | --- |
| F5 | Reload overlay scripts. |
| F6 | Show the optimized inventory preview. Press again to clear it. |
| Shift+F6 | Apply the shown preview, same as its **Apply** button. Solo-PvE and Co-op. Not in combat or during a drag. If any step fails, the previous layout is restored. |
| F8 | Show or hide the overlay. |
| Shift+F8 | Export the item catalog and sprites next to the game executable. |
| F9 | Write a debug dump next to the game executable when F9 state dumps are enabled. |

## Uninstall

Run `powershell -ExecutionPolicy Bypass -File .\uninstall.ps1` on Windows or
`./uninstall.sh` on Linux and macOS. If you supplied a game folder when
installing, pass the same folder to the uninstaller.

## Release packages

Pushing a `vX.Y.Z` Git tag creates a GitHub Release with
`dungeonbound-overlay-vX.Y.Z.zip` and `dungeonbound-overlay-vX.Y.Z.zip.sha256`.
The ZIP contains `override.cfg` and the overlay scripts under `dbo/`.
Download both files to the same folder and run
`sha256sum -c dungeonbound-overlay-vX.Y.Z.zip.sha256` to verify the ZIP.

To build the same files locally from an existing tag, run
`bash scripts/package-overlay.sh vX.Y.Z OUTPUT_DIR` from the repository root.

## Local Settings tests over MCP

Install the overlay from this checkout. From the repository root, link the
development bridge into the game directory next to `override.cfg`.

```sh
ln -s "$PWD/dev/mcp/bridge.gd" "/path/to/Dungeonbound/dbo_mcp_bridge.gd"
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
`--script`, and the absolute path to `dev/mcp/server.py` in this checkout.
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
`uv run --script dev/mcp/smoke.py /absolute/path/to/godot`.

## Attribution

Andy Maesen created the original overlay, [arxae/DungeonboundOverlay](https://github.com/arxae/DungeonboundOverlay).
