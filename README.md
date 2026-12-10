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

## Attribution

Andy Maesen created the original overlay, [arxae/DungeonboundOverlay](https://github.com/arxae/DungeonboundOverlay).
