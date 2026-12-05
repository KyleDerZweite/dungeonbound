# Dungeonbound

A Godot 4 overlay for Dungeonbound that shows gear recommendations, combat
estimates, and character stats. The Auto-Sorter previews inventory placements
and, in Solo-PvE (or Co-op with "also in Co-op" on), can apply them in one click.

## Quick start

1. Install Dungeonbound through Steam, then clone this repository.

   ```sh
   git clone https://github.com/KyleDerZweite/dungeonbound.git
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

Use the in-game **dbo** button for overlay settings. If the Windows installer
uses copies, uninstall and reinstall after updating the checkout.

Under **dbo → General**, Auto-Collect, Smart Auto-Pick and Auto-Continue are
off by default. Each acts once per loot screen after a short countdown shown
above its target. Auto-Collect presses CLAIM ALL and pauses when drops remain.
Auto-Pick takes the overlay's BEST "Pick one" option and pauses in draft runs
or when the scores are close. Auto-Continue presses CONTINUE only when no drops,
pick, shop or altar are left. In Co-op, they run only for the host, and only
with "also in Co-op" on.

## Hotkeys

| Key | Action |
| --- | --- |
| F5 | Reload overlay scripts. |
| F6 | Show the optimized inventory preview. Press again to clear it. |
| Shift+F6 | Apply the shown preview, same as its **Apply** button. Solo-PvE, or Co-op with "also in Co-op" on. Not in combat or during a drag. If any step fails, the previous layout is restored. |
| F9 | Write a debug dump next to the game executable when F9 state dumps are enabled. |

## Uninstall

Run `powershell -ExecutionPolicy Bypass -File .\uninstall.ps1` on Windows or
`./uninstall.sh` on Linux and macOS. If you supplied a game folder when
installing, pass the same folder to the uninstaller.

## Attribution

Andy Maesen created the original overlay, [arxae/DungeonboundOverlay](https://github.com/arxae/DungeonboundOverlay).
