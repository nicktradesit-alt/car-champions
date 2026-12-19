# Car Champions – working notes for Claude

Original Roblox car-soccer game (ages 9+). Original names, art and UI only. No real car brands.

## Where things live
- Place file: ~/Documents/Roblox/CarChampions/CarChampions.rbxlx (copy checkpointed in place/)
- Script folders here (ReplicatedStorage, ServerScriptService, StarterPlayerScripts) are for Studio Script Sync once it is turned on.
- blender/ : Blender source files. exports/ : FBX/glTF ready for upload (the only approved upload folder).
- Swappable art/audio ids: ReplicatedStorage.Shared.AssetIds (0 = not made yet, AssetIds.Get returns nil).

## Rules
- --!strict modular Luau, zero errors/warnings in Output.
- Never change physics constants, hitboxes or match logic in a visual pass. Collision is the SDF in Shared.ArenaField.
- No Lighting.Technology. EmissiveMaskContent only at edit time; animate EmissiveStrength/Tint.
- No boxy primitive cars, arches or crowds.
- Robux items never free in Studio. ProcessReceipt idempotent, save before PurchaseGranted.
- Paid random items: PolicyService check on server and client, odds shown before buying.
- Confirm with Nick before any permanent Open Cloud asset upload.
- Bots show a BOT badge. Moderate SFX volume.
- Work phase by phase. After each phase passes a Play test with zero red errors, commit a git checkpoint and wait for Nick's go-ahead.
- Use the Studio MCP, never screen control. Leave Raidlands and other games alone.
- ForgeGUI out of credits: tell Nick, link https://forgegui.com/plans, stop paid calls.
