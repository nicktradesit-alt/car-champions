# Car Champions

An original rocket-car soccer game for Roblox (ages 9+). Drive boosting cars, jump, flip and smash a big ball into the other team's goal. Original names, art and UI; no real car brands.

## What is in the game
- Analytic-collision arena (walls, ceiling, goals), car and ball physics shared by client prediction and server authority
- Kickoff, goals, overtime, bots (clearly badged BOT), boost pads, demolitions
- Garage with 13 original cars and 14 paints, coins from matches, Gift / Turbo / Royal crates with odds shown (PolicyService checked)
- Menu, tutorial, settings, audio, round boost meter, daytime scenery

## Layout
- `place/CarChampions.rbxlx` the full Roblox place (scenery, meshes, lighting)
- `ReplicatedStorage/Shared` shared modules (ArenaField, CarSim, BallSim, CarCatalog, AssetIds ...)
- `ServerScriptService` server services (match, profile, bots, boost pads ...)
- `StarterPlayer/StarterPlayerScripts` client controllers (HUD, garage, menu, audio ...)
- `ServerStorage/DevTools` Studio-only builders for the arena and stadium
- `CLAUDE.md` working rules for AI helpers

The `.luau` files are exported from the place so the source is readable on GitHub. The place file is the source of truth.
