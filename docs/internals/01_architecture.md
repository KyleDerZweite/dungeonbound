# Architecture

## Overlay

[override.cfg](../../override.cfg) registers the
[loader](../../src/loader.gd) as a Godot autoload. It instantiates
[main.gd](../../src/main.gd), checks overlay script modification times, and
reloads scripts in dependency order on a change or when the player presses F5.

`main.gd` reads game state through the helpers in [src/](../../src/), connects
game signals, refreshes the overlay, and coordinates settings and automation.
`score.gd` estimates item value, `auto.gd` handles loot action decisions, and
`ui.gd` builds and updates the controls. The
[Auto-Sorter](../../src/autosorter/) captures an inventory snapshot, computes
placements, and applies a current plan after the player confirms it.

## Build Planner

The [planner](../../apps/planner/) is a static HTML and JavaScript app. It loads a
catalog and sprites and encodes the loadout into a `DB1:` code.
[build.gd](../../src/build.gd) decodes builds in the overlay and matches items
for shop, pick, and loot badges. The planner and overlay share that format.

## Development and distribution

The [development bridge](../../apps/mcp/) consists of a Godot script next to
the game executable and a Python MCP server. The loader starts the bridge
when `DBO_MCP_TOKEN` is set. The server forwards settings requests to the
bridge over loopback. For setup and the headless fixture, see the
[development guide](../operations/00_development.md#local-settings-tests-over-mcp).

The [package script](../../scripts/package-overlay.sh) archives the loader
configuration and overlay scripts from a release tag. The
[release workflow](../../.github/workflows/release.yml) publishes the archive
and its SHA-256 checksum.
