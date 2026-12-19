--!strict
-- CarCatalog: every car body, paint and crate in Car Champions (all original names and art).
-- Cars are cosmetic only: every car drives on the same hitbox, so nothing here is pay-to-win.
-- Shared by the server (prices, rolls) and the client (garage, crate odds).

export type Rarity = "Common" | "Rare" | "Epic" | "Legendary" | "Mythic"
export type Car = { Id: string, Name: string, Body: string, Kind: string, Rarity: Rarity, Price: number?, Order: number }
export type Paint = { Id: string, Name: string, Color: Color3?, Rarity: Rarity, Price: number?, Order: number }
export type Drop = { Kind: "Car" | "Paint" | "Coins", Rarity: Rarity, Weight: number, Min: number?, Max: number? }
export type Crate = {
	Id: string,
	Name: string,
	Sub: string,
	Color: Color3,
	CoinPrice: number?,
	Robux: boolean?,
	ProductId: number?,
	Cooldown: number?,
	Drops: { Drop },
}

local CarCatalog = {}

CarCatalog.RarityOrder = { "Common", "Rare", "Epic", "Legendary", "Mythic" }
CarCatalog.RarityColor = {
	Common = Color3.fromRGB(176, 186, 200),
	Rare = Color3.fromRGB(64, 156, 255),
	Epic = Color3.fromRGB(176, 92, 255),
	Legendary = Color3.fromRGB(255, 186, 40),
	Mythic = Color3.fromRGB(255, 70, 120),
}
-- coins back when a crate gives something you already own
CarCatalog.DuplicateCoins = { Common = 60, Rare = 150, Epic = 400, Legendary = 1000, Mythic = 2500 }

CarCatalog.StartCoins = 500
CarCatalog.StarterCar = "Strider"
CarCatalog.StarterPaint = "Stock"
CarCatalog.Reward = { Win = 120, Loss = 50, Goal = 15, Tutorial = 250 }

-- Price nil = crates only
CarCatalog.Cars = {
	{ Id = "Strider", Name = "Strider", Body = "Strider", Kind = "Sports", Rarity = "Common", Price = 0, Order = 1 },
	{ Id = "PulseR", Name = "Pulse R", Body = "Pulse R", Kind = "Hatch", Rarity = "Common", Price = 800, Order = 2 },
	{ Id = "VortexGT", Name = "Vortex GT", Body = "Vortex GT", Kind = "Sports", Rarity = "Common", Price = 1200, Order = 3 },
	{ Id = "Flatline", Name = "Flatline", Body = "Flatline", Kind = "Racer", Rarity = "Rare", Price = 2500, Order = 4 },
	{ Id = "BulldozerX", Name = "Bulldozer X", Body = "Bulldozer X", Kind = "Truck", Rarity = "Rare", Price = 2500, Order = 5 },
	{ Id = "ApexDrift", Name = "Apex Drift", Body = "Apex Drift", Kind = "Drift", Rarity = "Rare", Price = 3500, Order = 6 },
	{ Id = "Aetherion", Name = "Aetherion", Body = "Aetherion", Kind = "Super", Rarity = "Epic", Price = 6000, Order = 7 },
	{ Id = "NebulaOne", Name = "Nebula One", Body = "Nebula One", Kind = "Hyper", Rarity = "Epic", Order = 8 },
	{ Id = "ZephyrSV", Name = "Zephyr SV", Body = "Zephyr SV", Kind = "Supercar", Rarity = "Legendary", Order = 9 },
	{ Id = "TitanRS", Name = "Titan RS", Body = "Titan RS", Kind = "Super SUV", Rarity = "Legendary", Order = 10 },
	{ Id = "SaettaV12", Name = "Saetta V12", Body = "Saetta V12", Kind = "Hypercar", Rarity = "Legendary", Order = 11 },
	{ Id = "Rampage6x6", Name = "Rampage 6x6", Body = "Rampage 6x6", Kind = "Monster Truck", Rarity = "Mythic", Order = 12 },
	{ Id = "MonarchX1", Name = "Monarch X1", Body = "Monarch X1", Kind = "Hypercar", Rarity = "Mythic", Order = 13 },
} :: { Car }

