# Overlay and Build Planner

## Install the overlay

Follow the [quick start](../../README.md#get-started) to install the overlay.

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

1. Open the Build Planner in your browser. To run it from your checkout, see
   the [local planner setup](../operations/00_development.md#build-planner).
   Pick a hero, place items on the 8×8 grid and mark each one **core** or
   **flex**. Click **Copy Build Code** to copy a `DB1:...` code (a share link
   works too).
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
   In the planner, use **Import items.json** to select `dbo_items.json`
   and **Import sprites** to select the PNG files in `dbo_sprites/`.

## Hotkeys

| Key | Action |
| --- | --- |
| F5 | Reload overlay scripts. |
| F6 | Show the optimized inventory preview. Press again to clear it. |
| Shift+F6 | Apply the shown preview, same as its **Apply** button. Solo-PvE and Co-op. Not in combat or during a drag. If an inventory move fails, the overlay attempts to restore the previous layout. |
| F8 | Show or hide the overlay. |
| Shift+F8 | Export the item catalog and sprites next to the game executable. |
| F9 | Write a debug dump next to the game executable when F9 state dumps are enabled. |

## Refresh an older checkout installation

Close Dungeonbound and run the uninstaller from the checkout you originally
used. Update that checkout and reinstall into the same game directory. If you
already updated the checkout, its uninstaller also recognizes links and
Windows copy receipts for the old `dbo/` source. The refresh preserves your
game saves and overlay settings.

## Uninstall

Run `powershell -ExecutionPolicy Bypass -File .\uninstall.ps1` on Windows or
`./uninstall.sh` on Linux and macOS. If you supplied a game folder when
installing, pass the same folder to the uninstaller.
