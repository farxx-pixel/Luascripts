-- Luau | radar.lua v15 | Steal an Egg (PlaceId 10563114921) | Delta / Android executor
-- Finder panel + Steal panel + hop-scan radar. Values marked VERIFIED come from the user's dumped.md.
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local lp = Players.LocalPlayer
while not lp do task.wait() lp = Players.LocalPlayer end

local genv = (typeof(getgenv) == "function" and getgenv()) or _G
if genv.RADAR_CLEANUP then pcall(genv.RADAR_CLEANUP) end
local boot = type(genv.RADAR_BOOT) == "table" and genv.RADAR_BOOT or nil
genv.RADAR_BOOT = nil

local RADAR = {
	version = "v16.2",
	place_id = 80978566387592, -- VERIFIED by probe log (start place is 10563114921)
	self_url = "https://raw.githubusercontent.com/farxx-pixel/Luascripts/main/radar.lua",
	bg_url = "https://raw.githubusercontent.com/farxx-pixel/Luascripts/main/bg.png",
	cfg_file = "radar_cfg.json",
	seen_file = "radar_seen.json",
	visited_file = "radar_visited.json",
	boot_file = "radar_boot.json",
	src_file = "radar_src.lua",
	bg_file = "radar_bg.png",
	probe_file = "radar_probe.txt",
	settle_min = 0.6,
	settle_max = 5,
	hop_wait = 12,
	ttl = 600,
	max_rows = 60,
	pool_target = 12,
	pool_keep = 40,
	log_max = 120,
	live_refresh = 1,
}

