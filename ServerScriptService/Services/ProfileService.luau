--!strict
-- ProfileService: coins, owned cars and paints, equipped look, free gift timer and crate
-- receipts. Saved in a DataStore. The client only sends intents through the Shop remote; the
-- server checks prices, ownership and timers. Robux crates use ProcessReceipt with receipt ids
-- stored in the profile so a purchase is never granted twice.

local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local CarCatalog = require(Shared.CarCatalog)
local NetRemotes = require(Shared.NetRemotes)
local CarSpawnerService = require(script.Parent.CarSpawnerService)
local MatchService = require(script.Parent.MatchService)

export type Profile = {
	Coins: number,
	Cars: { [string]: boolean },
	Paints: { [string]: boolean },
	Car: string,
	Paint: string,
	GiftAt: number,
	Receipts: { [string]: boolean },
	Crates: number,
}

local ProfileService = {}

local STORE_NAME = "CC_Profile_v1"
local store: DataStore? = nil
local profiles: { [Player]: Profile } = {}
local loaded: { [Player]: boolean } = {} -- true once the saved copy was read (safe to save)
local paidAllowed: { [Player]: boolean } = {}
local gameEvent: RemoteEvent
local lastShop: { [Player]: number } = {}

local function defaultProfile(): Profile
	return {
		Coins = CarCatalog.StartCoins,
		Cars = { [CarCatalog.StarterCar] = true },
		Paints = { [CarCatalog.StarterPaint] = true },
		Car = CarCatalog.StarterCar,
		Paint = CarCatalog.StarterPaint,
		GiftAt = 0,
		Receipts = {},
		Crates = 0,
	}
end

local function sanitize(data: any): Profile
	local p = defaultProfile()
	if typeof(data) ~= "table" then
		return p
	end
	if typeof(data.Coins) == "number" then
		p.Coins = math.max(0, math.floor(data.Coins))
	end
	if typeof(data.Cars) == "table" then
		for id, v in data.Cars do
			if v == true and CarCatalog.Car(id) then
				p.Cars[id] = true
			end
		end
	end
	if typeof(data.Paints) == "table" then
		for id, v in data.Paints do
			if v == true and CarCatalog.Paint(id) then
				p.Paints[id] = true
			end
		end
	end
	if typeof(data.Car) == "string" and p.Cars[data.Car] then
		p.Car = data.Car
	end
	if typeof(data.Paint) == "string" and p.Paints[data.Paint] then
		p.Paint = data.Paint
	end
	if typeof(data.GiftAt) == "number" then
		p.GiftAt = data.GiftAt
	end
	if typeof(data.Receipts) == "table" then
		for k, v in data.Receipts do
			if v == true then
				p.Receipts[tostring(k)] = true
			end
		end
	end
	if typeof(data.Crates) == "number" then
		p.Crates = data.Crates
	end
	return p
end

local function key(player: Player): string
	return "u" .. player.UserId
end

-- push the equipped look and coins onto attributes everyone can read
local function publish(player: Player)
	local p = profiles[player]
	if not p then
		return
	end
	local car = CarCatalog.Car(p.Car) or (CarCatalog.Car(CarCatalog.StarterCar) :: CarCatalog.Car)
	local paint = CarCatalog.Paint(p.Paint)
	player:SetAttribute("Coins", p.Coins)
	player:SetAttribute("Body", car.Body)
	player:SetAttribute("EquippedCar", car.Id)
	player:SetAttribute("EquippedPaint", p.Paint)
	player:SetAttribute("PaintColor", if paint then paint.Color else nil)
	player:SetAttribute("GiftAt", p.GiftAt)
	-- live swap the car already on the field
	local c = CarSpawnerService.ByPlayer(player)
	if c then
		c.Config:SetAttribute("Body", car.Body)
		c.Config:SetAttribute("Paint", if paint then paint.Color else nil)
		c.Body = car.Body
	end
end

local function save(player: Player): boolean
	local p = profiles[player]
	if not p or not loaded[player] or not store then
		return false
	end
	local ok = pcall(function()
		(store :: DataStore):SetAsync(key(player), p, { player.UserId })
	end)
	return ok
end

local function load(player: Player)
	local data: any = nil
	local okRead = false
	if store then
		for _ = 1, 3 do
			local ok, res = pcall(function()
				return (store :: DataStore):GetAsync(key(player))
			end)
			if ok then
				data = res
				okRead = true
				break
			end
			task.wait(1)
		end
	end
	if not player.Parent then
		return
	end
	profiles[player] = sanitize(data)
	loaded[player] = okRead
	-- crate rules: paid random items are hidden where they are not allowed
	local okPol, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	local allowed = okPol and typeof(info) == "table" and info.ArePaidRandomItemsRestricted == false
	paidAllowed[player] = allowed
	player:SetAttribute("PaidCrates", allowed)
	publish(player)
	player:SetAttribute("ProfileReady", true)
