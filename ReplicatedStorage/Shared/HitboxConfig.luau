--!strict
-- HitboxConfig: 6 standardized competitive hitbox classes.
-- Size = Vector3.new(width X, height Y, length Z) in studs. All stats are identical; only shape differs.
-- Offset = hitbox centre relative to the car's simulated origin (slightly forward like real cars).

export type Hitbox = {
	Name: string,
	Size: Vector3,
	Offset: Vector3,
	Description: string,
}

local function hb(name: string, length: number, width: number, height: number, desc: string): Hitbox
	return {
		Name = name,
		Size = Vector3.new(width, height, length),
		Offset = Vector3.new(0, 0, -0.25), -- -Z is forward
		Description = desc,
	}
end

local HitboxConfig = {
	Classes = {
		Vanguard = hb("Vanguard", 7.38, 5.26, 2.26, "Balanced and agile"),
		Razor = hb("Razor", 8.00, 5.20, 1.96, "Flat and wide"),
		Phantom = hb("Phantom", 8.05, 5.29, 1.84, "Ultra-flat flick machine"),
		Vector = hb("Vector", 8.22, 5.03, 1.89, "Long interceptor"),
		Pulse = hb("Pulse", 7.94, 5.14, 2.13, "Hybrid all-rounder"),
		Titan = hb("Titan", 7.55, 4.79, 2.60, "Tall 50/50 bruiser"),
	} :: { [string]: Hitbox },
	Order = { "Vanguard", "Razor", "Phantom", "Vector", "Pulse", "Titan" },
	Default = "Vanguard",
}

function HitboxConfig.Get(name: string?): Hitbox
	return HitboxConfig.Classes[name or HitboxConfig.Default] or HitboxConfig.Classes[HitboxConfig.Default]
end

return HitboxConfig
