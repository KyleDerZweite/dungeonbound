# Dungeonbound overlay – TODO

## Later
- [ ] Settings window in-game, instead of only hotkeys. Options:
  - [ ] Toggle overlay / move corner (now F8 / Shift+F8)
  - [ ] Edit stat & effect weights (now dbo_weights.json)
  - [ ] Shop: ignore recommendations you can't afford (price > current gold)
- [ ] Stats overview block (built, parked with SHOW_STATS = false in main.gd; too large as it was)
- [ ] Exact adjacency bonus for where an item actually sits (now best case)

## Done (needs testing in game)
- [x] Sudden-death timer (combat_resolver.fatigue_at / fatigue_on / _battle_clock)
- [x] Win/lose estimate (live HP trend of both sides)
- [x] Loot "Pick one": best option highlighted
- [x] Gem advice, merges in best buys
- [x] Growth/scaling items valued over the rest of the run + scaling items panel
- [x] Gambler's forge odds, wheel of fortune odds, sanctifying altar, fusion forge

## Waiting for an F9 dump
- [ ] Screen-specific advice: dismantling bench, gem socket screen
- [ ] Win/lose estimate *before* a fight (needs enemy preview data)
- [ ] Confirm merge rule (one extra copy -> +1 level, or two of the same level?)

## Ideas / tuning
- [ ] Relics (e.g. Heartstone: +20 max HP after every shop/shrine, 3 less per floor) – not looked at yet
- [ ] Hide the help lines in the game's item tooltip (Ctrl+Scroll, Right-click…, R/rotate, L/lock) – keep the sell price
- [ ] Draw shop outlines on the shop's own layer so tooltips cover them (instead of hiding them while hovering)
- [ ] Tune fx_* / st_* effect values after a few runs
- [ ] Edge / scaling bonuses (currently "not scored"; adjacency + per-tag are estimated)
- [ ] Weapon synergy when several weapons are equipped
