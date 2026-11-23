# Dungeonbound Overlay

Overlay for [Dungeonbound](https://store.steampowered.com/app/5200620/Dungeonbound/) that provides some prediction and QoL.

## Features
- Gives all items a score to help with choosing, along with recommendations based on this score in various windows
- Battle win/loss prediction
- Sudden death timer
- Infinite scaling item list
- Odds for gambling
- Full page character stats screen

## Controls
- **Ctrl**: Temporarily hide the overlay
- **Alt**: Show alternatives for some recommendation(s)
- **Shift**: Show full recommendation text when the short option is turned on
- **F1**: Show full stats list
- **F8**: Toggle the overlay on or off
- **Shift+F8**: Move the panel to the next corner

Most item names in the overlay can be hovered over and a line will be drawn to it. Including the stats list

## Usage
### Item scoring
Every item gains a score based on several values like stats, effects, position and scalings. All numbers added together is the gearscore.
Higher number is better item, in theory.

With short text off, it will show a breakdown of the items score.

#### Gems
When hovering a gem, it will show the free slots and a keep percentage. The keep percentage is an estimation how many 
items for that slot it beats. If a gem has a fallback value (eg: `+10% of the piece's Max HP or +10 Max HP, whichever is more`) then it will only show the values if they are higher than the fallback value

#### Shops/Loot
When recommendations are on and you are in a loot or shop window.
It will show the top 3 items you can afford (there is a toggle to show all regardless of your money, or hold `Alt`). 
It will show new and replacement recommendation(s). It's all based on score. So higher number does not necessarily mean better item.

### Shrines
All shrines should have a recommendation.

#### Relics
Relics are not taken into account yet. Exception being relics that modify the affinity (like `Spear Drill`).

## Cheating
All of this is readonly. While it takes quite a bit into account, most of the weights aren't tuned yet. 
Even then, it's a recommendation based on score, just choosing
the #1 recommended item will not guarantee you a victory. It's a recommendation after all

No memory reading or manipulation occurs. It hooks into a pre-existing Godot hook to use the ingame drawing functions,
but no in game functionality is changed. Everything is achieved by drawing over existing game elements.

The only files it writes are its own settings file and, if enabled, the debug dumps

## Installation
Put the `override.cfg` and `dbo` folder in your Dungeonbound directory and start the game. 
A dbo button should appear ingame where you can turn the options on or off.

## Uninstall
Remove the `override.cfg` and `dbo` folder.