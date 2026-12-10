# Dungeonbound repository instructions

This repository provides a Godot 4 overlay for the Steam game Dungeonbound
and a static Build Planner. The game supplies the Godot project and its
runtime nodes.

## Where to work

| Area | Path |
| --- | --- |
| Game entry point and script reload | [override.cfg](override.cfg), [dbo/loader.gd](dbo/loader.gd) |
| Overlay lifecycle, settings, and recommendations | [dbo/main.gd](dbo/main.gd) |
| Overlay controls and localization | [dbo/ui.gd](dbo/ui.gd), [dbo/i18n.gd](dbo/i18n.gd) |
| Build code parsing and item matching | [dbo/build.gd](dbo/build.gd) |
| Inventory snapshot, solver, and apply | [dbo/autosorter/](dbo/autosorter/) |
| Static Build Planner and bundled catalog | [docs/planner/](docs/planner/) |
| Development Settings bridge and headless fixture | [dev/mcp/](dev/mcp/) |
| Installation and hotkeys | [User guide](docs/user/00_overlay_and_planner.md) |
| Local verification and release packaging | [Development guide](docs/operations/00_development.md) |
| Runtime structure and terminology | [Architecture](docs/internals/01_architecture.md), [Glossary](docs/internals/00_glossary.md) |

## Working on the overlay

- Keep changes scoped to the task. Reuse existing overlay and game integration
  helpers and preserve behavior outside the requested change.
- Check which checkout the game loads. Installers normally link the checkout.
  If the Windows installer used copies, uninstall and reinstall after changing
  the files.
- Keep new overlay dependencies in `loader.gd`'s reload list in dependency
  order. Use F5 to reload overlay scripts and restart the game to test changes
  to the loader itself.
- Verify game node paths and action availability in the affected game screen.
  Cover both Settings entry points when changing how the overlay opens.
- Keep Auto-Sorter preview and apply distinct. Preserve the current mode,
  combat, drag, and stale preview checks when touching apply behavior.
- Treat `DB1:` and `DB1-` codes as shared formats. Check the GDScript
  implementation and the planner JavaScript when changing how codes are read
  or written.
- Serve the planner over HTTP to verify catalog loading. A direct HTML file
  open can fall back to manual import.
- Keep the token-gated development MCP bridge under `dev/mcp/`. Release
  packages are built from the tagged `override.cfg` and `dbo/` GDScript files.
- Review the diff before finishing. Report what passed and which checks you
  could not run. Verify live game behavior when the change depends on it.
