# Dungeonbound Overlay & Inventory Auto-Sorter

A Godot 4 overlay for Dungeonbound that shows gear recommendations, combat
estimates, and character stats. The Auto-Sorter previews inventory placements
so you can move items by hand.

## Quick start

1. Install Dungeonbound through Steam. Copy this repository's HTTPS URL from
   the GitHub **Code** menu and use it in place of `REPOSITORY_URL`.

   ```sh
   git clone REPOSITORY_URL DungeonboundOverlay
   cd DungeonboundOverlay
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

## Hotkeys

| Key | Action |
| --- | --- |
| F5 | Reload overlay scripts. |
| F6 | Show the optimized inventory preview. Press again to clear it. |
| F9 | Write a debug dump next to the game executable when F9 state dumps are enabled. |

## Uninstall

Run `powershell -ExecutionPolicy Bypass -File .\uninstall.ps1` on Windows or
`./uninstall.sh` on Linux and macOS. If you supplied a game folder when
installing, pass the same folder to the uninstaller.

## Attribution

Andy Maesen created the original overlay.