CarCatalog.Paints = {
	{ Id = "Stock", Name = "Factory", Color = nil, Rarity = "Common", Price = 0, Order = 1 },
	{ Id = "Snow", Name = "Snow White", Color = Color3.fromRGB(245, 246, 250), Rarity = "Common", Price = 150, Order = 2 },
	{ Id = "Midnight", Name = "Midnight", Color = Color3.fromRGB(24, 26, 34), Rarity = "Common", Price = 150, Order = 3 },
	{ Id = "Red", Name = "Racing Red", Color = Color3.fromRGB(220, 30, 40), Rarity = "Common", Price = 200, Order = 4 },
	{ Id = "Ocean", Name = "Ocean Blue", Color = Color3.fromRGB(30, 110, 230), Rarity = "Common", Price = 200, Order = 5 },
	{ Id = "Lime", Name = "Lime Zap", Color = Color3.fromRGB(140, 230, 40), Rarity = "Rare", Price = 450, Order = 6 },
	{ Id = "Sun", Name = "Sunburst", Color = Color3.fromRGB(255, 205, 30), Rarity = "Rare", Price = 450, Order = 7 },
	{ Id = "Bubblegum", Name = "Bubblegum", Color = Color3.fromRGB(255, 120, 200), Rarity = "Rare", Price = 450, Order = 8 },
	{ Id = "Mint", Name = "Mint Ice", Color = Color3.fromRGB(110, 240, 200), Rarity = "Epic", Order = 9 },
	{ Id = "Royal", Name = "Royal Violet", Color = Color3.fromRGB(120, 50, 220), Rarity = "Epic", Order = 10 },
	{ Id = "Lava", Name = "Lava Orange", Color = Color3.fromRGB(255, 96, 10), Rarity = "Epic", Order = 11 },
	{ Id = "Gold", Name = "Gold Rush", Color = Color3.fromRGB(240, 180, 40), Rarity = "Legendary", Order = 12 },
	{ Id = "Galaxy", Name = "Galaxy Teal", Color = Color3.fromRGB(0, 190, 210), Rarity = "Legendary", Order = 13 },
	{ Id = "Prism", Name = "Prism Pink", Color = Color3.fromRGB(255, 40, 140), Rarity = "Mythic", Order = 14 },
} :: { Paint }

-- Crate odds are shown in the shop before anyone opens one. Robux crates are hidden where
-- PolicyService says paid random items are not allowed. ProductId 0 = not on sale yet.
CarCatalog.Crates = {
	{
		Id = "Gift",
		Name = "FREE GIFT",
		Sub = "Free every 4 hours",
		Color = Color3.fromRGB(70, 200, 90),
		Cooldown = 4 * 3600,
		Drops = {
			{ Kind = "Coins", Rarity = "Common", Weight = 55, Min = 60, Max = 180 },
			{ Kind = "Paint", Rarity = "Common", Weight = 25 },
			{ Kind = "Paint", Rarity = "Rare", Weight = 10 },
			{ Kind = "Car", Rarity = "Common", Weight = 7 },
			{ Kind = "Car", Rarity = "Rare", Weight = 3 },
		},
	},
	{
		Id = "Turbo",
		Name = "TURBO CRATE",
		Sub = "Cars and paints",
		Color = Color3.fromRGB(40, 140, 255),
		CoinPrice = 600,
		Drops = {
			{ Kind = "Paint", Rarity = "Rare", Weight = 34 },
			{ Kind = "Car", Rarity = "Rare", Weight = 26 },
			{ Kind = "Paint", Rarity = "Epic", Weight = 16 },
			{ Kind = "Car", Rarity = "Epic", Weight = 14 },
			{ Kind = "Paint", Rarity = "Legendary", Weight = 4 },
			{ Kind = "Car", Rarity = "Legendary", Weight = 5 },
			{ Kind = "Car", Rarity = "Mythic", Weight = 1 },
		},
	},
	{
		Id = "Royal",
		Name = "ROYAL CRATE",
		Sub = "Best odds for supercars",
		Color = Color3.fromRGB(255, 176, 30),
		Robux = true,
		ProductId = 0,
		Drops = {
			{ Kind = "Car", Rarity = "Epic", Weight = 40 },
			{ Kind = "Paint", Rarity = "Epic", Weight = 20 },
			{ Kind = "Car", Rarity = "Legendary", Weight = 24 },
			{ Kind = "Paint", Rarity = "Legendary", Weight = 8 },
			{ Kind = "Car", Rarity = "Mythic", Weight = 6 },
			{ Kind = "Paint", Rarity = "Mythic", Weight = 2 },
		},
	},
} :: { Crate }

function CarCatalog.Car(id: string): Car?
	for _, c in CarCatalog.Cars do
		if c.Id == id then
			return c
		end
	end
	return nil
end

function CarCatalog.Paint(id: string): Paint?
	for _, p in CarCatalog.Paints do
		if p.Id == id then
			return p
		end
	end
	return nil
end

function CarCatalog.Crate(id: string): Crate?
	for _, c in CarCatalog.Crates do
		if c.Id == id then
			return c
		end
	end
	return nil
end

-- Odds as percentages, for the shop screen
function CarCatalog.Odds(crate: Crate): { { Label: string, Rarity: Rarity, Percent: number } }
	local total = 0
	for _, d in crate.Drops do
		total += d.Weight
	end
	local out = {}
	for _, d in crate.Drops do
		local label = if d.Kind == "Coins" then "Coins" else d.Rarity .. " " .. d.Kind
		table.insert(out, { Label = label, Rarity = d.Rarity, Percent = d.Weight / total * 100 })
	end
	return out
end

return CarCatalog