local GAME = {
	-- VERIFIED in dumped.md (user's dump, 2026-12-04)
	prompt_name = "CarryAreaEgg",
	slot_folder = "AreaEggSlotsClient",
	slot_marker = ":Slot_",
	net_root = { "ReplicatedStorage", "Packages", "Networking" },
	rf_drop = "RF/EggWorld/AskFieldEggDrop",
	rf_carry = "RF/EggWorld/AskFieldEggCarry",
	rf_snapshot = "RF/EggWorld/AskFieldEggSnapshot",
	rf_live = "RF/EggWorld/AskLiveSnapshot",
	re_watch = {
		"RE/EggWorld/FieldEggGone", "RE/EggWorld/FieldEggCarry", "RE/EggWorld/FieldEggShifted",
		"RE/EggWorld/FieldEggBatchShifted", "RE/EggWorld/OwnerDropped",
	},
	-- derived from a captured third-party steal log (NOT verified on your plot): egg dropped at the safe zone, delivery near base
	safe_hint = Vector3.new(835.55, 67.58, -379.37),
	base_hint = Vector3.new(567.60, 67.58, -382),
	spy_names = { AskFieldEggCarry = true, AskFieldEggDrop = true, Trigger = true },
	areas_path = { "World", "Areas" },
	-- UNVERIFIED: tune after the probe output
	slot_match_radius = 40,
	label_radius = 30,
	prompt_radius = 15,
	hover = 3,
	step_wait = 0.12,
	drop_wait = 0.08,
	bat_timeout = 20,
	grab_tries = 4,
	drop_arg_modes = { "none", "tool" },
	weapon_words = { "bat", "axe", "sword", "blade", "scythe", "staff", "katana" },
	zone_load_wait = 2.5,
}

local cfg = {
	scan_on = false, auto_steal = false, bat_holders = true, pause_after_steal = true,
	ping = true, webhook = "", match_min = "0", match_max = "0", match_tier = "any", cfg_ver = 2, only_mut = false, pregrab = true,
	highlight = false, anti_afk = true, scanned = 0,
	steps = "3", move_mode = "tp", tween_speed = "150", drop_each_step = false,
	self_url = "", bg_on = true, base = nil, safe = nil,
	sort = "Value", finder_tab = "Here", sweep_min = "0", sweep_max = "0", sweep_tier = "any",
	sweep_order = "Zone", sweep_zones = "all", sweep_unknown = true, sweep_loop = false,
	weapon = "", log_remotes = false, show_rooms = true, show_unknown = true, try_carry_remote = true,
}

local SUFFIX = { [""] = 1, k = 1e3, m = 1e6, b = 1e9, t = 1e12, qa = 1e15, qi = 1e18 }

local function parse_income(text)
	if type(text) ~= "string" or text == "" then return nil end
	local t = (text:gsub("<[^>]->", ""):gsub(",", ""))
	local n_str, suf = t:match("([%d%.]+)%s*(%a-)%s*/%s*[sS]")
	if not n_str then return nil end
	local n, mult = tonumber(n_str), SUFFIX[suf:lower()]
	if not n or not mult then return nil end
	return n * mult
end

local function parse_mult(text)
	if type(text) ~= "string" then return nil end
	local t = text:gsub("<[^>]->", "")
	local v = t:match("%f[%w][xX](%d+%.?%d*)%f[%W]")
	return v and tonumber(v) or nil
end

local function parse_amount(s)
	local t = (tostring(s):lower():gsub("[%s,%$]", ""))
	local n_str, suf = t:match("^([%d%.]+)(%a*)$")
	if not n_str then return nil end
	local n, mult = tonumber(n_str), SUFFIX[suf]
	if not n or not mult then return nil end
	return n * mult
end

local function num(v, d)
	local n = tonumber(v)
	if n then return n end
	return d
end

local function fmt(n)
	if type(n) ~= "number" then return "?" end
	local names = { { 1e18, "Qi" }, { 1e15, "Qa" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }
	for _, p in ipairs(names) do
		if n >= p[1] then return ("%.2f%s"):format(n / p[1], p[2]) end
	end
	return tostring(math.floor(n))
end

local function age_text(s)
	s = math.max(0, math.floor(s))
	if s < 60 then return s .. "s" end
	return math.floor(s / 60) .. "m" .. (s % 60) .. "s"
end

local EGG_RAW = [[
Forest|Start|Chicken:Common,Dog:Common,Bird:Uncommon,Burrowing Owl:Rare,Raccoon:Rare,Bear:Epic,Fox:Epic,Brr Brr Patapim:Legendary
Lake|900|Frog:Common,Duckling:Common,Catfish:Uncommon,Turtle:Rare,Trulimero Trulicina:Epic,Swan:Epic,Axolotl:Legendary,Leviathan:Cosmic
Desert|10K|Jerboa:Common,Fennec:Uncommon,Camel:Rare,Tob Tobi Tob Tob:Epic,Snake:Legendary,Scorpion:Mythic,Sand Spider:Mythic,Royal Sphinx:Cosmic
Jungle|40K|Chimpanzee:Rare,Toucan:Rare,Crocodile:Epic,Gorilla:Legendary,Orangutini Ananassini:Legendary,Spider:Mythic,Tiger:Mythic,King Snake:Secret
Snow|170K|Penguin:Rare,Walrus:Epic,Polar Bear:Legendary,Sabertooth Tiger:Mythic,Mammoth:Mythic,King Mammoth:Cosmic,Yeti:Secret,Ice Dragon:Eternal
Volcano|700K|Lava Gecko:Rare,Lava Frog:Epic,Flaming Bull:Legendary,Lava Iguana:Legendary,Chillin Chilli:Mythic,Cerberus:Secret,Phoenix:Eternal,Lava Dragon:Eternal
Abyss Ocean|2.5M|Parrotfish:Rare,Swordfish:Epic,Shark:Legendary,Orca:Mythic,Whale Shark:Cosmic,Beluga Whale:Cosmic,Kraken:Secret,El Maja:Eternal
Prehistoric|18M|Dodo:Rare,Pterodactyl:Legendary,Ankylosaurus:Mythic,Triceratops:Cosmic,Bronto:Cosmic,Tralaledon:Secret,T-Rex:Secret,Mosasaurus:Eternal
Stormlands|150M|Thunderwool:Epic,Spark Pug:Legendary,Volt Giraffe:Mythic,Stormbreaker Rhino:Cosmic,Thundercrab:Cosmic,Stormclaw Wolf:Secret,Thundercoil:Secret,Tempest Bull:Eternal
Cosmic|700M|Centapede:Epic,Cosmic Gecko:Legendary,Cosmic Gorilla:Mythic,La Vacca Saturno Saturnita:Cosmic,Cosmic Skeleton Boss:Secret,Cosmic Dragon:Secret,Eternal Lunar Dragon:Eternal,Unicorn:Divine
Cherry Blossom|2.5B|Crane:Epic,Salamander:Legendary,Red Panda:Mythic,Snowy Owl:Cosmic,Koi:Cosmic,Stag:Secret,Oni Tiger:Eternal,Kitsune:Divine
Titan Temple|7B|Crustacia:Legendary,Spideron:Legendary,Bladehide:Mythic,Mantaris:Cosmic,Rhinotaur:Cosmic,Mutant Shark:Secret,Gorilla King:Eternal,Nightflame:Divine
Angels & Demons|20B|Light Dove:Legendary,Flame Sprite:Legendary,Winged Lamb:Mythic,Toro:Mythic,Sacred Moth:Cosmic,Imp:Cosmic,Holy Peacock:Cosmic,Demon Hound:Cosmic,Pure Jellyfish:Secret,Gargoyle:Secret,Centaur:Secret,RazorFang:Secret,Pegasus:Eternal,Skeleton Horse:Eternal,ArchAngel:Divine,World Burner:Divine
Enchanted Forest|50B|Prism Gecko:Legendary,Petal Beetle:Mythic,Enchanted Bluejay:Mythic,Astral Jackalope:Cosmic,Spirit Panda:Cosmic,Starry Fox:Secret,Celestial Sunlion:Eternal,Royal Skywhale:Divine
Alien Planet|150B|Bloomfin:Legendary,Vexlet:Mythic,Bloomspire:Mythic,Glacigon:Cosmic,Redmaw:Cosmic,Aurora Stag:Secret,Viridian Prowler:Eternal,Obsidian Rex:Divine
Tundra (limited)|300B|Flurry Hare:Legendary,Frostwing Owl:Mythic,Tundra Ox:Mythic,Glacier Walrus:Cosmic,Glacier Elk:Cosmic,Glacierhorn Rhino:Secret,Frostbite:Eternal,The Abominable:Divine
]]

local TIERS = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5, Mythic = 6, Cosmic = 7, Secret = 8, Eternal = 9, Divine = 10 }
local TIER_OPTIONS = { "any", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Cosmic", "Secret", "Eternal", "Divine" }
local TIER_COLOR = {
	Common = Color3.fromRGB(170, 170, 170), Uncommon = Color3.fromRGB(90, 200, 110), Rare = Color3.fromRGB(70, 140, 255),
	Epic = Color3.fromRGB(170, 90, 240), Legendary = Color3.fromRGB(255, 190, 40), Mythic = Color3.fromRGB(240, 70, 70),
	Cosmic = Color3.fromRGB(80, 230, 230), Secret = Color3.fromRGB(240, 240, 240), Eternal = Color3.fromRGB(255, 130, 40),
	Divine = Color3.fromRGB(255, 235, 160),
}

local function norm(s)
	local t = tostring(s):lower():gsub("[^%w]+", " ")
	return " " .. t:match("^%s*(.-)%s*$") .. " "
end

-- zone key: lowercase alphanumerics only, so "Abyss Ocean" == "AbyssOcean"
local function zk(s)
	return (tostring(s):lower():gsub("%(.-%)", ""):gsub("[^%w]", ""))
end

local EGG_DB, ZONES, ZONE_BY_KEY = {}, {}, {}
for line in EGG_RAW:gmatch("[^\n]+") do
	local biome, gate, list = line:match("^([^|]+)|([^|]+)|(.+)$")
	if biome then
		local zname = biome:gsub("%s*%(.-%)", "")
		local z = { name = zname, key = zk(zname), gate = gate, idx = #ZONES + 1 }
		ZONES[#ZONES + 1] = z
		ZONE_BY_KEY[z.key] = z
		for item in list:gmatch("[^,]+") do
			local name, rarity = item:match("^%s*(.-):(%a+)%s*$")
			if name and TIERS[rarity] then
				EGG_DB[#EGG_DB + 1] = { name = name, key = norm(name), rarity = rarity, biome = zname, gate = gate }
			end
		end
	end
end
table.sort(EGG_DB, function(a, b) return #a.key > #b.key end)

local function match_egg(text)
	local hay = norm(text)
	for _, e in ipairs(EGG_DB) do
		if hay:find(e.key, 1, true) then return e end
	end
	-- spaceless fallback: "FennecFox" -> Fennec (names of 5+ letters only)
	local flat = hay:gsub("%s", "")
	for _, e in ipairs(EGG_DB) do
		local k = e.key:gsub("%s", "")
		if #k >= 5 and flat:find(k, 1, true) then return e end
	end
end

local function tier_ok(rarity, min_tier)
	if not min_tier or min_tier == "any" then return true end
	return rarity ~= nil and (TIERS[rarity] or 0) >= (TIERS[min_tier] or 0)
end

-- accepts "Forest", "forest", "AbyssOcean", "Abyss_Ocean" -> zone record or nil
local function zone_from_text(s)
	if type(s) ~= "string" or s == "" then return nil end
	local k = zk(s)
	if k == "lightdark" then k = "angelsdemons" end -- AreaId "Light Dark" (VERIFIED in snapshot) = Angels & Demons
	if ZONE_BY_KEY[k] then return ZONE_BY_KEY[k] end
	for _, z in ipairs(ZONES) do
		if #k >= 4 and (k:find(z.key, 1, true) or z.key:find(k, 1, true)) then return z end
	end
end

local S = {
	alive = true, busy = false, abort = false, sweeping = false,
	connections = {}, running = { scan = false }, skip = {}, stats = { ok = 0, fail = 0, matches = 0, value = 0 },
	carry = { on = false, uid = nil, ts = 0 }, gone = {},
	base_cf = nil, safe_cf = nil, held_tool = nil, live = {}, live_ts = 0, sweep_info = "",
	pings = {},
}
local ui = {
	status = function(_) end,
	dirty = function() end,
	sync = function() end,
}
local LOG = {}
local log_dirty = false

local function log(f, ...)
	local line = os.date("%H:%M:%S") .. "  " .. ((select("#", ...) > 0) and f:format(...) or f)
	LOG[#LOG + 1] = line
	if #LOG > RADAR.log_max then table.remove(LOG, 1) end
	log_dirty = true
end

local has_fs = typeof(writefile) == "function" and typeof(readfile) == "function" and typeof(isfile) == "function"
local mem = genv.RADAR_MEM or {}
genv.RADAR_MEM = mem

local function read_json(path)
	if has_fs and isfile(path) then
		local ok, d = pcall(function() return HttpService:JSONDecode(readfile(path)) end)
		if ok then return d end
	end
	return mem[path]
end

local function write_json(path, t)
	mem[path] = t
	if has_fs then pcall(writefile, path, HttpService:JSONEncode(t)) end
end

local function notify(text)
	pcall(function()
		StarterGui:SetCore("SendNotification", { Title = "Egg radar", Text = tostring(text), Duration = 5 })
	end)
end

local function copy_text(s)
	local fn = (typeof(setclipboard) == "function" and setclipboard) or (typeof(toclipboard) == "function" and toclipboard)
	if fn and pcall(fn, s) then return true end
	if has_fs then return (pcall(writefile, RADAR.probe_file, s)) end
	return false
end

local function wait_until(fn, timeout)
	local t0 = os.clock()
	repeat
		local ok, v = pcall(fn)
		if ok and v then return true end
		task.wait(0.05)
	until os.clock() - t0 >= timeout
	return false
end

local loaded_waited = false
local function wait_loaded()
	if loaded_waited then return end
	if not game:IsLoaded() then game.Loaded:Wait() end
	loaded_waited = true
end

local function save_cfg() write_json(RADAR.cfg_file, cfg) end

local function cf_from(t)
	if type(t) ~= "table" or #t ~= 12 then return nil end
	for i = 1, 12 do if type(t[i]) ~= "number" then return nil end end
	return CFrame.new(table.unpack(t))
end

do
	local src = (boot and type(boot.cfg) == "table") and boot.cfg or read_json(RADAR.cfg_file)
	if type(src) == "table" then
		for k, v in pairs(src) do
			local cur = cfg[k]
			if cur ~= nil and type(cur) == type(v) then
				cfg[k] = v
			elseif (k == "base" or k == "safe") and type(v) == "table" then
				cfg[k] = v
			end
		end
	end
	-- filters from older versions (e.g. the old 5b default) are reset once; after that only the player changes them
	if type(src) ~= "table" or (tonumber(src.cfg_ver) or 0) < 2 then
		cfg.match_min, cfg.match_max, cfg.match_tier, cfg.sweep_min, cfg.sweep_max, cfg.sweep_tier = "0", "0", "any", "0", "0", "any"
	end
	cfg.cfg_ver = 2
	S.base_cf, S.safe_cf = cf_from(cfg.base), cf_from(cfg.safe)
end

-- income window: max "0" means no upper limit
local function amount_ok(income, min_s, max_s)
	local lo, hi = parse_amount(min_s) or 0, parse_amount(max_s) or 0
	if income < lo then return false end
	return hi <= 0 or income <= hi
end

-- compact value printer for logs and probes
local function ser(v, depth, maxd, maxn)
	depth, maxd, maxn = depth or 0, maxd or 3, maxn or 10
	local t = typeof(v)
	if t == "string" then return ("%q"):format(#v > 80 and (v:sub(1, 80) .. "...") or v) end
	if t == "number" or t == "boolean" or t == "nil" then return tostring(v) end
	if t == "Instance" then
		local ok, n = pcall(v.GetFullName, v)
		return ok and ("<" .. n .. ">") or "<instance>"
	end
	if t == "table" then
		if depth >= maxd then return "{...}" end
		local parts, n = {}, 0
		for k, x in pairs(v) do
			n += 1
			if n > maxn then parts[#parts + 1] = "..." break end
			parts[#parts + 1] = tostring(k) .. "=" .. ser(x, depth + 1, maxd, maxn)
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return tostring(v)
end

-- ===== world helpers =====
local BODY = { Head = true, HumanoidRootPart = true, Torso = true, UpperTorso = true, LowerTorso = true }

local function hrp()
	local c = lp.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function humanoid()
	local c = lp.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

local function char_ok()
	local h = humanoid()
	return h ~= nil and h.Health > 0 and hrp() ~= nil
end

local function pos_of(root)
	if not root then return nil end
	if root:IsA("BasePart") then return root.Position end
	if root:IsA("Model") then
		local ok, cf = pcall(root.GetPivot, root)
		return ok and cf.Position or nil
	end
	local h = root:FindFirstChild("Handle") or root:FindFirstChildWhichIsA("BasePart", true)
	return h and h:IsA("BasePart") and h.Position or nil
end

local function base_part_of(root)
	if not root then return nil end
	if root:IsA("BasePart") then return root end
	if root:IsA("Model") and root.PrimaryPart then return root.PrimaryPart end
	return root:FindFirstChildWhichIsA("BasePart", true)
end

local function prompt_pos(p)
	local par = p.Parent
	if par and par:IsA("BasePart") then return par.Position end
	if par and par:IsA("Attachment") then return par.WorldPosition end
	if par and par:IsA("Model") then return pos_of(par) end
	return nil
end

local function label_world_pos(lbl)
	local g = lbl:FindFirstAncestorWhichIsA("BillboardGui") or lbl:FindFirstAncestorWhichIsA("SurfaceGui")
	if g then
		local ad = g.Adornee
		if ad then
			if ad:IsA("BasePart") then return ad.Position end
			if ad:IsA("Attachment") then return ad.WorldPosition end
			if ad:IsA("Model") then return pos_of(ad) end
		end
		local par = g.Parent
		if par and par:IsA("BasePart") then return par.Position end
		if par and par:IsA("Attachment") then return par.WorldPosition end
	end
	local bp = lbl:FindFirstAncestorWhichIsA("BasePart")
	return bp and bp.Position or nil
end

local function nearest_container(label)
	local node = label.Parent
	while node and node ~= workspace do
		if node:IsA("BasePart") or node:IsA("Model") or node:IsA("Tool") then break end
		node = node.Parent
	end
	if not node or node == workspace then return nil end
	if node:IsA("BasePart") then
		local par = node.Parent
		if par and par ~= workspace and not Players:GetPlayerFromCharacter(par)
			and (par:IsA("Model") or par:IsA("Tool")) then
			node = par
		elseif par and Players:GetPlayerFromCharacter(par) and BODY[node.Name] then
			return nil
		end
	end
	if Players:GetPlayerFromCharacter(node) then return nil end
	return node
end

local function holder_of(root)
	local node = root.Parent
	while node and node ~= workspace and node ~= game do
		if node:IsA("Player") then return node end
		local pl = Players:GetPlayerFromCharacter(node)
		if pl then return pl end
		if node:IsA("Backpack") then return node.Parent end
		node = node.Parent
	end
end

local function is_in_base(inst)
	local curr = inst
	while curr and curr ~= workspace and curr ~= game do
		local n = curr.Name
		if n == "Plots" or n == "PlacedEggRenders" then return true end
		curr = curr.Parent
	end
	return false
end

-- ===== live index (TextLabels, ProximityPrompts, slot models) =====
local labels = setmetatable({}, { __mode = "k" })
local prompts = setmetatable({}, { __mode = "k" })
local slots = setmetatable({}, { __mode = "k" })
local index_ready = false

local function is_steal_prompt(p)
	if p.Name == GAME.prompt_name then return true end
	local ok, t = pcall(function() return p.ActionText:lower() end)
	return ok and t:find("steal", 1, true) ~= nil
end

local function track(inst)
	if inst:IsA("TextLabel") then
		labels[inst] = true
	elseif inst:IsA("ProximityPrompt") then
		prompts[inst] = true
	elseif inst:IsA("Model") and inst.Name:find(GAME.slot_marker, 1, true) then
		slots[inst] = true
	end
end

S.connections[#S.connections + 1] = workspace.DescendantAdded:Connect(track)
S.connections[#S.connections + 1] = workspace.DescendantRemoving:Connect(function(inst)
	labels[inst] = nil
	prompts[inst] = nil
	slots[inst] = nil
end)
task.spawn(function()
	local d = workspace:GetDescendants()
	for i = 1, #d do
		track(d[i])
		if i % 4000 == 0 then task.wait() end
	end
	index_ready = true
end)

-- "FirstAreaEgg_8325468403_5987816_Forest:Slot_004" -> zone record, zone text, slot number
local SLOT_ESC = (GAME.slot_marker:gsub("%p", "%%%0"))
local function parse_slot(model)
	local n = model.Name
	local ztxt = n:match("^[^_]+_%d+_%d+_(.-)" .. SLOT_ESC .. "%d+$") or n:match("_([^_:]+)" .. SLOT_ESC .. "%d+$")
	local slot_no = tonumber(n:match(SLOT_ESC .. "(%d+)$"))
	return zone_from_text(ztxt), ztxt, slot_no
end

local function nearest_slot(pos)
	local best, bd
	for m in pairs(slots) do
		if m.Parent then
			local p = pos_of(m)
			if p then
				local d = (p - pos).Magnitude
				if d <= GAME.slot_match_radius and (not bd or d < bd) then best, bd = m, d end
			end
		end
	end
	return best, bd
end

local function texts_under(inst, acc)
	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("TextLabel") and d.Text ~= "" then acc[#acc + 1] = d.Text end
	end
	if inst:IsA("TextLabel") and inst.Text ~= "" then acc[#acc + 1] = inst.Text end
end

local function texts_near(pos, radius, acc)
	for lbl in pairs(labels) do
		if lbl.Parent and lbl.Text ~= "" then
			local lp3 = label_world_pos(lbl)
			if lp3 and (lp3 - pos).Magnitude <= radius then acc[#acc + 1] = lbl.Text end
		end
	end
end

local function best_income(texts)
	local best
	for _, t in ipairs(texts) do
		local v = parse_income(t)
		if v and (not best or v > best) then best = v end
	end
	return best
end

local function first_mult(texts)
	for _, t in ipairs(texts) do
		local m = parse_mult(t)
		if m then return m end
	end
end

local near_cache = setmetatable({}, { __mode = "k" })

-- Field eggs: anchored on the verified CarryAreaEgg prompts.
local function collect_field_prompts()
	local out, seen_root = {}, {}
	for p in pairs(prompts) do
		if p.Parent and p:IsDescendantOf(workspace) and is_steal_prompt(p) and not is_in_base(p) then
			local pos = prompt_pos(p)
			if pos then
				local slot = nearest_slot(pos)
				local texts = {}
				local zone, ztxt, slot_no
				if slot then
					zone, ztxt, slot_no = parse_slot(slot)
					texts_under(slot, texts)
				end
				local par = p.Parent
				if par and (par:IsA("BasePart") or par:IsA("Attachment")) then texts_under(par, texts) end
				local income = best_income(texts)
				if not income then
					local c = near_cache[p]
					if not c or os.clock() - c.t > 4 then
						local acc = {}
						texts_near(pos, GAME.label_radius, acc)
						c = { t = os.clock(), texts = acc }
						near_cache[p] = c
					end
					for _, t in ipairs(c.texts) do texts[#texts + 1] = t end
					income = best_income(texts)
				end
				local hay = table.concat(texts, " ")
				local egg = match_egg(hay)
				if not zone and egg then zone = ZONE_BY_KEY[zk(egg.biome)] end
				local root = slot or p.Parent
				if root and not seen_root[root] then
					seen_root[root] = true
					out[#out + 1] = {
						root = root, prompt = p, pos = pos, zone = zone, zone_txt = ztxt, slot_no = slot_no,
						income = income, mult = first_mult(texts), egg = egg, text = hay:sub(1, 200),
						name = egg and egg.name or (slot and slot.Name or p.Parent.Name),
						key = p, field = true,
					}
				end
			end
		end
	end
	return out
end

-- Eggs carried by other players (needed for bat steals). Heuristic: income label under a character/backpack item.
local function collect_held()
	local found, out = {}, {}
	for inst in pairs(labels) do
		if inst.Parent and inst:IsDescendantOf(workspace) then
			local v = parse_income(inst.Text)
			if v then
				local root = nearest_container(inst)
				if root and not is_in_base(root) then
					local holder = holder_of(root)
					if holder and holder ~= lp then
						local e = found[root]
						if not e then
							e = { root = root, income = v, holder = holder, key = root }
							found[root] = e
							out[#out + 1] = e
						elseif v > e.income then
							e.income = v
						end
					end
				end
			end
		end
	end
	for _, e in ipairs(out) do
		local texts = { e.root.Name }
		texts_under(e.root, texts)
		e.text = table.concat(texts, " "):sub(1, 200)
		e.egg = match_egg(e.text)
		e.name = e.egg and e.egg.name or e.root.Name
		e.mult = first_mult(texts)
		e.pos = pos_of(e.root)
		if e.egg then e.zone = ZONE_BY_KEY[zk(e.egg.biome)] end
	end
	return out
end


local function net_child(name)
	local node = game
	for _, n in ipairs(GAME.net_root) do node = node and node:FindFirstChild(n) end
	return node and node:FindFirstChild(name) or nil
end

-- Server snapshot (VERIFIED): RF/EggWorld/AskFieldEggSnapshot() -> { Records = { {Uid, AssetCategory, AreaId, NestId, BoundsCFrame, Mutations...} }, ServerTime }
local snap = {
	list = {}, by_uid = {}, ts = 0, ok_once = false, err = nil, busy = false, total = 0,
	income = {}, income_n = 0, income_note = "not searched yet", income_started = false,
}

local function snap_pos(v)
	if typeof(v) == "CFrame" then return v.Position end
	if typeof(v) == "Vector3" then return v end
end

function snap.estimate(name)
	local hit = snap.income[zk(name)]
	return hit and hit.base or nil
end

function snap.fetch()
	local rf = net_child(GAME.rf_snapshot)
	if not (rf and rf:IsA("RemoteFunction")) then
		snap.err = "snapshot remote missing"
		return false
	end
	local done, ok, res = false, false, nil
	task.spawn(function()
		ok, res = pcall(function() return rf:InvokeServer() end)
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < 6 do task.wait(0.05) end
	if not done then
		snap.err = "snapshot timeout"
		return false
	end
	if not ok or type(res) ~= "table" or type(res.Records) ~= "table" then
		snap.err = "snapshot bad result: " .. ser(res, 0, 2, 4)
		return false
	end
	local list, by_uid = {}, {}
	for _, r in pairs(res.Records) do
		if type(r) == "table" and r.Uid and (r.State == nil or r.State == "Slot") then
			local name = tostring(r.AssetCategory or "?")
			local egg = match_egg(name)
			local zone = zone_from_text(r.AreaId) or (egg and ZONE_BY_KEY[zk(egg.biome)])
			local muts = {}
			if type(r.Mutations) == "table" then
				for _, m in ipairs(r.Mutations) do muts[#muts + 1] = tostring(m) end
			end
			local nat = r.BaseMutation and tostring(r.BaseMutation) or nil
			if nat then
				local have = false
				for _, m in ipairs(muts) do if m == nat then have = true end end
				if not have then table.insert(muts, 1, nat) end
			end
			local e = {
				natural = nat, uid = r.Uid, key = r.Uid, field = true, rec = r, name = name, egg = egg, zone = zone,
				zone_txt = r.AreaId, slot_no = tonumber(tostring(r.NestId or ""):match("%d+")),
				pos = snap_pos(r.BottomCFrame) or snap_pos(r.BoundsCFrame), muts = table.concat(muts, " + "),
				scale = tonumber(r.AssetScale) or tonumber(r.NestScale), income = snap.estimate(name), parasite = r.HasParasite,
			}
			e.est = e.income ~= nil
			e.text = (e.muts ~= "" and (e.muts .. " ") or "") .. name
			if e.pos then
				list[#list + 1] = e
				by_uid[e.uid] = e
			end
		end
	end
	snap.list, snap.by_uid, snap.ts, snap.ok_once, snap.err, snap.total = list, by_uid, os.clock(), true, nil, #list
	return true
end

function snap.present(e)
	if not e.uid then return e.prompt ~= nil and e.prompt.Parent ~= nil end
	if not snap.fetch() then return true end -- cannot verify, let the grab attempt decide
	return snap.by_uid[e.uid] ~= nil
end

local DATA_WORDS = { "pet", "egg", "asset", "income", "animal", "creature", "config", "data", "rarity", "mutation", "catalog", "stat", "monster" }
function snap.wanted(m)
	local p = m:GetFullName():lower()
	if p:find("networking", 1, true) or p:find("analytics", 1, true) or p:find("fastflags", 1, true) or p:find("abtests", 1, true) then
		return false
	end
	for _, w in ipairs(DATA_WORDS) do
		if p:find(w, 1, true) then return true end
	end
	return false
end

-- Looks through the game's own data modules for a per-pet table with an income-like number. Read-only.
function snap.discover()
	local names = {}
	for _, e in ipairs(EGG_DB) do names[zk(e.name)] = true end
	for _, e in ipairs(snap.list) do names[zk(e.name)] = true end
	local nodes, mods, found = 0, 0, 0
	local INC = { "income", "cash", "money", "persec", "earn", "yield", "mps", "production", "rate" }
	local function is_inc(k)
		local l = tostring(k):lower()
		for _, w in ipairs(INC) do
			if l:find(w, 1, true) then return true end
		end
		return false
	end
	local function walk(t, depth, visited, path)
		if depth > 5 or visited[t] or nodes > 20000 then return end
		visited[t] = true
		for k, v in pairs(t) do
			nodes += 1
			if type(v) == "table" then
				if type(k) == "string" and names[zk(k)] and not snap.income[zk(k)] then
					for fk, fv in pairs(v) do
						if type(fk) == "string" and type(fv) == "number" and is_inc(fk) then
							snap.income[zk(k)] = { base = fv, field = fk, src = path }
							found += 1
							break
						end
					end
				end
				walk(v, depth + 1, visited, path .. "." .. tostring(k))
			end
		end
	end
	for _, m in ipairs(game:GetService("ReplicatedStorage"):GetDescendants()) do
		if m:IsA("ModuleScript") and mods < 150 and snap.wanted(m) then
			mods += 1
			local ok, res = pcall(require, m)
			if ok and type(res) == "table" then pcall(walk, res, 0, {}, m.Name) end
		end
	end
	snap.income_n = found
	snap.income_note = ("scanned %d modules, %d pets with an income field"):format(mods, found)
	log("income discovery: %s", snap.income_note)
	for _, e in ipairs(snap.list) do
		e.income = snap.estimate(e.name)
		e.est = e.income ~= nil
	end
end

local function collect_field()
	if snap.ok_once then
		local out = {}
		for _, e in ipairs(snap.list) do out[#out + 1] = e end
		return out
	end
	return collect_field_prompts()
end

local function scan_eggs(with_held)
	local out = collect_field()
	if with_held then
		for _, e in ipairs(collect_held()) do
			if e.pos then out[#out + 1] = e end
		end
	end
	return out
end

local function wait_ready()
	wait_loaded()
	local t0 = os.clock()
	task.wait(RADAR.settle_min)
	local first
	while S.alive and os.clock() - t0 < RADAR.settle_max do
		if index_ready then
			if not first then
				if next(prompts) ~= nil then first = os.clock() end
			elseif os.clock() - first > 0.6 then
				break
			end
		end
		task.wait(0.15)
	end
end

-- ===== seen store (all servers scanned) =====
local seen = {}
do
	local d = (boot and type(boot.seen) == "table") and boot.seen or read_json(RADAR.seen_file)
	if type(d) == "table" then
		for i, e in ipairs(d) do
			if type(e) == "table" and type(e.job) == "string" and type(e.ts) == "number"
				and os.time() - e.ts < RADAR.ttl then
				seen[e.job .. "|" .. i] = e
			end
		end
	end
end

local function save_seen()
	local arr = {}
	for _, e in pairs(seen) do arr[#arr + 1] = e end
	write_json(RADAR.seen_file, arr)
end

local function scan_here()
	wait_loaded()
	for attempt = 1, 3 do
		if snap.fetch() then break end
		log("snapshot attempt %d failed: %s", attempt, tostring(snap.err))
		task.wait(1)
	end
	if not snap.income_started then
		snap.income_started = true
		task.spawn(snap.discover)
	end
	local eggs = scan_eggs(cfg.bat_holders)
	for k, e in pairs(seen) do
		if e.job == game.JobId or os.time() - e.ts > RADAR.ttl then seen[k] = nil end
	end
	local now = os.time()
	local players, maxp = #Players:GetPlayers(), Players.MaxPlayers
	for i, e in ipairs(eggs) do
		seen[game.JobId .. "|" .. i] = {
			job = game.JobId, name = e.name, income = e.income or 0, unknown_income = e.income == nil,
			mult = e.mult, est = e.est, muts = e.muts, scale = e.scale, rarity = e.egg and e.egg.rarity or nil, biome = e.zone and e.zone.name or (e.egg and e.egg.biome) or nil,
			gate = e.egg and e.egg.gate or nil, holder = e.holder and e.holder.Name or nil,
			text = (e.text or ""):sub(1, 160), players = players, maxPlayers = maxp, ts = now,
		}
	end
	S.live, S.live_ts = eggs, os.clock()
	return eggs
end

local function sort_rows(rows, mode)
	local h = hrp()
	local hp = h and h.Position
	table.sort(rows, function(a, b)
		if mode == "Nearest" and hp and a.pos and b.pos then
			return (a.pos - hp).Magnitude < (b.pos - hp).Magnitude
		elseif mode == "Rarity" then
			local ra, rb = TIERS[a.rarity or (a.egg and a.egg.rarity) or ""] or 0, TIERS[b.rarity or (b.egg and b.egg.rarity) or ""] or 0
			if ra ~= rb then return ra > rb end
		elseif mode == "Newest" and a.ts and b.ts and a.ts ~= b.ts then
			return a.ts > b.ts
		elseif mode == "Zone" then
			local za, zb = a.zone and a.zone.idx or 99, b.zone and b.zone.idx or 99
			if za ~= zb then return za < zb end
		end
		local ia, ib = a.income or 0, b.income or 0
		if ia ~= ib then return ia > ib end
		return (a.ts or 0) > (b.ts or 0)
	end)
	return rows
end

local function row_passes(income, unknown, rarity, muts)
	local limited = (parse_amount(cfg.match_min) or 0) > 0 or (parse_amount(cfg.match_max) or 0) > 0
	if unknown then
		if limited and not cfg.show_unknown then return false end
	elseif not amount_ok(income or 0, cfg.match_min, cfg.match_max) then
		return false
	end
	if cfg.only_mut and (muts == nil or muts == "") then return false end
	return tier_ok(rarity, cfg.match_tier) or (rarity == nil and cfg.match_tier == "any")
end

local function build_rows()
	local rows, now = {}, os.time()
	for _, e in pairs(seen) do
		if now - e.ts <= RADAR.ttl and e.job ~= game.JobId and row_passes(e.income, e.unknown_income, e.rarity, e.muts) then
			rows[#rows + 1] = e
		end
	end
	return sort_rows(rows, cfg.sort == "Nearest" and "Value" or cfg.sort)
end

local function stats_text()
	local rows = build_rows()
	local servers, best = {}, 0
	for _, r in ipairs(rows) do
		servers[r.job] = true
		if (r.income or 0) > best then best = r.income end
	end
	local n = 0
	for _ in pairs(servers) do n += 1 end
	return ("%d eggs / %d servers | scanned %d | best %s/s | steals %d ok %d fail"):format(
		#rows, n, tonumber(cfg.scanned) or 0, fmt(best), S.stats.ok, S.stats.fail)
end

-- ===== server hopping =====
local visited = (boot and type(boot.visited) == "table" and boot.visited) or read_json(RADAR.visited_file) or {}
local pool = {}
if boot and type(boot.pool) == "table" then
	for _, id in ipairs(boot.pool) do
		if type(id) == "string" then pool[#pool + 1] = id end
	end
end
local pool_busy = false
local hop_result = "idle"

local function mark_visited(id)
	visited[id] = os.time()
	for k, t in pairs(visited) do
		if type(t) ~= "number" or os.time() - t > 3600 then visited[k] = nil end
	end
end

local function http_get(url)
	local req = request or http_request
	if req then
		local ok, r = pcall(req, { Url = url, Method = "GET" })
		if ok and r and r.StatusCode == 200 and type(r.Body) == "string" then return r.Body end
	end
	local ok, body = pcall(function() return game:HttpGet(url) end)
	if ok and type(body) == "string" then return body end
end

local function fetch_servers(order)
	local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=%s&excludeFullGames=true&limit=100")
		:format(game.PlaceId, order)
	local body = http_get(url)
	if not body then return nil, "no body" end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, body)
	if ok and type(data) == "table" and type(data.data) == "table" then return data.data end
	return nil, "decode failed"
end

local function refill_pool()
	if pool_busy then return 0 end
	pool_busy = true
	local results, pending, errors = {}, 2, {}
	for _, order in ipairs({ "Asc", "Desc" }) do
		task.spawn(function()
			local ok, list, err = pcall(fetch_servers, order)
			if ok and list then
				for _, s in ipairs(list) do results[#results + 1] = s end
			else
				errors[#errors + 1] = tostring(list or err or "nil")
			end
			pending -= 1
		end)
	end
	local t0 = os.clock()
	while pending > 0 and os.clock() - t0 < 10 do task.wait(0.05) end
	local have, fresh = {}, {}
	for _, id in ipairs(pool) do have[id] = true end
	for _, s in ipairs(results) do
		if type(s) == "table" and type(s.id) == "string" and s.id ~= game.JobId and not visited[s.id] and not have[s.id]
			and type(s.playing) == "number" and type(s.maxPlayers) == "number" and s.playing < s.maxPlayers then
			fresh[#fresh + 1] = s.id
			have[s.id] = true
		end
	end
	for i = #fresh, 2, -1 do
		local j = math.random(i)
		fresh[i], fresh[j] = fresh[j], fresh[i]
	end
	for _, id in ipairs(fresh) do pool[#pool + 1] = id end
	if #errors > 0 then log("refill_pool errors: %s", table.concat(errors, ", ")) end
	log("refill_pool: +%d servers (pool=%d)", #fresh, #pool)
	pool_busy = false
	return #fresh
end

local function take_from_pool()
	while #pool > 0 do
		local id = table.remove(pool, 1)
		if id ~= game.JobId and not visited[id] then return id end
	end
end

local function boot_blob()
	local seen_arr = {}
	for _, e in pairs(seen) do
		if #seen_arr < 120 then seen_arr[#seen_arr + 1] = e end
	end
	local p = {}
	for i = 1, math.min(#pool, RADAR.pool_keep) do p[i] = pool[i] end
	return HttpService:JSONEncode({ cfg = cfg, pool = p, visited = visited, seen = seen_arr })
end

local function boot_blob_compact()
	local p = {}
	for i = 1, math.min(#pool, 20) do p[i] = pool[i] end
	local v, n = {}, 0
	for k, t in pairs(visited) do
		if n >= 100 then break end
		v[k] = t
		n += 1
	end
	return HttpService:JSONEncode({ cfg = cfg, pool = p, visited = v })
end

local function resume_url()
	return cfg.self_url ~= "" and cfg.self_url or RADAR.self_url
end

local queued = false
local function queue_resume()
	if typeof(queue_on_teleport) ~= "function" then
		if not queued then
			log("queue_on_teleport unavailable - hop will not re-execute")
			queued = true
		end
		return
	end
	if has_fs then
		if not pcall(writefile, RADAR.boot_file, boot_blob()) then
			log("writefile failed for boot blob")
			return
		end
		if queued then return end
		local ok = pcall(queue_on_teleport, ([[local g=(getgenv and getgenv()) or _G
local ok,d=pcall(function() return game:GetService("HttpService"):JSONDecode(readfile("%s")) end)
if ok then g.RADAR_BOOT=d end
local s
if isfile and isfile("%s") then s=readfile("%s") end
loadstring(s or game:HttpGet("%s"))()]]):format(RADAR.boot_file, RADAR.src_file, RADAR.src_file, resume_url()))
		if ok then queued = true else log("queue_on_teleport (fs) failed") end
	else
		if queued then return end
		local blob = boot_blob_compact():gsub("%]==%]", "] ==]")
		local ok = pcall(queue_on_teleport, ([[local g=(getgenv and getgenv()) or _G
g.RADAR_BOOT=game:GetService("HttpService"):JSONDecode([==[%s]==])
loadstring(game:HttpGet("%s"))()]]):format(blob, resume_url()))
		if ok then queued = true else log("queue_on_teleport (inline) failed") end
	end
end

local function persist_all()
	save_cfg()
	save_seen()
	write_json(RADAR.visited_file, visited)
	queue_resume()
end

S.connections[#S.connections + 1] = TeleportService.TeleportInitFailed:Connect(function(player, result)
	if player ~= lp then return end
	if hop_result == "pending" then
		hop_result = (result == Enum.TeleportResult.Flooded) and "flooded" or "failed"
	end
	log("Teleport failed: %s", tostring(result))
end)

local function hop()
	if hop_result == "pending" then return false end
	local id = take_from_pool()
	if not id then
		ui.status("Fetching servers")
		refill_pool()
		id = take_from_pool()
	end
	if not id then
		ui.status("No servers returned, retrying")
		log("hop: no servers after refill")
		return false
	end
	if #pool < RADAR.pool_target and not pool_busy then task.spawn(refill_pool) end
	mark_visited(game.JobId)
	mark_visited(id)
	persist_all()
	ui.status("Hopping to " .. id:sub(1, 8))
	hop_result = "pending"
	local ok, err = pcall(TeleportService.TeleportToPlaceInstance, TeleportService, game.PlaceId, id, lp)
	if not ok then
		hop_result = "idle"
		log("Teleport call error: %s", tostring(err))
		return false
	end
	return true
end

local function wait_teleport()
	local t0 = os.clock()
	while S.alive and hop_result == "pending" and os.clock() - t0 < RADAR.hop_wait do task.wait(0.1) end
	local r = hop_result == "pending" and "timeout" or hop_result
	hop_result = "idle"
	return r
end

local function join_job(job)
	if type(job) ~= "string" or job == "" then return false end
	if job == game.JobId then notify("You are already in that server") return false end
	if hop_result == "pending" then return false end
	mark_visited(job)
	persist_all()
	ui.status("Joining " .. job:sub(1, 8))
	hop_result = "pending"
	local ok, err = pcall(TeleportService.TeleportToPlaceInstance, TeleportService, game.PlaceId, job, lp)
	if not ok then
		hop_result = "idle"
		log("Join error: %s", tostring(err))
		return false
	end
	return true
end

-- ===== remotes (read-only listeners + optional call capture) =====
local spy = { installed = false, hooked = false }

local function spy_record(self_inst, method, args)
	if not (S.alive and cfg.log_remotes) then return end
	local ok, name = pcall(function() return self_inst.Name end)
	if not ok or not GAME.spy_names[name] then return end
	local parts = {}
	for i = 1, args.n do parts[#parts + 1] = ser(args[i]) end
	log("SPY %s:%s(%s)", tostring(name), method, table.concat(parts, ", "))
end

local function spy_install()
	if spy.installed then return end
	spy.installed = true
	if typeof(hookmetamethod) ~= "function" or typeof(getnamecallmethod) ~= "function" then
		log("remote capture unavailable (hookmetamethod/getnamecallmethod missing)")
		return
	end
	local old
	local ok, err = pcall(function()
		old = hookmetamethod(game, "__namecall", function(self_inst, ...)
			local method = getnamecallmethod()
			if S.alive and cfg.log_remotes and (method == "FireServer" or method == "InvokeServer") then
				local args = table.pack(...)
				task.spawn(spy_record, self_inst, method, args)
			end
			return old(self_inst, ...)
		end)
	end)
	spy.hooked = ok and old ~= nil
	log("remote capture hook: %s", spy.hooked and "installed (pass-through)" or ("failed: " .. tostring(err)))
end

local function watch_events()
	for _, name in ipairs(GAME.re_watch) do
		local re = net_child(name)
		if re and re:IsA("RemoteEvent") then
			S.connections[#S.connections + 1] = re.OnClientEvent:Connect(function(...)
				snap.ts = 0
				local a1 = ...
				if name:find("FieldEggCarry", 1, true) and type(a1) == "table" then
					-- VERIFIED shape (log): {IsCarrying=bool, Uid=, AssetCategory=, RunBackWakeDelayRequired=, AreaId=}
					S.carry = { on = a1.IsCarrying == true, uid = a1.Uid, cat = a1.AssetCategory, ts = os.clock() }
				elseif name:find("FieldEggGone", 1, true) and type(a1) == "string" then
					S.gone[a1] = os.clock()
				end
				ui.dirty()
				if cfg.log_remotes then
					local parts = {}
					for i = 1, select("#", ...) do parts[#parts + 1] = ser((select(i, ...))) end
					log("EVT %s(%s)", name:match("[^/]+$") or name, table.concat(parts, ", "))
				end
			end)
		end
	end
end

-- ===== carry detection =====
local rp = RaycastParams.new()
rp.FilterType = Enum.RaycastFilterType.Exclude

local function is_weapon(t)
	local n = t.Name:lower():gsub("%s*%[.-%]", "")
	if cfg.weapon ~= "" then return n:find(cfg.weapon:lower(), 1, true) ~= nil end
	if match_egg(n) then return false end
	for _, w in ipairs(GAME.weapon_words) do
		if n:find("%f[%a]" .. w .. "%f[%A]") then return true end
	end
	return false
end

local function snapshot()
	local s = {}
	local c = lp.Character
	if c then
		for _, i in ipairs(c:GetChildren()) do s[i] = true end
	end
	local bp = lp:FindFirstChildOfClass("Backpack")
	if bp then
		for _, i in ipairs(bp:GetChildren()) do s[i] = true end
	end
	return s
end

local function looks_like_egg(inst)
	if match_egg(inst.Name) or inst.Name:lower():find("egg", 1, true) then return true end
	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("TextLabel") and parse_income(d.Text) then return true end
	end
	return false
end

local function carried_item(baseline)
	local function scan(container)
		if not container then return nil end
		for _, i in ipairs(container:GetChildren()) do
			if not baseline[i] then
				if i:IsA("Tool") then
					if not is_weapon(i) then return i end
				elseif (i:IsA("Model") or i:IsA("Accessory")) and looks_like_egg(i) then
					return i
				end
			end
		end
	end
	return scan(lp.Character) or scan(lp:FindFirstChildOfClass("Backpack"))
end

local function held_label()
	local c = lp.Character
	if not c then return false end
	for _, d in ipairs(c:GetDescendants()) do
		if d:IsA("TextLabel") and parse_income(d.Text) then
			local bp = d:FindFirstAncestorWhichIsA("BasePart")
			if not (bp and BODY[bp.Name]) then return true end
		end
	end
	return false
end

-- strong signals only unless a prompt is passed (grab verification may also accept "prompt consumed")
local function holding(baseline, prompt)
	if S.carry.on then return true end -- FieldEggCarry event (server-authoritative)
	if carried_item(baseline) then return true end
	if held_label() then return true end
	if prompt and not prompt.Parent then return true end
	return false
end

-- ===== movement =====
local function ground_cf(p)
	rp.FilterDescendantsInstances = { lp.Character }
	local hit = workspace:Raycast(p + Vector3.new(0, 12, 0), Vector3.new(0, -80, 0), rp)
	return CFrame.new((hit and hit.Position or p) + Vector3.new(0, GAME.hover + 0.5, 0))
end

local function move_to(cf)
	local h = hrp()
	if not h then return false end
	if cfg.move_mode == "tween" then
		local dist = (h.Position - cf.Position).Magnitude
		local dur = math.max(0.05, dist / math.max(20, num(cfg.tween_speed, 150)))
		local done = false
		local tw = TweenService:Create(h, TweenInfo.new(dur, Enum.EasingStyle.Linear), { CFrame = cf })
		tw.Completed:Connect(function() done = true end)
		tw:Play()
		local t0 = os.clock()
		while not done and not S.abort and os.clock() - t0 < dur + 1 do task.wait() end
		if S.abort then pcall(function() tw:Cancel() end) end
	else
		h.CFrame = cf
	end
	h.AssemblyLinearVelocity = Vector3.zero
	return true
end

local function go(cf)
	for _ = 1, 3 do
		if not move_to(cf) then return false end
		task.wait(0.06)
		local h = hrp()
		if h and (h.Position - cf.Position).Magnitude < 14 then return true end
	end
	return false
end

local function fire_prompt(p)
	if not (p and p.Parent) then return false end
	local hold, los = p.HoldDuration, p.RequiresLineOfSight
	pcall(function()
		p.Enabled = true
		p.HoldDuration = 0
		p.RequiresLineOfSight = false
	end)
	local ok = false
	if typeof(fireproximityprompt) == "function" then ok = pcall(fireproximityprompt, p) end
	if not ok then
		ok = pcall(function()
			p:InputHoldBegin()
			task.wait(math.max(0.1, hold + 0.1))
			p:InputHoldEnd()
		end)
	end
	pcall(function()
		p.HoldDuration = hold
		p.RequiresLineOfSight = los
	end)
	return ok
end

local function fresh_prompt(e, radius)
	local p = e.prompt
	if p and p.Parent then return p end
	local best, bd
	for q in pairs(prompts) do
		if q.Parent and is_steal_prompt(q) then
			local pp = prompt_pos(q)
			if pp and e.pos then
				local d = (pp - e.pos).Magnitude
				if d <= radius and (not bd or d < bd) then best, bd = q, d end
			end
		end
	end
	return best
end

local function grab(e, baseline, strict)
	local function got(p)
		-- strict: the server must report THIS egg (FieldEggCarry Uid) as carried
		if strict and e.uid then return S.carry.on and S.carry.uid == e.uid end
		return holding(baseline, p)
	end
	for attempt = 1, GAME.grab_tries do
		if S.abort or not S.alive or not char_ok() then return false end
		local p = fresh_prompt(e, GAME.prompt_radius) or fresh_prompt(e, GAME.prompt_radius * 2)
		if not p then
			log("grab: no prompt near %s (try %d)", tostring(e.name), attempt)
			task.wait(0.2)
		else
			local at = prompt_pos(p) or e.pos
			if not go(CFrame.new(at + Vector3.new(0, GAME.hover, 0))) then return false end
			task.wait(0.1)
			local fired = fire_prompt(p)
			if wait_until(function() return got(p) end, 1.4) then
				S.held_tool = carried_item(baseline)
				log("grab ok: %s try=%d fired=%s item=%s", tostring(e.name), attempt, tostring(fired),
					S.held_tool and S.held_tool.Name or "(no tool - label/prompt signal)")
				return true
			end
			log("grab miss: %s try=%d fired=%s hold=%.2f", tostring(e.name), attempt, tostring(fired), p.HoldDuration)
			if cfg.try_remote_carry and e.uid then
				local rf = net_child(GAME.rf_carry)
				if rf and rf:IsA("RemoteFunction") then
					local ok, res = pcall(function() return rf:InvokeServer(e.uid) end)
					log("carry rf(uid) ok=%s res=%s", tostring(ok), ser(res))
					if wait_until(function() return got(nil) end, 1.0) then
						S.held_tool = carried_item(baseline)
						return true
					end
				end
			end
			e.pos = prompt_pos(p) or e.pos
		end
	end
	if e.key then S.skip[e.key] = os.clock() + 30 end
	return false
end

-- ===== drop / re-equip / deliver =====
local function enabled_prompt_set()
	local set = {}
	for q in pairs(prompts) do
		if q.Parent and is_steal_prompt(q) then set[q] = true end
	end
	return set
end

local function do_drop(baseline)
	local function gone() return wait_until(function() return not holding(baseline) end, 1.0) end
	local rf = net_child(GAME.rf_drop)
	if rf and rf:IsA("RemoteFunction") then
		for _, mode in ipairs(GAME.drop_arg_modes) do
			local tool = S.held_tool or carried_item(baseline)
			local args = (mode == "tool" and tool) and { tool } or {}
			local ok, res = pcall(function() return rf:InvokeServer(table.unpack(args)) end)
			log("drop rf mode=%s ok=%s res=%s", mode, tostring(ok), ser(res))
			if gone() then return true end
		end
	else
		log("drop: remote %s not found", GAME.rf_drop)
	end
	local hum = humanoid()
	if hum and pcall(hum.UnequipTools, hum) and gone() then return true end
	return false
end

local function regrab(baseline, before)
	for _ = 1, 3 do
		local h = hrp()
		if not h then return false end
		local target, td
		for q in pairs(prompts) do
			if q.Parent and is_steal_prompt(q) then
				local pp = prompt_pos(q)
				if pp then
					local d = (pp - h.Position).Magnitude
					local is_new = before and not before[q]
					if d <= 30 and (is_new or not before) and (not td or d < td) then target, td = q, d end
				end
			end
		end
		if not target then
			for q in pairs(prompts) do
				if q.Parent and is_steal_prompt(q) then
					local pp = prompt_pos(q)
					local d = pp and (pp - h.Position).Magnitude
					if d and d <= 30 and (not td or d < td) then target, td = q, d end
				end
			end
		end
		if target then
			local pp = prompt_pos(target)
			if pp and (pp - h.Position).Magnitude > 9 then go(CFrame.new(pp + Vector3.new(0, GAME.hover, 0))) end
			fire_prompt(target)
		else
			local bp = lp:FindFirstChildOfClass("Backpack")
			local item = S.held_tool
			if not (item and item.Parent == bp) then
				item = nil
				if bp then
					for _, t in ipairs(bp:GetChildren()) do
						if t:IsA("Tool") and not baseline[t] and not is_weapon(t) then item = t break end
					end
				end
			end
			local hum = humanoid()
			if item and hum then pcall(hum.EquipTool, hum, item) end
		end
		if wait_until(function() return holding(baseline) end, 0.6) then
			S.held_tool = carried_item(baseline) or S.held_tool
			return true
		end
	end
	return false
end

local function drop_and_regrab(baseline)
	local before = enabled_prompt_set()
	if not do_drop(baseline) then return false, "drop not confirmed" end
	task.wait(GAME.drop_wait)
	if not regrab(baseline, before) then return false, "dropped egg not re-grabbed" end
	return true
end

-- egg > N quick steps > safe zone (drop + re-equip) > base
local function deliver(baseline)
	if not (S.safe_cf and S.base_cf) then
		if not holding(baseline) then return false, "egg lost before route check" end
		notify("Set base + safe zone in the Steal panel. Holding the egg for now.")
		return true, "held without route"
	end
	local h = hrp()
	if not h then return false, "no character" end
	local from, to = h.Position, S.safe_cf.Position
	local n = math.clamp(math.floor(num(cfg.steps, 3)), 1, 8)
	for i = 1, n do
		if S.abort or not char_ok() then return false, "aborted or died" end
		local target = (i == n) and S.safe_cf or ground_cf(from:Lerp(to, i / n))
		if not go(target) then return false, "move failed at step " .. i end
		task.wait(GAME.step_wait)
		if i < n and cfg.drop_each_step then
			local ok, why = drop_and_regrab(baseline)
			if not ok then log("step %d drop/regrab: %s (continuing)", i, why) end
		end
	end
	local ok, why = drop_and_regrab(baseline)
	if not ok then log("safe zone drop/regrab: %s (continuing)", why) end
	if S.abort or not char_ok() then return false, "aborted or died" end
	if not go(S.base_cf) then return false, "move to base failed" end
	local uid = S.carry.uid
	if uid and wait_until(function() return S.gone[uid] ~= nil end, 4) then
		log("delivered: FieldEggGone(%s)", tostring(uid))
		return true
	end
	if not holding(baseline) then return false, "egg not held on arrival at base" end
	log("at base, no FieldEggGone for %s within 4s (still carrying)", tostring(uid))
	return true
end

-- ===== bat steal from a holder =====
local function equip_weapon()
	local function scan(container)
		if container then
			for _, t in ipairs(container:GetChildren()) do
				if t:IsA("Tool") and is_weapon(t) then return t end
			end
		end
	end
	local t = scan(lp.Character) or scan(lp:FindFirstChildOfClass("Backpack"))
	if not t then return nil end
	local hum = humanoid()
	if hum and t.Parent ~= lp.Character then hum:EquipTool(t) end
	return t
end

local function steal_from_holder(egg)
	local target = egg.holder
	local baseline = snapshot()
	local t0 = os.clock()
	while S.alive and not S.abort and os.clock() - t0 < GAME.bat_timeout do
		if not char_ok() then return false, "you died" end
		local tc = target.Character
		local th = tc and tc:FindFirstChild("HumanoidRootPart")
		if not th then return false, "holder left" end
		local weapon = equip_weapon()
		if not weapon then
			notify("No weapon found in your inventory (set the name in Settings > Weapon)")
			return false, "no weapon"
		end
		local free
		for _, e in ipairs(scan_eggs(false)) do
			if e.pos and (e.pos - th.Position).Magnitude < 60 and (e.income or 0) >= (egg.income or 0) * 0.5 then
				free = e
				break
			end
		end
		if free then
			if grab(free, baseline) then return deliver(baseline) end
		else
			move_to(th.CFrame * CFrame.new(0, 0, 3))
			pcall(function() weapon:Activate() end)
		end
		task.wait(0.15)
	end
	return false, "timeout"
end

-- ===== matching, ping, single steal =====
local function find_match(eggs)
	local min_inc = parse_amount(cfg.match_min) or 0
	local h = hrp()
	local best, best_score
	for _, e in ipairs(eggs) do
		local blocked = S.skip[e.key] and S.skip[e.key] > os.clock()
		local dist = (h and e.pos) and (e.pos - h.Position).Magnitude or 9999
		local value_ok = (e.income ~= nil and amount_ok(e.income, cfg.match_min, cfg.match_max))
			or (e.income == nil and min_inc == 0 and (parse_amount(cfg.match_max) or 0) == 0)
		if cfg.only_mut and not (e.muts and e.muts ~= "") then value_ok = false end
		if e.holder ~= lp and not blocked and dist > 8 and value_ok
			and tier_ok(e.egg and e.egg.rarity, cfg.match_tier)
			and (not e.holder or cfg.bat_holders) then
			local score = e.income or 1
			if e.holder then score = score * 0.6 end
			score = score / (1 + dist / 200)
			if not best_score or score > best_score then best, best_score = e, score end
		end
	end
	return best
end

local function ping(egg)
	S.stats.matches += 1
	local label = egg.egg and ("%s (%s, %s)"):format(egg.egg.name, egg.egg.rarity, egg.egg.biome) or tostring(egg.name or "egg")
	local msg = ("%s %s/s %s | players %d/%d"):format(
		label, fmt(egg.income), egg.holder and ("held by " .. egg.holder.Name) or "on the ground",
		#Players:GetPlayers(), Players.MaxPlayers)
	S.pings[#S.pings + 1] = {
		job = game.JobId, name = egg.name, income = egg.income or 0, rarity = egg.egg and egg.egg.rarity, mult = egg.mult,
		biome = egg.zone and egg.zone.name, holder = egg.holder and egg.holder.Name, players = #Players:GetPlayers(),
		maxPlayers = Players.MaxPlayers, ts = os.time(),
	}
	if #S.pings > 40 then table.remove(S.pings, 1) end
	if not cfg.ping then return end
	notify(msg)
	ui.status("MATCH: " .. msg)
	log("MATCH %s", msg)
	local req = request or http_request
	if cfg.webhook ~= "" and req then
		pcall(req, {
			Url = cfg.webhook, Method = "POST", Headers = { ["Content-Type"] = "application/json" },
			Body = HttpService:JSONEncode({
				content = ("Egg %s %s/s | %s | PlaceId %d | JobId %s"):format(
					tostring(egg.name), fmt(egg.income), egg.holder and ("held by " .. egg.holder.Name) or "free", game.PlaceId, game.JobId),
				allowed_mentions = { parse = {} },
			}),
		})
	end
end

local function run_steal(egg)
	if S.busy then return false end
	S.busy, S.abort = true, false
	local ok, res, why = pcall(function()
		if egg.holder and egg.holder ~= lp then
			ui.status("Batting " .. egg.holder.Name)
			return steal_from_holder(egg)
		end
		ui.status(("Stealing %s %s/s"):format(tostring(egg.name), fmt(egg.income)))
		local baseline = snapshot()
		-- pre-grab (as seen in a third-party script): take the egg nearest to you first, then jump to the wanted egg.
		-- UNVERIFIED mechanics: every step is logged so the result shows what the server accepts.
		if cfg.pregrab and egg.uid and snap.ok_once then
			local h, near, bd = hrp(), nil, nil
			for _, o in ipairs(snap.list) do
				if o.uid ~= egg.uid and o.pos and h and not (S.skip[o.key] and S.skip[o.key] > os.clock()) then
					local d = (o.pos - h.Position).Magnitude
					if not bd or d < bd then near, bd = o, d end
				end
			end
			if near and grab(near, baseline) then
				log("pregrab: holding %s (%s), jumping to %s", tostring(near.name), tostring(near.uid), tostring(egg.name))
				if grab(egg, baseline, true) then
					return deliver(baseline)
				end
				log("pregrab: target not accepted while carrying, dropping and retrying clean")
				do_drop(baseline)
				task.wait(0.3)
				if not grab(egg, baseline, true) then return false, "grab failed after pregrab" end
				return deliver(baseline)
			end
			log("pregrab skipped (no nearby egg could be grabbed), grabbing target directly")
		end
		if not grab(egg, baseline) then return false, "grab failed" end
		return deliver(baseline)
	end)
	S.busy = false
	if not ok then
		S.stats.fail += 1
		log("Steal error: %s", tostring(res))
		return false
	end
	if res then
		S.stats.ok += 1
		S.stats.value += egg.income or 0
		log("Stole %s %s/s", tostring(egg.name), fmt(egg.income))
	else
		S.stats.fail += 1
		log("Steal failed: %s", tostring(why or "unknown"))
	end
	ui.dirty()
	return res and true or false
end

-- ===== zone sweep: Forest -> Tundra =====
local function zone_enabled(z)
	if cfg.sweep_zones == "all" then return true end
	for name in cfg.sweep_zones:gmatch("[^,]+") do
		if zk(name) == z.key then return true end
	end
	return false
end

local function set_zone_enabled(z, on)
	local set = {}
	for _, zz in ipairs(ZONES) do set[zz.key] = zone_enabled(zz) end
	set[z.key] = on
	local list, all = {}, true
	for _, zz in ipairs(ZONES) do
		if set[zz.key] then list[#list + 1] = zz.name else all = false end
	end
	cfg.sweep_zones = all and "all" or table.concat(list, ",")
	save_cfg()
end

local function sweep_pass(e)
	if S.skip[e.key] and S.skip[e.key] > os.clock() then return false end
	local min_inc = parse_amount(cfg.sweep_min) or 0
	if e.income == nil then
		if not cfg.sweep_unknown then return false end
	elseif not amount_ok(e.income, cfg.sweep_min, cfg.sweep_max) then
		return false
	end
	if cfg.only_mut and not (e.muts and e.muts ~= "") then return false end
	if cfg.sweep_tier ~= "any" then
		if e.egg then
			if not tier_ok(e.egg.rarity, cfg.sweep_tier) then return false end
		elseif not cfg.sweep_unknown then
			return false
		end
	end
	return true
end

local function zone_anchor(z)
	local node = workspace
	for _, n in ipairs(GAME.areas_path) do node = node and node:FindFirstChild(n) end
	if not node then return nil end
	for _, c in ipairs(node:GetChildren()) do
		local k = zk(c.Name)
		if k == z.key or (#k >= 4 and k:find(z.key, 1, true)) then
			local p
			if c:IsA("BasePart") then
				p = c.Position
			elseif c:IsA("Model") then
				p = pos_of(c)
			else
				local sum, n = Vector3.zero, 0
				for _, d in ipairs(c:GetDescendants()) do
					if d:IsA("BasePart") and n < 200 then
						sum += d.Position
						n += 1
					end
				end
				if n > 0 then p = sum / n end
			end
			if p then return ground_cf(p) end
		end
	end
	return nil
end

local function sweep_order_list(list)
	local h = hrp()
	local hp = h and h.Position
	table.sort(list, function(a, b)
		if cfg.sweep_order == "Nearest" and hp and a.pos and b.pos then
			return (a.pos - hp).Magnitude < (b.pos - hp).Magnitude
		end
		return (a.income or 0) > (b.income or 0)
	end)
	return list
end

local function sweep_once()
	local done, fails = 0, 0
	local function run_list(list, label)
		for i, e in ipairs(list) do
			if S.abort or not S.alive then return end
			if sweep_pass(e) and snap.present(e) then
				S.sweep_info = ("%s  %d/%d  ok %d  fail %d"):format(label, i, #list, S.stats.ok, S.stats.fail)
				ui.dirty()
				ui.status("Sweep " .. S.sweep_info)
				local before = S.stats.ok
				run_steal(e)
				if S.stats.ok > before then done += 1 else fails += 1 end
				S.skip[e.key] = os.clock() + 20
			end
		end
	end
	if cfg.sweep_order ~= "Zone" then
		wait_ready()
		local list = {}
		for _, e in ipairs(scan_eggs(false)) do
			if (not e.zone or zone_enabled(e.zone)) and sweep_pass(e) then list[#list + 1] = e end
		end
		run_list(sweep_order_list(list), "All zones")
		return done, fails
	end
	for _, z in ipairs(ZONES) do
		if S.abort or not S.alive then break end
		if zone_enabled(z) then
			local function in_zone()
				local list = {}
				for _, e in ipairs(scan_eggs(false)) do
					if e.zone == z and sweep_pass(e) then list[#list + 1] = e end
				end
				return list
			end
			local list = in_zone()
			if #list == 0 then
				local anchor = zone_anchor(z)
				if anchor and char_ok() then
					ui.status("Sweep: moving to " .. z.name)
					go(anchor)
					local t0 = os.clock()
					while S.alive and not S.abort and os.clock() - t0 < GAME.zone_load_wait and #in_zone() == 0 do
						task.wait(0.3)
					end
					list = in_zone()
				else
					log("sweep: no eggs loaded for %s and no area anchor", z.name)
				end
			end
			run_list(sweep_order_list(list), z.name)
		end
	end
	if not S.abort and S.alive then
		local rest = {}
		for _, e in ipairs(scan_eggs(false)) do
			if not e.zone and sweep_pass(e) then rest[#rest + 1] = e end
		end
		run_list(sweep_order_list(rest), "Other")
	end
	return done, fails
end

local function sweep_start()
	if S.sweeping or S.busy then return end
	if not (S.safe_cf and S.base_cf) then
		notify("Set base + safe zone first (Steal panel > Route)")
		return
	end
	S.sweeping, S.abort = true, false
	task.spawn(function()
		repeat
			local ok, done, fails = pcall(sweep_once)
			if not ok then
				log("sweep error: %s", tostring(done))
				break
			end
			log("sweep pass done: stole %d, failed %d", done or 0, fails or 0)
			ui.status(("Sweep pass done: %d stolen, %d failed"):format(done or 0, fails or 0))
			if cfg.sweep_loop and S.alive and not S.abort then task.wait(3) end
		until not (cfg.sweep_loop and S.alive and not S.abort)
		S.sweeping = false
		S.sweep_info = ""
		ui.dirty()
	end)
end

local function stop_all()
	cfg.scan_on, cfg.auto_steal = false, false
	S.abort = true
	save_cfg()
	ui.sync()
	ui.status("Stopped")
end

-- ===== hop-scan loop =====
local function handle_matches(eggs)
	for _ = 1, 5 do
		local hit = find_match(eggs)
		if not hit then return true end
		ping(hit)
		if not cfg.auto_steal then
			cfg.scan_on = false
			save_cfg()
			ui.sync()
			ui.status("Match found. Scanning paused, you are in the server.")
			return false
		end
		local stole = run_steal(hit)
		S.skip[hit.key] = os.clock() + 30
		if stole and cfg.pause_after_steal then
			cfg.scan_on = false
			save_cfg()
			ui.sync()
			ui.status("Stole an egg. Scanning paused so it stays with you.")
			return false
		end
		eggs = scan_here()
	end
	return true
end

local function scan_loop()
	S.running.scan = true
	local scanned_here = false
	queue_resume()
	if #pool < RADAR.pool_target and not pool_busy then task.spawn(refill_pool) end
	while S.alive and cfg.scan_on do
		if not scanned_here then
			wait_loaded()
			task.wait(RADAR.settle_min)
			if not (S.alive and cfg.scan_on) then break end
			wait_until(char_ok, 8)
			local eggs = scan_here()
			scanned_here = true
			cfg.scanned = (tonumber(cfg.scanned) or 0) + 1
			task.spawn(function() save_seen() save_cfg() end)
			ui.dirty()
			ui.status(("%d eggs here"):format(#eggs))
			log("scan %s: %d eggs", game.JobId:sub(1, 8), #eggs)
			if not handle_matches(eggs) then break end
			if not (S.alive and cfg.scan_on) then break end
		end
		if hop() then
			local r = wait_teleport()
			log("hop -> %s", r)
			if r == "flooded" then
				ui.status("Teleport flooded, cooling down")
				task.wait(12)
			elseif r == "failed" then
				task.wait(2)
			end
		else
			if hop_result == "pending" then hop_result = "idle" end
			task.wait(1.5)
		end
	end
	S.running.scan = false
end

-- ===== probes: copy real game data so values can be verified =====
local function probe_world()
	local out = {}
	local function add(f, ...)
		out[#out + 1] = (select("#", ...) > 0) and f:format(...) or f
	end
	add("== radar %s probe %s | place %d | job %s ==", RADAR.version, os.date("%Y-%m-%d %H:%M:%S"), game.PlaceId, game.JobId)

	for _, n in ipairs({ GAME.rf_drop, GAME.rf_carry, GAME.rf_snapshot, GAME.rf_live }) do
		local r = net_child(n)
		add("remote %s: %s", n, r and r.ClassName or "MISSING")
	end

	do
		local zc, samples = {}, {}
		for _, e in ipairs(snap.list) do
			local zn = e.zone and e.zone.name or tostring(e.zone_txt)
			zc[zn] = (zc[zn] or 0) + 1
			if #samples < 6 then samples[#samples + 1] = ("%s/%s/%s est=%s"):format(e.name, zn, e.muts ~= "" and e.muts or "-", tostring(e.income)) end
		end
		local parts = {}
		for k, v in pairs(zc) do parts[#parts + 1] = k .. "=" .. v end
		add("SNAPSHOT ok=%s total=%d err=%s | per zone: %s", tostring(snap.ok_once), snap.total, tostring(snap.err), table.concat(parts, ", "))
		add("   samples: %s", table.concat(samples, " ; "))
		add("   income discovery: %s", snap.income_note)
	end

	local c = 0
	for p in pairs(prompts) do
		if p.Parent and is_steal_prompt(p) then
			c += 1
			if c > 40 then add("... more prompts omitted") break end
			local pos = prompt_pos(p)
			local slot, sd
			if pos then slot, sd = nearest_slot(pos) end
			add("PROMPT %s | action=%q object=%q hold=%.2f maxdist=%.1f los=%s enabled=%s | pos=%s | slot=%s (%.1f studs)",
				p:GetFullName(), p.ActionText, p.ObjectText, p.HoldDuration, p.MaxActivationDistance,
				tostring(p.RequiresLineOfSight), tostring(p.Enabled), tostring(pos), slot and slot.Name or "none", sd or -1)
			local par = p.Parent
			if par then
				local attrs = {}
				for k, v in pairs(par:GetAttributes()) do attrs[#attrs + 1] = k .. "=" .. ser(v) end
				add("   parent=%s class=%s attrs=[%s]", par.Name, par.ClassName, table.concat(attrs, ", "))
				local acc = {}
				texts_under(par, acc)
				if pos then texts_near(pos, GAME.label_radius, acc) end
				local shown = {}
				for i = 1, math.min(#acc, 8) do shown[i] = ("%q"):format(acc[i]) end
				add("   labels within %d studs / under part: %s", GAME.label_radius, table.concat(shown, " | "))
			end
		end
	end
	add("steal prompts found: %d", c)

	local sc = 0
	for m in pairs(slots) do
		sc += 1
		if sc > 40 then add("... more slots omitted") break end
		local z, ztxt, no = parse_slot(m)
		add("SLOT %s | zone=%s (txt=%s) slot=%s | pos=%s", m.Name, z and z.name or "UNMAPPED", tostring(ztxt), tostring(no), tostring(pos_of(m)))
		local kids = {}
		for i, d in ipairs(m:GetDescendants()) do
			if i > 14 then kids[#kids + 1] = "..." break end
			kids[#kids + 1] = d.ClassName .. ":" .. d.Name
		end
		add("   contents: %s", table.concat(kids, ", "))
		local acc = {}
		texts_under(m, acc)
		local shown = {}
		for i = 1, math.min(#acc, 8) do shown[i] = ("%q"):format(acc[i]) end
		add("   labels: %s", table.concat(shown, " | "))
	end
	add("slot models found: %d", sc)

	local areas = workspace
	for _, n in ipairs(GAME.areas_path) do areas = areas and areas:FindFirstChild(n) end
	if areas then
		for i, a in ipairs(areas:GetChildren()) do
			if i > 40 then add("... more areas omitted") break end
			local p
			if a:IsA("BasePart") then p = a.Position elseif a:IsA("Model") then p = pos_of(a) end
			local bp = base_part_of(a)
			add("AREA %s | %s | pos=%s | firstpart=%s | children=%d", a.Name, a.ClassName, tostring(p), bp and tostring(bp.Position) or "-", #a:GetChildren())
		end
	else
		add("workspace.%s: MISSING", table.concat(GAME.areas_path, "."))
	end

	local sz = 0
	for lbl in pairs(labels) do
		if lbl.Parent and lbl.Text:upper():find("SAFE", 1, true) then
			sz += 1
			if sz > 8 then break end
			add("SAFE label %s | text=%q | pos=%s", lbl:GetFullName(), lbl.Text, tostring(label_world_pos(lbl)))
		end
	end

	local plots = workspace:FindFirstChild("Plots")
	if plots then
		for i, pl in ipairs(plots:GetChildren()) do
			if i > 10 then break end
			local attrs = {}
			for k, v in pairs(pl:GetAttributes()) do attrs[#attrs + 1] = k .. "=" .. ser(v) end
			local kids = {}
			for j, d in ipairs(pl:GetChildren()) do
				if j > 10 then kids[#kids + 1] = "..." break end
				kids[#kids + 1] = d.ClassName .. ":" .. d.Name
			end
			add("PLOT %s | pos=%s | attrs=[%s] | children=%s", pl.Name, tostring(pos_of(pl)), table.concat(attrs, ", "), table.concat(kids, ", "))
		end
	end

	local h = hrp()
	add("PLAYER pos=%s", h and tostring(h.Position) or "no character")
	local items = {}
	if lp.Character then
		for _, i in ipairs(lp.Character:GetChildren()) do
			if i:IsA("Tool") or i:IsA("Model") or i:IsA("Accessory") then items[#items + 1] = i.ClassName .. ":" .. i.Name end
		end
	end
	add("character items (hold an egg when probing): %s", table.concat(items, ", "))
	local bp = lp:FindFirstChildOfClass("Backpack")
	local bitems = {}
	if bp then
		for _, i in ipairs(bp:GetChildren()) do bitems[#bitems + 1] = i.ClassName .. ":" .. i.Name end
	end
	add("backpack: %s", table.concat(bitems, ", "))

	local text = table.concat(out, "\n")
	local copied = copy_text(text)
	if has_fs then pcall(writefile, RADAR.probe_file, text) end
	log("probe: %d lines, clipboard=%s, file=%s", #out, tostring(copied), has_fs and RADAR.probe_file or "n/a")
	notify(copied and "Probe copied. Paste it to Yumi." or "Probe saved to " .. RADAR.probe_file)
	return text
end

local function probe_snapshots()
	local out = {}
	for _, n in ipairs({ GAME.rf_snapshot, GAME.rf_live }) do
		local rf = net_child(n)
		if not (rf and rf:IsA("RemoteFunction")) then
			out[#out + 1] = n .. " -> missing"
		else
			local ok, res = pcall(function() return rf:InvokeServer() end)
			out[#out + 1] = ("%s -> ok=%s result=%s"):format(n, tostring(ok), ser(res, 0, 5, 30))
		end
	end
	local text = table.concat(out, "\n")
	local copied = copy_text(text)
	log("snapshot probe: clipboard=%s | %s", tostring(copied), text:sub(1, 300))
	notify(copied and "Snapshot probe copied. Paste it to Yumi." or "Snapshot probe logged")
	return text
end

snap.probe_modules = function()
	local out = {}
	local function add(f, ...) out[#out + 1] = (select("#", ...) > 0) and f:format(...) or f end
	add("== data module probe %s | job %s ==", RADAR.version, game.JobId)
	snap.discover()
	add("income discovery: %s", snap.income_note)
	for k, v in pairs(snap.income) do add("HIT %s base=%s field=%s src=%s", k, tostring(v.base), tostring(v.field), tostring(v.src)) end
	local n = 0
	for _, m in ipairs(game:GetService("ReplicatedStorage"):GetDescendants()) do
		if m:IsA("ModuleScript") and snap.wanted(m) then
			n += 1
			if n > 60 then add("... more modules omitted") break end
			local ok, res = pcall(require, m)
			local keys = {}
			if ok and type(res) == "table" then
				for k in pairs(res) do
					if #keys < 8 then keys[#keys + 1] = tostring(k) end
				end
			end
			add("MODULE %s | require=%s | type=%s | keys=%s", m:GetFullName(), tostring(ok), ok and type(res) or tostring(res), table.concat(keys, ","))
		end
	end
	local shown = 0
	for _, e in ipairs(snap.list) do
		if shown >= 4 then break end
		shown += 1
		local k = zk(e.name)
		for _, m in ipairs(game:GetService("ReplicatedStorage"):GetDescendants()) do
			if m:IsA("ModuleScript") and snap.wanted(m) then
				local ok, res = pcall(require, m)
				if ok and type(res) == "table" then
					for key, v in pairs(res) do
						if type(key) == "string" and zk(key) == k and type(v) == "table" then
							add("ENTRY %s in %s = %s", e.name, m:GetFullName(), ser(v, 0, 3, 24))
						end
					end
				end
			end
		end
	end
	local text = table.concat(out, "\n")
	local copied = copy_text(text)
	if has_fs then pcall(writefile, RADAR.probe_file .. ".modules.txt", text) end
	log("module probe: %d lines, clipboard=%s", #out, tostring(copied))
	notify(copied and "Module probe copied. Paste it to Yumi." or "Module probe logged")
	return text
end

local function find_safe_zone()
	local h = hrp()
	local best, bd
	for lbl in pairs(labels) do
		if lbl.Parent and lbl.Text:upper():find("SAFE ZONE", 1, true) then
			local p = label_world_pos(lbl)
			if p then
				local d = h and (p - h.Position).Magnitude or 0
				if not bd or d < bd then best, bd = p, d end
			end
		end
	end
	if not best then
		log("safe zone label not found, using hint from captured log (unverified)")
		return ground_cf(GAME.safe_hint)
	end
	return ground_cf(best)
end

-- ===== UI =====
local C = {
	panel = Color3.fromRGB(30, 27, 52), row = Color3.fromRGB(46, 44, 68), row_edge = Color3.fromRGB(78, 74, 108),
	head1 = Color3.fromRGB(176, 146, 255), head2 = Color3.fromRGB(112, 82, 232), accent = Color3.fromRGB(160, 124, 255),
	green = Color3.fromRGB(62, 196, 88), red = Color3.fromRGB(214, 62, 62), orange = Color3.fromRGB(240, 152, 40),
	grey = Color3.fromRGB(84, 88, 114), money = Color3.fromRGB(92, 235, 110), mult = Color3.fromRGB(255, 206, 60),
	dim = Color3.fromRGB(180, 180, 208), white = Color3.new(1, 1, 1), blue = Color3.fromRGB(70, 120, 230),
}

local function mk(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end

local function corner(o, r) return mk("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o) end
local function stroke(o, col, th, tr) return mk("UIStroke", { Color = col, Thickness = th or 1, Transparency = tr or 0 }, o) end
local function tween(o, goal, t) TweenService:Create(o, TweenInfo.new(t or 0.15, Enum.EasingStyle.Quad), goal):Play() end

local function label(parent, props)
	local d = {
		BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.white,
		Text = "", TextXAlignment = Enum.TextXAlignment.Left,
	}
	for k, v in pairs(props) do d[k] = v end
	return mk("TextLabel", d, parent)
end

local function button(parent, text, bg, props, fn)
	local d = {
		Text = text, BackgroundColor3 = bg, TextColor3 = C.white, Font = Enum.Font.GothamBold,
		TextSize = 13, AutoButtonColor = true, BorderSizePixel = 0,
	}
	for k, v in pairs(props or {}) do d[k] = v end
	local b = mk("TextButton", d, parent)
	corner(b, 6)
	if fn then b.MouseButton1Click:Connect(fn) end
	return b
end

local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1280, 720)
local FW = math.clamp(math.floor(vp.X * 0.32), 300, 420)
local FH = math.clamp(math.floor(vp.Y * 0.80), 280, 470)
if vp.X < vp.Y then FW = math.max(280, vp.X - 16) end

local gui = mk("ScreenGui", { Name = "EggRadar", ResetOnSpawn = false, DisplayOrder = 999, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, nil)

-- drag manager (one global handler)
local drag = { target = nil, from = nil, start = nil }
local function make_draggable(handle, target)
	handle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			drag.target, drag.from, drag.start = target, input.Position, target.Position
			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End and drag.target == target then drag.target = nil end
			end)
		end
	end)
end
S.connections[#S.connections + 1] = UserInputService.InputChanged:Connect(function(input)
	if drag.target and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local d = input.Position - drag.from
		local s = drag.start
		drag.target.Position = UDim2.new(s.X.Scale, s.X.Offset + d.X, s.Y.Scale, s.Y.Offset + d.Y)
	end
end)

local panels = {}
local SORTS = { "Value", "Nearest", "Rarity", "Zone", "Newest" }

local function make_panel(title, z, pos, size, with_sort)
	local P = {}
	P.frame = mk("Frame", {
		Size = size, Position = pos, BackgroundColor3 = C.panel, BorderSizePixel = 0, Active = true,
		Visible = false, ClipsDescendants = true, ZIndex = z,
	}, gui)
	corner(P.frame, 10)
	stroke(P.frame, C.accent, 2, 0.1)
	P.bg = mk("ImageLabel", {
		Size = UDim2.fromScale(1.16, 1.16), Position = UDim2.fromScale(-0.08, -0.08), BackgroundTransparency = 1,
		ImageTransparency = 0.8, ScaleType = Enum.ScaleType.Crop, Visible = false,
	}, P.frame)
	P.glow = mk("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.white, BackgroundTransparency = 0.82, BorderSizePixel = 0 }, P.frame)
	P.glow_grad = mk("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(70, 40, 140)), ColorSequenceKeypoint.new(1, Color3.fromRGB(20, 18, 44)),
		}), Rotation = 90,
	}, P.glow)
	P.head = mk("Frame", { Size = UDim2.new(1, 0, 0, 42), BackgroundColor3 = C.white, BorderSizePixel = 0 }, P.frame)
	P.head_grad = mk("UIGradient", { Color = ColorSequence.new(C.head1, C.head2), Rotation = 0 }, P.head)
	local t = label(P.head, {
		Text = title, Size = UDim2.new(1, -140, 1, 0), Position = UDim2.fromOffset(12, 0), TextSize = 20,
		Font = Enum.Font.GothamBlack,
	})
	mk("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 1.4, Transparency = 0.35 }, t)
	if with_sort then
		P.sort = button(P.head, cfg.sort, C.orange, {
			Size = UDim2.fromOffset(66, 28), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -44, 0.5, 0),
		}, function()
			local idx = 1
			for i, o in ipairs(SORTS) do if o == cfg.sort then idx = i end end
			cfg.sort = SORTS[idx % #SORTS + 1]
			save_cfg()
			for _, pp in ipairs(panels) do if pp.sort then pp.sort.Text = cfg.sort end end
			ui.dirty()
		end)
	end
	P.gear = button(P.head, "SET", C.head2, {
		Size = UDim2.fromOffset(34, 28), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -6, 0.5, 0), TextSize = 11,
	})
	make_draggable(P.head, P.frame)
	panels[#panels + 1] = P
	return P
end

-- ===== list builder (Steal + Settings pages) =====
local togglers = {}
local function new_list(parent, props)
	local d = {
		BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4, ScrollBarImageColor3 = C.accent,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}
	for k, v in pairs(props) do d[k] = v end
	local sf = mk("ScrollingFrame", d, parent)
	mk("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, sf)
	mk("UIPadding", { PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 8) }, sf)
	local L = { sf = sf, n = 0 }
	function L.order()
		L.n += 1
		return L.n
	end
	return L
end

local function item(L, h)
	local f = mk("Frame", { Size = UDim2.new(1, 0, 0, h or 32), BackgroundColor3 = C.row, BorderSizePixel = 0, LayoutOrder = L.order() }, L.sf)
	corner(f, 6)
	return f
end

local function add_section(L, text)
	return label(L.sf, { Text = text, Size = UDim2.new(1, 0, 0, 22), TextColor3 = C.accent, TextSize = 13, LayoutOrder = L.order() })
end

local function add_note(L, text)
	return label(L.sf, {
		Text = text, Size = UDim2.new(1, -4, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true,
		TextColor3 = C.dim, Font = Enum.Font.Gotham, TextSize = 12, LayoutOrder = L.order(),
	})
end

local function add_button(L, text, color, fn)
	local b = button(L.sf, text, color, { Size = UDim2.new(1, 0, 0, 32), LayoutOrder = L.order() }, fn)
	return b
end

local function add_toggle(L, text, key, on_change)
	local f = item(L, 32)
	label(f, { Text = text, Size = UDim2.new(1, -64, 1, 0), Position = UDim2.fromOffset(10, 0) })
	local pill = mk("Frame", {
		Size = UDim2.fromOffset(40, 20), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0),
		BackgroundColor3 = C.grey, BorderSizePixel = 0,
	}, f)
	corner(pill, 10)
	local knob = mk("Frame", { Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(2, 2), BackgroundColor3 = C.white, BorderSizePixel = 0 }, pill)
	corner(knob, 8)
	local function refresh(animate)
		local on = cfg[key] and true or false
		local pc = on and C.green or C.grey
		local kp = on and UDim2.fromOffset(22, 2) or UDim2.fromOffset(2, 2)
		if animate then
			tween(pill, { BackgroundColor3 = pc })
			tween(knob, { Position = kp })
		else
			pill.BackgroundColor3, knob.Position = pc, kp
		end
	end
	local hit = mk("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "" }, f)
	hit.MouseButton1Click:Connect(function()
		cfg[key] = not cfg[key]
		refresh(true)
		save_cfg()
		if on_change then on_change(cfg[key]) end
	end)
	togglers[#togglers + 1] = refresh
	refresh(false)
end

local function add_cycle(L, text, key, options, on_change, display)
	local f = item(L, 32)
	label(f, { Text = text, Size = UDim2.new(0.55, 0, 1, 0), Position = UDim2.fromOffset(10, 0) })
	local val = label(f, {
		Size = UDim2.new(0.45, -10, 1, 0), Position = UDim2.fromScale(0.55, 0), TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = C.accent,
	})
	local function refresh()
		local v = cfg[key]
		val.Text = tostring(display and display(v) or v)
	end
	local hit = mk("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "" }, f)
	hit.MouseButton1Click:Connect(function()
		local idx = 0
		for i, o in ipairs(options) do
			if tostring(o) == tostring(cfg[key]) then idx = i end
		end
		local nxt = options[idx % #options + 1]
		cfg[key] = (type(cfg[key]) == "number") and tonumber(nxt) or nxt
		refresh()
		save_cfg()
		if on_change then on_change() end
	end)
	refresh()
	return refresh
end

local function add_input(L, text, key, on_change)
	local f = item(L, 32)
	label(f, { Text = text, Size = UDim2.new(0.45, 0, 1, 0), Position = UDim2.fromOffset(10, 0), TextWrapped = true, TextSize = 12 })
	local tb = mk("TextBox", {
		Size = UDim2.new(0.55, -10, 0, 24), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -6, 0.5, 0),
		Text = tostring(cfg[key]), BackgroundColor3 = Color3.fromRGB(26, 22, 44), TextColor3 = C.white,
		Font = Enum.Font.Gotham, TextSize = 12, ClearTextOnFocus = false, PlaceholderText = "(empty)",
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, f)
	corner(tb, 5)
	tb.FocusLost:Connect(function()
		cfg[key] = tb.Text
		save_cfg()
		if on_change then on_change() end
	end)
end

-- ===== result rows (shared by Finder and Steal) =====
local function make_pool(container, base_order)
	local pool = { rows = {} }
	local function build()
		local r = {}
		r.frame = mk("Frame", {
			Size = UDim2.new(1, -2, 0, 62), BackgroundColor3 = C.row, BorderSizePixel = 0, Visible = false,
			LayoutOrder = base_order + #pool.rows,
		}, container)
		corner(r.frame, 7)
		stroke(r.frame, C.row_edge, 1, 0.3)
		r.icon = mk("Frame", { Size = UDim2.fromOffset(46, 46), Position = UDim2.fromOffset(8, 8), BackgroundColor3 = C.grey, BorderSizePixel = 0 }, r.frame)
		corner(r.icon, 7)
		r.ini = label(r.icon, { Size = UDim2.fromScale(1, 1), TextSize = 22, TextXAlignment = Enum.TextXAlignment.Center, Font = Enum.Font.GothamBlack })
		mk("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 1.2, Transparency = 0.4 }, r.ini)
		r.name = label(r.frame, {
			Position = UDim2.fromOffset(62, 3), Size = UDim2.new(1, -146, 0, 20), TextSize = 15, TextTruncate = Enum.TextTruncate.AtEnd,
		})
		r.val = label(r.frame, { Position = UDim2.fromOffset(62, 22), Size = UDim2.new(1, -146, 0, 20), TextSize = 14, RichText = true })
		r.meta = label(r.frame, {
			Position = UDim2.fromOffset(62, 42), Size = UDim2.new(1, -146, 0, 16), TextSize = 11, Font = Enum.Font.GothamMedium,
			TextColor3 = C.dim, TextTruncate = Enum.TextTruncate.AtEnd,
		})
		r.btn = button(r.frame, "...", C.grey, {
			Size = UDim2.fromOffset(72, 34), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0),
		}, function()
			if r.act then r.act() end
		end)
		pool.rows[#pool.rows + 1] = r
		return r
	end
	function pool.get(i)
		return pool.rows[i] or build()
	end
	function pool.render(items, kind, name_by_tier)
		local n = math.min(#items, RADAR.max_rows)
		for i = 1, n do
			local d = items[i]
			local r = pool.get(i)
			local rarity = d.rarity or (d.egg and d.egg.rarity)
			local col = TIER_COLOR[rarity or ""] or Color3.fromRGB(116, 112, 150)
			local nm = ((d.muts and d.muts ~= "") and (d.muts .. " ") or "") .. tostring(d.name or "Egg")
			r.icon.BackgroundColor3 = col
			r.ini.Text = tostring(d.name or "E"):sub(1, 1):upper()
			r.ini.TextColor3 = C.white
			r.name.Text = nm
			r.name.TextColor3 = name_by_tier and col or C.white
			local unknown = d.unknown_income or d.income == nil
			local val = unknown and "$?/s" or ("%s$%s/s"):format(d.est and "~" or "", fmt(d.income))
			local rich = ('<font color="#5CEB6E">%s</font>'):format(val)
			if d.mult then rich ..= ('  <font color="#FFCE3C">x%.2f</font>'):format(d.mult) end
			r.val.Text = rich
			local zone = (d.zone and d.zone.name) or d.biome or "?"
			if kind == "here" then
				local who = d.holder and ("held by " .. (type(d.holder) == "string" and d.holder or d.holder.Name)) or "free"
				r.meta.Text = ("%s | %s | %s%s"):format(zone, rarity or "unknown", who, d.scale and ((" | size x%.2f"):format(d.scale)) or "")
				local gone
				if d.uid then gone = snap.ok_once and not snap.by_uid[d.uid] else gone = d.prompt and not d.prompt.Parent end
				if gone then
					r.btn.Text, r.btn.BackgroundColor3 = "GONE", C.grey
					r.act = nil
				elseif d.holder then
					r.btn.Text, r.btn.BackgroundColor3 = "BAT", C.red
					r.act = function() if not S.busy then task.spawn(run_steal, d) end end
				else
					r.btn.Text, r.btn.BackgroundColor3 = "STEAL", C.green
					r.act = function()
						if S.busy or S.sweeping then notify("Busy - stop the sweep first") return end
						if not (S.safe_cf and S.base_cf) then notify("Set base + safe zone first (Steal panel > Route)") return end
						task.spawn(run_steal, d)
					end
				end
			else
				r.meta.Text = ("%s | %s | %s/%s | %s ago"):format(zone, rarity or "unknown", tostring(d.players or "?"),
					tostring(d.maxPlayers or "?"), age_text(os.time() - (d.ts or os.time())))
				if d.job == game.JobId then
					r.btn.Text, r.btn.BackgroundColor3 = "HERE", C.grey
					r.act = nil
				else
					r.btn.Text, r.btn.BackgroundColor3 = "JOIN", C.orange
					r.act = function() task.spawn(join_job, d.job) end
				end
			end
			r.frame.Visible = true
		end
		for i = n + 1, #pool.rows do
			pool.rows[i].frame.Visible = false
			pool.rows[i].act = nil
		end
		return n
	end
	return pool
end

-- ===== Finder panel =====
local finder = make_panel("Egg Finder", 2, UDim2.new(0.155, 0, 0.12, 0), UDim2.fromOffset(FW, FH), true)
local F = {}
do
	local fr = finder.frame
	local TABS = { "Here", "Servers", "Pings" }
	F.tab_btn = {}
	local tabw = (FW - 16 - 8) / 3
	for i, name in ipairs(TABS) do
		F.tab_btn[name] = button(fr, name, C.grey, {
			Size = UDim2.fromOffset(tabw, 30), Position = UDim2.fromOffset(8 + (i - 1) * (tabw + 4), 48),
		}, function()
			cfg.finder_tab = name
			save_cfg()
			ui.dirty()
		end)
	end
	local cw = (FW - 16 - 12) / 4
	local function cpos(i) return UDim2.fromOffset(8 + (i - 1) * (cw + 4), 82) end
	F.min = mk("TextBox", {
		Size = UDim2.fromOffset(cw, 30), Position = cpos(1), BackgroundColor3 = C.grey, TextColor3 = C.white,
		Font = Enum.Font.GothamBold, TextSize = 12, ClearTextOnFocus = true, Text = "", BorderSizePixel = 0,
	}, fr)
	corner(F.min, 6)
	local function min_text()
		local lo, hi = tostring(cfg.match_min):upper(), tostring(cfg.match_max)
		F.min.Text = ((parse_amount(hi) or 0) > 0) and ("%s-%s/s"):format(lo, hi:upper()) or ("Min %s/s"):format(lo)
	end
	F.min_refresh = min_text
	F.min.FocusLost:Connect(function()
		local t = F.min.Text:gsub("%s", ""):gsub("/[sS]$", "")
		if t == "" then
			-- untouched, keep the current value
		elseif t == "0" then
			cfg.match_min, cfg.match_max = "0", "0"
			save_cfg()
		elseif parse_amount(t) then
			cfg.match_min = t:lower()
			save_cfg()
		elseif t:sub(1, 1) == "<" and parse_amount(t:sub(2)) then
			cfg.match_max = t:sub(2):lower()
			save_cfg()
		else
			local a, b = t:match("^([%w%.]+)%-([%w%.]+)$")
			if a and (a == "0" or parse_amount(a)) and parse_amount(b) then
				cfg.match_min, cfg.match_max = a:lower(), b:lower()
				save_cfg()
			else
				notify("Use 5b (min), <1b (max), 0-1b (range), 0 (reset)")
			end
		end
		min_text()
		ui.dirty()
	end)
	min_text()
	F.tier = button(fr, "", C.grey, { Size = UDim2.fromOffset(cw, 30), Position = cpos(2), TextSize = 12 }, function()
		local idx = 1
		for i, o in ipairs(TIER_OPTIONS) do if o == cfg.match_tier then idx = i end end
		cfg.match_tier = TIER_OPTIONS[idx % #TIER_OPTIONS + 1]
		save_cfg()
		ui.dirty()
	end)
	F.scan = button(fr, "Hop scan", C.grey, { Size = UDim2.fromOffset(cw, 30), Position = cpos(3), TextSize = 12 }, function()
		cfg.scan_on = not cfg.scan_on
		save_cfg()
		if cfg.scan_on and not S.running.scan then
			queue_resume()
			task.spawn(scan_loop)
		end
		ui.sync()
	end)
	F.auto = button(fr, "Auto steal", C.grey, { Size = UDim2.fromOffset(cw, 30), Position = cpos(4), TextSize = 12 }, function()
		cfg.auto_steal = not cfg.auto_steal
		save_cfg()
		ui.sync()
	end)
	local list = new_list(fr, { Position = UDim2.fromOffset(8, 118), Size = UDim2.new(1, -16, 1, -146) })
	F.list = list
	F.pool = make_pool(list.sf, 1)
	F.empty = label(list.sf, {
		Text = "", Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true, Font = Enum.Font.Gotham,
		TextColor3 = C.dim, TextSize = 12, LayoutOrder = 0, Visible = false,
	})
	F.dot = mk("Frame", { Size = UDim2.fromOffset(8, 8), Position = UDim2.new(0, 12, 1, -15), BackgroundColor3 = C.green, BorderSizePixel = 0 }, fr)
	corner(F.dot, 4)
	label(fr, { Text = "Live", Size = UDim2.fromOffset(40, 20), Position = UDim2.new(0, 24, 1, -21), TextSize = 11, TextColor3 = C.dim })
	F.status = label(fr, {
		Text = "Starting", Size = UDim2.new(1, -170, 0, 20), Position = UDim2.new(0, 62, 1, -21), TextSize = 11,
		Font = Enum.Font.GothamMedium, TextColor3 = C.dim, TextTruncate = Enum.TextTruncate.AtEnd,
	})
	F.count = label(fr, {
		Text = "0 eggs", Size = UDim2.fromOffset(90, 20), AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 1, -21),
		TextSize = 11, TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = C.dim,
	})
end

-- ===== Steal panel =====
local steal = make_panel("Steal Panel", 3, UDim2.new(1, -(FW + 44), 0.12, 0), UDim2.fromOffset(FW, FH), true)
local T = {}
do
	local L = new_list(steal.frame, { Position = UDim2.fromOffset(8, 48), Size = UDim2.new(1, -16, 1, -56) })
	T.L = L
	local top = item(L, 34)
	T.auto = button(top, "", C.green, { Size = UDim2.new(0.5, -3, 1, 0), TextSize = 12 }, function()
		cfg.auto_steal = not cfg.auto_steal
		save_cfg()
		ui.sync()
	end)
	T.loop = button(top, "", C.grey, { Size = UDim2.new(0.5, -3, 1, 0), Position = UDim2.fromScale(0.5, 0), AnchorPoint = Vector2.new(0, 0), TextSize = 12 }, function()
		cfg.sweep_loop = not cfg.sweep_loop
		save_cfg()
		ui.sync()
	end)
	top.BackgroundTransparency = 1

	local big = item(L, 40)
	big.BackgroundTransparency = 1
	T.go = button(big, "STEAL ALL   Forest > Tundra", C.accent, { Size = UDim2.new(0.72, -3, 1, 0), TextSize = 14 }, function()
		if S.sweeping then notify("Sweep already running") return end
		sweep_start()
		ui.sync()
	end)
	T.stop = button(big, "STOP", C.red, { Size = UDim2.new(0.28, -3, 1, 0), Position = UDim2.fromScale(0.72, 0), TextSize = 14 }, function()
		S.abort = true
		ui.status("Stopping after the current step")
		ui.sync()
	end)
	T.info = add_note(L, "Idle")

	add_section(L, "SWEEP FILTER")
	add_input(L, "Min $/s (0 = all)", "sweep_min")
	add_input(L, "Max $/s (0 = no limit)", "sweep_max")
	add_toggle(L, "Only mutated eggs (Golden/Silver/...)", "only_mut", function() ui.dirty() end)
	add_cycle(L, "Min rarity", "sweep_tier", TIER_OPTIONS, nil, function(v) return v == "any" and "Any" or v end)
	add_cycle(L, "Steal order", "sweep_order", { "Zone", "Value", "Nearest" })
	add_toggle(L, "Include eggs with unreadable $/s", "sweep_unknown")

	add_section(L, "ROUTE  (egg > steps > safe zone > base)")
	T.route = add_note(L, "")
	function T.refresh_route()
		T.route.Text = ("Base: %s   |   Safe zone: %s"):format(S.base_cf and "set" or "NOT SET", S.safe_cf and "set" or "NOT SET")
	end
	add_button(L, "Set base here", C.blue, function()
		local h = hrp()
		if not h then return end
		S.base_cf = h.CFrame
		cfg.base = { S.base_cf:GetComponents() }
		save_cfg()
		T.refresh_route()
		notify("Base saved")
	end)
	add_button(L, "Set safe zone here (stand beside it)", C.blue, function()
		local h = hrp()
		if not h then return end
		S.safe_cf = h.CFrame
		cfg.safe = { S.safe_cf:GetComponents() }
		save_cfg()
		T.refresh_route()
		notify("Safe zone saved")
	end)
	add_button(L, "Find the SAFE ZONE sign automatically", C.grey, function()
		local cf = find_safe_zone()
		if not cf then notify("No SAFE ZONE text found here. Set it by hand.") return end
		S.safe_cf = cf
		cfg.safe = { cf:GetComponents() }
		save_cfg()
		T.refresh_route()
		notify("Safe zone set from the sign")
	end)
	add_button(L, "Go to base", C.grey, function()
		if S.base_cf then move_to(S.base_cf) else notify("Set your base first") end
	end)
	add_cycle(L, "Quick steps to safe zone", "steps", { "1", "2", "3", "4", "5", "6", "8" })
	add_toggle(L, "Drop + re-equip at every step", "drop_each_step")
	add_cycle(L, "Move mode", "move_mode", { "tp", "tween" }, nil, function(v) return v == "tp" and "Teleport" or "Tween" end)

	add_section(L, "ZONES  (tap to include)")
	local grid = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = L.order() }, L.sf)
	mk("UIGridLayout", { CellSize = UDim2.new(0.5, -3, 0, 28), CellPadding = UDim2.fromOffset(4, 4), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
	T.chips = {}
	for i, z in ipairs(ZONES) do
		local b = button(grid, ("%d. %s"):format(i, z.name), C.green, { LayoutOrder = i, TextSize = 11 }, function()
			set_zone_enabled(z, not zone_enabled(z))
			ui.sync()
		end)
		T.chips[z.key] = b
	end
	local zrow = item(L, 32)
	zrow.BackgroundTransparency = 1
	button(zrow, "All zones", C.blue, { Size = UDim2.new(0.5, -3, 1, 0), TextSize = 12 }, function()
		cfg.sweep_zones = "all"
		save_cfg()
		ui.sync()
	end)
	button(zrow, "None", C.grey, { Size = UDim2.new(0.5, -3, 1, 0), Position = UDim2.fromScale(0.5, 0), TextSize = 12 }, function()
		cfg.sweep_zones = "none"
		save_cfg()
		ui.sync()
	end)

	add_section(L, "EGGS IN THIS SERVER")
	local box = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = L.order() }, L.sf)
	mk("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, box)
	T.pool = make_pool(box, 1)
	T.box = box
end

-- ===== Settings panel =====
local settings = make_panel("Settings", 10, UDim2.new(0.5, -math.floor(FW / 2), 0.08, 0), UDim2.fromOffset(FW, FH), false)
local G = {}
do
	settings.gear.Text = "X"
	local L = new_list(settings.frame, { Position = UDim2.fromOffset(8, 48), Size = UDim2.new(1, -16, 1, -56) })
	G.L = L
	add_section(L, "RADAR")
	add_toggle(L, "Ping on match", "ping")
	add_toggle(L, "Bat eggs held by players", "bat_holders")
	add_toggle(L, "Pause hop-scan after a steal", "pause_after_steal")
	add_toggle(L, "Highlight + tag eggs", "highlight")
	add_toggle(L, "Show eggs with unknown $/s", "show_unknown", function() ui.dirty() end)
	add_toggle(L, "Remote carry fallback (uid)", "try_carry_remote")
	add_toggle(L, "Pre-grab nearest egg, then jump to target", "pregrab")
	add_toggle(L, "Anti-AFK", "anti_afk", function(v)
		if v and typeof(getconnections) == "function" then
			pcall(function()
				for _, c in ipairs(getconnections(lp.Idled)) do pcall(function() c:Disable() end) end
			end)
		end
	end)
	add_input(L, "Discord webhook", "webhook")
	add_input(L, "Weapon name (blank = auto)", "weapon")
	add_input(L, "Resume URL (blank = default)", "self_url")
	add_toggle(L, "Anime background", "bg_on", function() ui.bg() end)
	add_section(L, "DIAGNOSTICS  (send the output to Yumi)")
	add_toggle(L, "Log egg remotes + capture calls", "log_remotes", function(v)
		if v then spy_install() end
	end)
	add_button(L, "Probe world  (copies to clipboard)", C.blue, function() task.spawn(probe_world) end)
	add_button(L, "Apply route hints from log (safe + base)", C.blue, function()
		S.safe_cf, S.base_cf = ground_cf(GAME.safe_hint), ground_cf(GAME.base_hint)
		cfg.safe, cfg.base = { S.safe_cf:GetComponents() }, { S.base_cf:GetComponents() }
		save_cfg()
		ui.sync()
		notify("Route hints applied. Base is plot-specific: re-set it on your own plot.")
	end)
	add_button(L, "Probe snapshot remotes", C.blue, function() task.spawn(probe_snapshots) end)
	add_button(L, "Probe data modules  (income source)", C.blue, function() task.spawn(snap.probe_modules) end)
	add_button(L, "Refresh snapshot now", C.grey, function()
		task.spawn(function() snap.fetch() ui.dirty() end)
	end)
	add_button(L, "Copy log", C.grey, function()
		notify(copy_text(table.concat(LOG, "\n")) and "Log copied" or "No clipboard here")
	end)
	add_section(L, "CONTROL")
	add_button(L, "Hop once", C.grey, function() task.spawn(hop) end)
	add_button(L, "STOP ALL (scan + steal + sweep)", C.red, stop_all)
	G.unload_btn = add_button(L, "Unload", C.red, function() end)
	add_section(L, "LOG")
	G.log = label(L.sf, {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true, Font = Enum.Font.Code,
		TextSize = 11, TextColor3 = Color3.fromRGB(214, 222, 240), TextYAlignment = Enum.TextYAlignment.Top, LayoutOrder = L.order(),
	})
end

-- ===== launchers =====
local launch_finder = button(gui, "Finder", C.white, {
	Size = UDim2.fromScale(0.092, 0.081), Position = UDim2.fromScale(0.054, 0.289), TextSize = 17, Font = Enum.Font.GothamBlack,
})
stroke(launch_finder, C.head1, 2)
mk("UIGradient", { Color = ColorSequence.new(C.head1, C.head2), Rotation = 90 }, launch_finder)
local badge = mk("Frame", { Size = UDim2.fromOffset(22, 22), AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 6, 0, -6), BackgroundColor3 = C.red, BorderSizePixel = 0, Visible = false }, launch_finder)
corner(badge, 11)
local badge_text = label(badge, { Size = UDim2.fromScale(1, 1), TextSize = 11, TextXAlignment = Enum.TextXAlignment.Center })

local launch_steal = button(gui, "<", C.red, {
	Size = UDim2.fromOffset(34, 58), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -4, 0.5, 0), TextSize = 22, Font = Enum.Font.GothamBlack,
})
stroke(launch_steal, Color3.fromRGB(255, 160, 160), 2)

local function show_panel(P, on)
	P.frame.Visible = on
	if on then ui.dirty() end
end
launch_finder.MouseButton1Click:Connect(function() show_panel(finder, not finder.frame.Visible) end)
launch_steal.MouseButton1Click:Connect(function()
	show_panel(steal, not steal.frame.Visible)
	launch_steal.Text = steal.frame.Visible and ">" or "<"
end)
finder.gear.MouseButton1Click:Connect(function() show_panel(settings, not settings.frame.Visible) end)
steal.gear.MouseButton1Click:Connect(function() show_panel(settings, not settings.frame.Visible) end)
settings.gear.MouseButton1Click:Connect(function() show_panel(settings, false) end)

-- ===== state sync + rendering =====
local gui_dirty = true
ui.last_render = 0

ui.status = function(t)
	local s = tostring(t)
	F.status.Text = s
	T.info.Text = s
	log_dirty = true
end
ui.dirty = function() gui_dirty = true end
ui.sync = function()
	for _, f in ipairs(togglers) do f(true) end
	F.scan.BackgroundColor3 = cfg.scan_on and C.accent or C.grey
	F.auto.BackgroundColor3 = cfg.auto_steal and C.accent or C.grey
	T.auto.Text = "Auto Steal: " .. (cfg.auto_steal and "ON" or "OFF")
	T.auto.BackgroundColor3 = cfg.auto_steal and C.green or C.red
	T.loop.Text = "Repeat sweep: " .. (cfg.sweep_loop and "ON" or "OFF")
	T.loop.BackgroundColor3 = cfg.sweep_loop and C.green or C.grey
	T.go.Text = S.sweeping and "SWEEPING..." or "STEAL ALL   Forest > Tundra"
	T.go.BackgroundColor3 = S.sweeping and C.grey or C.accent
	for _, z in ipairs(ZONES) do
		local on = cfg.sweep_zones ~= "none" and zone_enabled(z)
		T.chips[z.key].BackgroundColor3 = on and C.green or C.grey
	end
	T.refresh_route()
	gui_dirty = true
end

ui.held_cache, ui.held_ts = {}, 0
local function refresh_live()
	if os.clock() - snap.ts > 3 and not snap.busy then
		snap.busy = true
		task.spawn(function()
			pcall(snap.fetch)
			snap.busy = false
			ui.dirty()
		end)
	end
	local list = collect_field()
	if cfg.bat_holders then
		if os.clock() - ui.held_ts > 3 then
			ui.held_cache = collect_held()
			ui.held_ts = os.clock()
		end
		for _, e in ipairs(ui.held_cache) do
			if e.pos and e.root.Parent then list[#list + 1] = e end
		end
	end
	S.live, S.live_ts = list, os.clock()
end

local function live_filtered()
	local rows = {}
	for _, e in ipairs(S.live) do
		if row_passes(e.income, e.income == nil, e.egg and e.egg.rarity, e.muts) then rows[#rows + 1] = e end
	end
	return sort_rows(rows, cfg.sort)
end

local function render()
	local rows_here = live_filtered()
	badge.Visible = #rows_here > 0
	badge_text.Text = tostring(#rows_here)
	F.tier.Text = cfg.match_tier == "any" and "Any" or cfg.match_tier
	F.min_refresh()
	local server_rows, ping_rows = build_rows(), S.pings
	local counts = { Here = #rows_here, Servers = #server_rows, Pings = #ping_rows }
	for name, b in pairs(F.tab_btn) do
		b.Text = ("%s %d"):format(name, counts[name])
		b.BackgroundColor3 = (cfg.finder_tab == name) and C.accent or C.grey
	end
	if finder.frame.Visible then
		local items, kind
		if cfg.finder_tab == "Here" then
			items, kind = rows_here, "here"
		elseif cfg.finder_tab == "Servers" then
			items, kind = server_rows, "server"
		else
			items, kind = {}, "ping"
			for i = #ping_rows, 1, -1 do items[#items + 1] = ping_rows[i] end
		end
		local n = F.pool.render(items, kind, false)
		F.count.Text = (cfg.finder_tab == "Here") and ("%d/%d eggs"):format(n, #S.live) or ("%d eggs"):format(n)
		F.empty.Visible = n == 0
		if n == 0 then
			local here_msg
			if snap.err and not snap.ok_once then
				here_msg = "Snapshot failed: " .. tostring(snap.err)
			elseif #S.live > 0 then
				here_msg = ("%d eggs in this server, none match Min / rarity. Lower Min or set rarity to Any."):format(#S.live)
				if snap.income_n == 0 then here_msg ..= " $/s is unreadable here: run Settings > Probe data modules and send it to Yumi." end
			else
				here_msg = "No eggs in this server right now. Turn on Hop scan."
			end
			F.empty.Text = (cfg.finder_tab == "Here") and here_msg
				or (cfg.finder_tab == "Servers") and "Nothing scanned in other servers yet. Turn on Hop scan." or "No pings yet."
		end
		F.dot.BackgroundColor3 = cfg.scan_on and C.green or C.orange
	end
	if steal.frame.Visible then
		local items = {}
		for _, e in ipairs(S.live) do
			if not e.holder then items[#items + 1] = e end
		end
		T.pool.render(sort_rows(items, cfg.sort), "here", true)
		T.info.Text = S.sweeping and S.sweep_info ~= "" and S.sweep_info or T.info.Text
	end
	T.go.Text = S.sweeping and "SWEEPING..." or "STEAL ALL   Forest > Tundra"
	T.go.BackgroundColor3 = S.sweeping and C.grey or C.accent
end

task.spawn(function()
	while S.alive do
		local any_open = finder.frame.Visible or steal.frame.Visible or cfg.highlight
		if gui.Enabled and any_open and os.clock() - S.live_ts >= RADAR.live_refresh and index_ready then
			pcall(refresh_live)
			gui_dirty = true
		end
		if gui.Enabled and (gui_dirty or os.clock() - ui.last_render > 4) then
			gui_dirty = false
			ui.last_render = os.clock()
			pcall(render)
		end
		if log_dirty and settings.frame.Visible then
			log_dirty = false
			G.log.Text = table.concat(LOG, "\n")
		end
		task.wait(0.3)
	end
end)

-- ===== background art + animation =====
function ui.bg()
	local on = cfg.bg_on and true or false
	if not on then
		for _, P in ipairs(panels) do P.bg.Visible = false end
		return
	end
	task.spawn(function()
		if typeof(getcustomasset) ~= "function" or not has_fs then return end
		if not isfile(RADAR.bg_file) then
			local body = http_get(RADAR.bg_url)
			if not body or #body < 1000 then return end
			pcall(writefile, RADAR.bg_file, body)
		end
		local ok, asset = pcall(getcustomasset, RADAR.bg_file)
		if ok and asset then
			for _, P in ipairs(panels) do
				P.bg.Image = asset
				P.bg.Visible = true
			end
		end
	end)
end

ui.t_anim = 0
S.connections[#S.connections + 1] = RunService.Heartbeat:Connect(function(dt)
	if not gui.Enabled then return end
	ui.t_anim += dt
	for i, P in ipairs(panels) do
		if P.frame.Visible then
			P.glow_grad.Rotation = 90 + math.sin(ui.t_anim * 0.25 + i) * 25
			P.head_grad.Offset = Vector2.new(math.sin(ui.t_anim * 0.8 + i) * 0.25, 0)
			if P.bg.Visible then
				P.bg.Position = UDim2.fromScale(-0.08 + math.sin(ui.t_anim * 0.2 + i) * 0.03, -0.08 + math.cos(ui.t_anim * 0.17 + i) * 0.03)
			end
		end
	end
end)

-- ===== egg highlights (ESP) =====
local marks = {}
local function clear_marks()
	for _, m in pairs(marks) do
		m.h:Destroy()
		m.b:Destroy()
	end
	marks = {}
end
task.spawn(function()
	while S.alive do
		if cfg.highlight and index_ready then
			local list = {}
			for _, e in ipairs(S.live) do list[#list + 1] = e end
			table.sort(list, function(a, b) return (a.income or 0) > (b.income or 0) end)
			local keep = {}
			for i = 1, math.min(#list, 25) do
				local e = list[i]
				local part = base_part_of(e.root)
				if part and e.root.Parent then
					keep[e.root] = true
					local col = TIER_COLOR[e.egg and e.egg.rarity or ""] or Color3.fromRGB(255, 200, 0)
					local m = marks[e.root]
					if not m then
						local h = mk("Highlight", {
							Adornee = e.root, FillColor = col, FillTransparency = 0.6, OutlineColor = C.white,
							DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
						}, gui)
						local b = mk("BillboardGui", { Adornee = part, Size = UDim2.fromOffset(170, 34), StudsOffset = Vector3.new(0, 3, 0), AlwaysOnTop = true }, gui)
						local l = mk("TextLabel", {
							Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(14, 10, 28), BackgroundTransparency = 0.3,
							Font = Enum.Font.GothamBold, TextSize = 13, TextWrapped = true,
						}, b)
						corner(l, 6)
						m = { h = h, b = b, l = l }
						marks[e.root] = m
					end
					m.h.FillColor = col
					m.l.TextColor3 = col
					m.l.Text = ("%s\n%s/s%s"):format(tostring(e.name), fmt(e.income), e.holder and (" - " .. e.holder.Name) or "")
				end
			end
			for r, m in pairs(marks) do
				if not keep[r] then
					m.h:Destroy()
					m.b:Destroy()
					marks[r] = nil
				end
			end
		elseif next(marks) then
			clear_marks()
		end
		task.wait(1.5)
	end
	clear_marks()
end)

-- ===== unload =====
local function unload(save_flags)
	S.alive = false
	S.abort = true
	if save_flags then
		cfg.scan_on, cfg.auto_steal = false, false
		save_cfg()
		if has_fs then pcall(writefile, RADAR.boot_file, boot_blob()) end
	end
	for _, c in ipairs(S.connections) do pcall(function() c:Disconnect() end) end
	if gui then gui:Destroy() end
end
genv.RADAR_CLEANUP = function() unload(false) end
G.unload_btn.MouseButton1Click:Connect(function() unload(true) end)

S.connections[#S.connections + 1] = UserInputService.InputBegan:Connect(function(input, gp)
	if gp then return end
	if input.KeyCode == Enum.KeyCode.RightShift then
		gui.Enabled = not gui.Enabled
	elseif input.KeyCode == Enum.KeyCode.End then
		stop_all()
	end
end)

-- ===== boot =====
do
	local ok = pcall(function()
		gui.Parent = (typeof(gethui) == "function" and gethui()) or game:GetService("CoreGui")
	end)
	if not ok or not gui.Parent then gui.Parent = lp:WaitForChild("PlayerGui") end
end

if cfg.anti_afk and typeof(getconnections) == "function" then
	pcall(function()
		for _, c in ipairs(getconnections(lp.Idled)) do pcall(function() c:Disable() end) end
	end)
end
S.connections[#S.connections + 1] = lp.Idled:Connect(function()
	if not cfg.anti_afk then return end
	pcall(function()
		local vu = game:GetService("VirtualUser")
		vu:CaptureController()
		vu:ClickButton2(Vector2.new())
	end)
end)

watch_events()
if cfg.log_remotes then spy_install() end
ui.bg()
ui.sync()
ui.status("Ready")
finder.frame.Visible = true
task.spawn(function() pcall(snap.fetch) ui.dirty() end)
ui.dirty()

if game.PlaceId ~= RADAR.place_id then
	log("PlaceId %d differs from %d: hop and join use the current PlaceId", game.PlaceId, RADAR.place_id)
end
if cfg.scan_on then
	queue_resume()
	task.spawn(scan_loop)
end
log("Loaded %s. fs=%s queue=%s fireprompt=%s hook=%s", RADAR.version, tostring(has_fs),
	tostring(typeof(queue_on_teleport) == "function"), tostring(typeof(fireproximityprompt) == "function"),
	tostring(typeof(hookmetamethod) == "function"))