end

local function snapshot(player: Player): any
	local p = profiles[player]
	if not p then
		return nil
	end
	return {
		Coins = p.Coins,
		Cars = table.clone(p.Cars),
		Paints = table.clone(p.Paints),
		Car = p.Car,
		Paint = p.Paint,
		GiftAt = p.GiftAt,
		Now = os.time(),
		PaidCrates = paidAllowed[player] == true,
	}
end

function ProfileService.AddCoins(player: Player, amount: number, reason: string)
	local p = profiles[player]
	if not p or amount <= 0 then
		return
	end
	p.Coins += math.floor(amount)
	player:SetAttribute("Coins", p.Coins)
	gameEvent:FireClient(player, "Coins", { Amount = math.floor(amount), Reason = reason })
end

---------------------------------------------------------------- crates
local rng = Random.new()

local function pool(kind: string, rarity: string): { any }
	local out = {}
	local list: { any } = if kind == "Car" then CarCatalog.Cars else CarCatalog.Paints
	for _, item in list do
		if item.Rarity == rarity and item.Id ~= CarCatalog.StarterCar and item.Id ~= CarCatalog.StarterPaint then
			table.insert(out, item)
		end
	end
	return out
end

-- rolls one drop and grants it; returns what the reveal screen shows
local function roll(player: Player, crate: CarCatalog.Crate): any
	local p = profiles[player]
	local total = 0
	for _, d in crate.Drops do
		total += d.Weight
	end
	local pick = rng:NextNumber(0, total)
	local drop = crate.Drops[#crate.Drops]
	for _, d in crate.Drops do
		pick -= d.Weight
		if pick <= 0 then
			drop = d
			break
		end
	end
	p.Crates += 1
	if drop.Kind == "Coins" then
		local n = rng:NextInteger(drop.Min or 50, drop.Max or 150)
		p.Coins += n
		return { Kind = "Coins", Rarity = drop.Rarity, Amount = n, Name = n .. " COINS" }
	end
	local items = pool(drop.Kind, drop.Rarity)
	if #items == 0 then
		local n = CarCatalog.DuplicateCoins[drop.Rarity] or 100
		p.Coins += n
		return { Kind = "Coins", Rarity = drop.Rarity, Amount = n, Name = n .. " COINS" }
	end
	local item = items[rng:NextInteger(1, #items)]
	local owned = if drop.Kind == "Car" then p.Cars else p.Paints
	if owned[item.Id] then
		local n = CarCatalog.DuplicateCoins[drop.Rarity] or 100
		p.Coins += n
		return { Kind = drop.Kind, Id = item.Id, Name = item.Name, Rarity = drop.Rarity, Duplicate = true, Amount = n }
	end
	owned[item.Id] = true
	return { Kind = drop.Kind, Id = item.Id, Name = item.Name, Rarity = drop.Rarity, Duplicate = false }
end

---------------------------------------------------------------- shop intents
local function handle(player: Player, action: any, arg: any): any
	local p = profiles[player]
	if not p then
		return { Ok = false, Error = "Loading..." }
	end
	if action == "Profile" then
		return { Ok = true, Profile = snapshot(player) }
	end
	if typeof(arg) ~= "string" then
		return { Ok = false, Error = "Bad request" }
	end
	if action == "BuyCar" or action == "BuyPaint" then
		local item: any = if action == "BuyCar" then CarCatalog.Car(arg) else CarCatalog.Paint(arg)
		local owned = if action == "BuyCar" then p.Cars else p.Paints
		if not item then
			return { Ok = false, Error = "Unknown item" }
		end
		if owned[item.Id] then
			return { Ok = false, Error = "You already own this" }
		end
		if item.Price == nil then
			return { Ok = false, Error = "Only in crates" }
		end
		if p.Coins < item.Price then
			return { Ok = false, Error = "Not enough coins" }
		end
		p.Coins -= item.Price
		owned[item.Id] = true
		if action == "BuyCar" then
			p.Car = item.Id
		else
			p.Paint = item.Id
		end
		publish(player)
		task.spawn(save, player)
		return { Ok = true, Profile = snapshot(player) }
	elseif action == "EquipCar" then
		if not p.Cars[arg] then
			return { Ok = false, Error = "Not owned" }
		end
		p.Car = arg
		publish(player)
		return { Ok = true, Profile = snapshot(player) }
	elseif action == "EquipPaint" then
		if not p.Paints[arg] then
			return { Ok = false, Error = "Not owned" }
		end
		p.Paint = arg
		publish(player)
		return { Ok = true, Profile = snapshot(player) }
	elseif action == "OpenCrate" then
		local crate = CarCatalog.Crate(arg)
		if not crate then
			return { Ok = false, Error = "Unknown crate" }
		end
		if crate.Robux then
			if not paidAllowed[player] then
				return { Ok = false, Error = "Not available in your region" }
			end
			if (crate.ProductId or 0) <= 0 then
				return { Ok = false, Error = "Coming to the shop soon" }
			end
			MarketplaceService:PromptProductPurchase(player, crate.ProductId :: number)
			return { Ok = true, Prompted = true }
		end
		local now = os.time()
		if crate.Cooldown then
			if now < p.GiftAt then
				return { Ok = false, Error = "Not ready yet" }
			end
			p.GiftAt = now + crate.Cooldown
		elseif crate.CoinPrice then
			if p.Coins < crate.CoinPrice then
				return { Ok = false, Error = "Not enough coins" }
			end
			p.Coins -= crate.CoinPrice
		end
		local result = roll(player, crate)
		publish(player)
		task.spawn(save, player)
		return { Ok = true, Result = result, Profile = snapshot(player) }
	end
	return { Ok = false, Error = "Unknown action" }
end

-- Robux crates: idempotent by PurchaseId, saved before the grant is confirmed
local function processReceipt(receipt: any): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local p = profiles[player]
	if not p or not loaded[player] then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local rid = tostring(receipt.PurchaseId)
	if p.Receipts[rid] then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	local crate: CarCatalog.Crate? = nil
	for _, c in CarCatalog.Crates do
		if c.Robux and (c.ProductId or 0) > 0 and c.ProductId == receipt.ProductId then
			crate = c
		end
	end
	if not crate then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local before = table.clone(p)
	before.Cars = table.clone(p.Cars)
	before.Paints = table.clone(p.Paints)
	local result = roll(player, crate)
	p.Receipts[rid] = true
	if not save(player) then
		-- roll back so the retry grants exactly once
		profiles[player] = before
		before.Receipts[rid] = nil
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	publish(player)
	gameEvent:FireClient(player, "CrateResult", { Crate = crate.Id, Result = result, Profile = snapshot(player) })
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function ProfileService.Init()
	gameEvent = NetRemotes.Get("GameEvent")
	if not RunService:IsStudio() or game.GameId ~= 0 then
		local ok, ds = pcall(function()
			return DataStoreService:GetDataStore(STORE_NAME)
		end)
		if ok then
			store = ds
		end
	end
	local shop = NetRemotes.Get("Shop") :: RemoteFunction
	shop.OnServerInvoke = function(player: Player, action: any, arg: any)
		local now = os.clock()
		if lastShop[player] and now - lastShop[player] < 0.2 then
			return { Ok = false, Error = "Slow down" }
		end
		lastShop[player] = now
		local ok, res = pcall(handle, player, action, arg)
		if ok then
			return res
		end
		warn("[Shop] " .. tostring(res))
		return { Ok = false, Error = "Try again" }
	end
	MarketplaceService.ProcessReceipt = processReceipt
	Players.PlayerAdded:Connect(load)
	for _, pl in Players:GetPlayers() do
		task.spawn(load, pl)
	end
	Players.PlayerRemoving:Connect(function(pl)
		save(pl)
		profiles[pl] = nil
		loaded[pl] = nil
		paidAllowed[pl] = nil
		lastShop[pl] = nil
	end)
	game:BindToClose(function()
		for pl in profiles do
			save(pl)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(90)
			for pl in profiles do
				task.spawn(save, pl)
			end
		end
	end)
	-- match payouts
	MatchService.MatchEnded.Event:Connect(function(winner: string)
		for _, c in CarSpawnerService.Cars do
			local pl = c.Player
			if pl and profiles[pl] then
				local r = CarCatalog.Reward
				local amount = (if c.Team == winner then r.Win else r.Loss) + c.Stats.Goals * r.Goal
				ProfileService.AddCoins(pl, amount, if c.Team == winner then "Victory!" else "Good game!")
				task.spawn(save, pl)
			end
		end
	end)
end

-- Studio test helper
function ProfileService.DevCoins(player: Player, n: number)
	ProfileService.AddCoins(player, n, "Studio test")
end

return ProfileService
