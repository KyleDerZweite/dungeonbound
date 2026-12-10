<h1 align="center">Dungeonbound</h1>

<!-- Add a screenshot of the overlay running in Dungeonbound here. -->

Dungeonbound Overlay (DBO) is a Godot 4 overlay for the Steam game Dungeonbound.
It shows gear recommendations, combat estimates, and character stats. Its
Auto-Sorter previews inventory placements and can apply them in Solo-PvE and
Co-op. The browser-based Build Planner creates shareable builds that the
overlay can highlight in-game.

## Get started

Install Dungeonbound through Steam, then clone this repository.

```sh
git clone https://github.com/KyleDerZweite/dungeonbound.git
cd dungeonbound
```

| Platform | Install command |
| --- | --- |
| Windows (PowerShell) | `powershell -ExecutionPolicy Bypass -File .\install.ps1` |
| Linux, Steam Deck, and macOS | `./install.sh` |

Restart Flatpak Steam after installing. Launch Dungeonbound and open
**DBO Settings** in the main menu's settings or use the in-game **dbo** button.

The [user guide](docs/user/00_overlay_and_planner.md) covers custom game
directories, hotkeys, the Build Planner, and uninstallation.

## Development

The [development guide](docs/operations/00_development.md) covers local
testing, the Settings MCP bridge, and release packages. See
[Contributing](CONTRIBUTING.md) to submit a change or report a bug.

## Attribution

Andy Maesen created the original overlay.
[arxae/DungeonboundOverlay](https://github.com/arxae/DungeonboundOverlay)
