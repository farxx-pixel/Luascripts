-- Luau | radar.lua v13 | Steal an Egg (Strict Prompt Filter + Zone Check)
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
	place_id = 10563114921,
	self_url = "https://raw.githubusercontent.com/farxx-pixel/Luascripts/main/radar.lua",
	bg_url = "https://raw.githubusercontent.com/farxx-pixel/Luascripts/main/bg.png",
	cfg_file = "radar_cfg.json",
	seen_file = "radar_seen.json",
	visited_file = "radar_visited.json",
	boot_file = "radar_boot.json",
	src_file = "radar_src.lua",
	bg_file = "radar_bg.png",
	settle_min = 0.6,
	settle_max = 5,
	hop_wait = 12,
	ttl = 600,
	max_rows = 60,
	pool_target = 12,
	pool_keep = 40,
	log_max = 80,
}

local GAME = {
	bat_pattern = "bat",
	prompt_radius = 15,
	hover = 3,
	step_wait = 0.12,
	drop_wait = 0.08,
	base_skip_radius = 250,
	bat_timeout = 20,
	grab_tries = 4,
	spy_words = { "carry", "drop", "doff", "steal", "place" },
}

local cfg = {
	scan_on = false, auto_steal = false, bat_holders = true, pause_after_steal = true,
	ping = true, webhook = "", match_min = "5b", match_max = "0", match_cats = "",
	match_tier = "any", match_biomes = "", show_tier = "any", min_show = "0", max_show = "0",
	cats = "", highlight = false, anti_afk = true, scanned = 0, steps = "3", move_mode = "tp",
	tween_speed = "150", drop_key = "", drop_action = false, self_url = "", bg_on = true,
	bg_url = "", bg_loaded_url = "", base = nil, safe = nil, zone_strict = true,
}

local SUFFIX = { [""] = 1, k = 1e3, m = 1e6, b = 1e9, t = 1e12, qa = 1e15, qi = 1e18 }

local function parse_income(text)
	if type(text) ~= "string" or text == "" then return nil end
	local t = (text:gsub("<[^>]->", ""):gsub(",", ""))
	local num, suf = t:match("([%d%.]+)%s*(%a-)%s*/%s*[sS]")
	if not num then return nil end
	local n, mult = tonumber(num), SUFFIX[suf:lower()]
	if not n or not mult then return nil end
	return n * mult
end

local function parse_amount(s)
	local t = (tostring(s):lower():gsub("[%s,%$]", ""))
	local num, suf = t:match("^([%d%.]+)(%a*)$")
	if not num then return nil end
	local n, mult = tonumber(num), SUFFIX[suf]
	if not n or not mult then return nil end
	return n * mult
end

local function num(v, d)
	local n = tonumber(v)
	if n then return n end
	return d
end

local function fmt(n)
	local names = { { 1e18, "Qi" }, { 1e15, "Qa" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }
	for _, p in ipairs(names) do
		if n >= p[1] then return ("%.2f%s"):format(n / p[1], p[2]) end
	end
	return tostring(n)
end

local function age_text(s)
	s = math.max(0, math.floor(s))
	if s < 60 then return s .. "s" end
	return math.floor(s / 60) .. "m" .. (s % 60) .. "s"
end

local function split_list(s)
	local t = {}
	for c in tostring(s):gmatch("[^,]+") do
		c = c:lower():match("^%s*(.-)%s*$")
		if c ~= "" then t[#t + 1] = c end
	end
	return t
end

local function text_matches(text, cats)
	if #cats == 0 then return true end
	for _, c in ipairs(cats) do
		if text:find(c, 1, true) then return true end
	end
	return false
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

local EGG_DB = {}
for line in EGG_RAW:gmatch("[^\n]+") do
	local biome, gate, list = line:match("^([^|]+)|([^|]+)|(.+)$")
	if biome then
		for item in list:gmatch("[^,]+") do
			local name, rarity = item:match("^%s*(.-):(%a+)%s*$")
			if name and TIERS[rarity] then
				EGG_DB[#EGG_DB + 1] = { name = name, key = norm(name), rarity = rarity, biome = biome, gate = gate }
			end
		end
	end
end
table.sort(EGG_DB, function(a, b) return #a.key > #b.key end)

local VALID_BIOMES = {
	["forest"] = true, ["lake"] = true, ["desert"] = true, ["jungle"] = true,
	["snow"] = true, ["volcano"] = true, ["abyss ocean"] = true, ["prehistoric"] = true,
	["stormlands"] = true, ["cosmic"] = true, ["cherry blossom"] = true, ["titan temple"] = true,
	["angels & demons"] = true, ["enchanted forest"] = true, ["alien planet"] = true, ["tundra (limited)"] = true
}

local function match_egg(text)
	local hay = norm(text)
	for _, e in ipairs(EGG_DB) do
		if hay:find(e.key, 1, true) then return e end
	end
end

local function tier_ok(rarity, min_tier)
	if not min_tier or min_tier == "any" then return true end
	return rarity ~= nil and (TIERS[rarity] or 0) >= (TIERS[min_tier] or 0)
end

local alive = true
local busy = false
local steal_abort = false
local connections = {}
local running = { scan = false }
local skip = {}
local stats = { ok = 0, fail = 0, matches = 0 }
local base_cf, safe_cf
local set_status = function(_) end
local refresh_ui = function() end
local sync_toggles = function() end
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
		StarterGui:SetCore("SendNotification", { Title = "Egg radar", Text = text, Duration = 5 })
	end)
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
			elseif (k == "base" or k == "safe" or k == "drop_action") and type(v) == "table" then
				cfg[k] = v
			end
		end
	end
	base_cf, safe_cf = cf_from(cfg.base), cf_from(cfg.safe)
end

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

local BODY = { Head = true, HumanoidRootPart = true, Torso = true, UpperTorso = true, LowerTorso = true }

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

local function pos_of(root)
	if root:IsA("BasePart") then return root.Position end
	if root:IsA("Model") then
		local ok, cf = pcall(root.GetPivot, root)
		return ok and cf.Position or nil
	end
	local h = root:FindFirstChild("Handle") or root:FindFirstChildWhichIsA("BasePart", true)
	return h and h:IsA("BasePart") and h.Position or nil
end

local function base_part_of(root)
	if root:IsA("BasePart") then return root end
	if root:IsA("Model") and root.PrimaryPart then return root.PrimaryPart end
	return root:FindFirstChildWhichIsA("BasePart", true)
end

local labels = setmetatable({}, { __mode = "k" })
local prompts = setmetatable({}, { __mode = "k" })
local index_ready = false

local function track(inst)
	if inst:IsA("TextLabel") then labels[inst] = true
	elseif inst:IsA("ProximityPrompt") then prompts[inst] = true end
end

connections[#connections + 1] = workspace.DescendantAdded:Connect(track)
connections[#connections + 1] = workspace.DescendantRemoving:Connect(function(inst)
	labels[inst] = nil
	prompts[inst] = nil
end)
task.spawn(function()
	local d = workspace:GetDescendants()
	for i = 1, #d do
		track(d[i])
		if i % 4000 == 0 then task.wait() end
	end
	index_ready = true
end)

local function is_in_base(model)
	local curr = model
	while curr and curr ~= workspace and curr ~= game do
		local n = curr.Name
		if n == "Plots" or n == "PlacedEggRenders" then
			return true
		end
		curr = curr.Parent
	end
	return false
end

local function is_near_safe_zone(pos)
	local safe_part = workspace:FindFirstChild("SAFE_ZONE", true) or workspace:FindFirstChild("SafeZone", true)
	if safe_part then
		local sp = pos_of(safe_part)
		if sp and (pos - sp).Magnitude < 100 then
			return true
		end
	end
	return false
end

local function get_prompt_pos(p)
	local par = p.Parent
	if par and par:IsA("BasePart") then return par.Position end
	if par and par:IsA("Attachment") then return par.WorldPosition end
	if par and par:IsA("Model") then return pos_of(par) end
	return nil
end

local function get_steal_prompt(root, pos)
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("ProximityPrompt") and d.Enabled and (d.Name == "CarryAreaEgg" or d.ActionText:lower():find("steal")) then
			return d
		end
	end
	local best_p, best_d
	for p in pairs(prompts) do
		if p:IsDescendantOf(workspace) and p.Enabled and (p.Name == "CarryAreaEgg" or p.ActionText:lower():find("steal")) then
			local pp = get_prompt_pos(p)
			if pp then
				local dist = (pp - pos).Magnitude
				if dist < 30 and (not best_d or dist < best_d) then
					best_p, best_d = p, dist
				end
			end
		end
	end
	return best_p
end

local function scan_eggs()
	local found, out = {}, {}
	for inst in pairs(labels) do
		if inst:IsDescendantOf(workspace) then
			local v = parse_income(inst.Text)
			if v then
				local root = nearest_container(inst)
				if root then
					local e = found[root]
					if not e then
						e = { root = root, income = v }
						found[root] = e
						out[#out + 1] = e
					elseif v > e.income then
						e.income = v
					end
				end
			end
		else
			labels[inst] = nil
		end
	end
	for i = #out, 1, -1 do
		local e = out[i]
		local texts = { e.root.Name:lower() }
		for _, d in ipairs(e.root:GetDescendants()) do
			if d:IsA("TextLabel") and d.Text ~= "" then texts[#texts + 1] = d.Text:lower() end
		end
		e.text = table.concat(texts, " ")
		e.holder = holder_of(e.root)
		e.egg = match_egg(e.text)
		e.pos = pos_of(e.root)
		
		local in_base = is_in_base(e.root)
		local steal_prompt = nil
		if e.pos and not in_base then
			steal_prompt = get_steal_prompt(e.root, e.pos)
		end
		
		-- Discard if not in a valid position, inside a base, missing the Steal prompt, or near the Safe Zone
		if not e.pos or in_base or not steal_prompt or is_near_safe_zone(e.pos) then 
			table.remove(out, i) 
		else
			e.prompt = steal_prompt
		end
	end
	return out
end

local function wait_ready()
	wait_loaded()
	local t0 = os.clock()
	task.wait(RADAR.settle_min)
	local first
	while alive and os.clock() - t0 < RADAR.settle_max do
		if index_ready then
			if not first then
				for lbl in pairs(labels) do
					if parse_income(lbl.Text) then first = os.clock() break end
				end
			elseif os.clock() - first > 0.6 then
				break
			end
		end
		task.wait(0.15)
	end
end

local seen = {}

do
	local d = (boot and type(boot.seen) == "table") and boot.seen or read_json(RADAR.seen_file)
	if type(d) == "table" then
		for i, e in ipairs(d) do
			if type(e) == "table" and type(e.job) == "string" and type(e.income) == "number"
				and os.time() - (e.ts or 0) < RADAR.ttl then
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
	local eggs = scan_eggs()
	for k, e in pairs(seen) do
		if e.job == game.JobId or os.time() - e.ts > RADAR.ttl then seen[k] = nil end
	end
	local now = os.time()
	local players, maxp = #Players:GetPlayers(), Players.MaxPlayers
	for i, e in ipairs(eggs) do
		seen[game.JobId .. "|" .. i] = {
			job = game.JobId, name = e.egg and e.egg.name or e.root.Name, income = e.income,
			rarity = e.egg and e.egg.rarity or nil, biome = e.egg and e.egg.biome or nil, gate = e.egg and e.egg.gate or nil,
			holder = e.holder and e.holder.Name or nil, text = e.text:sub(1, 160),
			players = players, maxPlayers = maxp, ts = now,
		}
	end
	return eggs
end

local function build_rows()
	local min_inc = parse_amount(cfg.min_show) or 0
	local max_inc = parse_amount(cfg.max_show) or 0
	local cats = split_list(cfg.cats)
	local rows, now = {}, os.time()
	for _, e in pairs(seen) do
		if now - e.ts <= RADAR.ttl and e.income >= min_inc and (max_inc == 0 or e.income <= max_inc)
			and tier_ok(e.rarity, cfg.show_tier)
			and text_matches((tostring(e.name) .. " " .. tostring(e.text)):lower(), cats) then
			rows[#rows + 1] = e
		end
	end
	table.sort(rows, function(a, b)
		if a.income ~= b.income then return a.income > b.income end
		return a.ts > b.ts
	end)
	return rows
end

local function stats_text()
	local rows = build_rows()
	local servers, best = {}, 0
	for _, r in ipairs(rows) do
		servers[r.job] = true
		if r.income > best then best = r.income end
	end
	local n = 0
	for _ in pairs(servers) do n += 1 end
	return ("%d eggs / %d servers | scanned %d | best %s/s | steals %d ok %d fail"):format(
		#rows, n, tonumber(cfg.scanned) or 0, fmt(best), stats.ok, stats.fail)
end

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
		n = n + 1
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

connections[#connections + 1] = TeleportService.TeleportInitFailed:Connect(function(player, result)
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
		set_status("Fetching servers")
		refill_pool()
		id = take_from_pool()
	end
	if not id then
		set_status("No servers returned, retrying")
		log("hop: no servers after refill")
		return false
	end
	if #pool < RADAR.pool_target and not pool_busy then task.spawn(refill_pool) end
	mark_visited(game.JobId)
	mark_visited(id)
	persist_all()
	set_status("Hopping to " .. id:sub(1, 8))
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
	while alive and hop_result == "pending" and os.clock() - t0 < RADAR.hop_wait do task.wait(0.1) end
	local r = hop_result == "pending" and "timeout" or hop_result
	hop_result = "idle"
	return r
end

local function join_job(job)
	if job == game.JobId then
		set_status("You are already in that server")
		return
	end
	cfg.scan_on = false
	mark_visited(job)
	persist_all()
	sync_toggles()
	set_status("Joining " .. job:sub(1, 8))
	hop_result = "pending"
	if not pcall(TeleportService.TeleportToPlaceInstance, TeleportService, game.PlaceId, job, lp) then hop_result = "idle" end
end

local rp = RaycastParams.new()
rp.FilterType = Enum.RaycastFilterType.Exclude

local function find_prompt_near(pos, radius)
	local best, bd
	for p in pairs(prompts) do
		if p:IsDescendantOf(workspace) then
			if p.Enabled then
				local pp = get_prompt_pos(p)
				if pp then
					local d = (pp - pos).Magnitude
					if d <= radius and (not bd or d < bd) then best, bd = p, d end
				end
			end
		else
			prompts[p] = nil
		end
	end
	return best
end

local function fire_prompt(p)
	if not (p and p.Parent) then return false end
	local hold, los = p.HoldDuration, p.RequiresLineOfSight
	pcall(function()
		p.HoldDuration = 0
		p.RequiresLineOfSight = false
	end)
	local ok = false
	if typeof(fireproximityprompt) == "function" then ok = pcall(fireproximityprompt, p) end
	if not ok then
		ok = pcall(function()
			p:InputHoldBegin()
			task.wait(0.1)
			p:InputHoldEnd()
		end)
	end
	if not ok then
		ok = pcall(function()
			p:InputHoldBegin()
			task.wait(0.6)
			p:InputHoldEnd()
		end)
	end
	pcall(function()
		p.HoldDuration = hold
		p.RequiresLineOfSight = los
	end)
	return ok
end

local function near_base(pos)
	return base_cf ~= nil and (pos - base_cf.Position).Magnitude < GAME.base_skip_radius
end

local function is_bat(t) return t.Name:lower():find(GAME.bat_pattern, 1, true) ~= nil end

local function tool_snapshot()
	local s = {}
	local c = lp.Character
	if c then
		for _, t in ipairs(c:GetChildren()) do
			if t:IsA("Tool") then s[t] = true end
		end
	end
	return s
end

local held_tool

local function new_tool(baseline)
	local c = lp.Character
	if c then
		for _, t in ipairs(c:GetChildren()) do
			if t:IsA("Tool") and not baseline[t] and not is_bat(t) then return t end
		end
	end
	local bp = lp:FindFirstChildOfClass("Backpack")
	if bp then
		for _, t in ipairs(bp:GetChildren()) do
			if t:IsA("Tool") and not baseline[t] and not is_bat(t) then return t end
		end
	end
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

local function holding(baseline)
	if new_tool(baseline) then return true end
	local bp = lp:FindFirstChildOfClass("Backpack")
	if bp then
		for _, t in ipairs(bp:GetChildren()) do
			if t:IsA("Tool") and not baseline[t] and not is_bat(t) then return true end
		end
	end
	return held_label()
end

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
		while not done and os.clock() - t0 < dur + 1 do task.wait() end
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

local function grab(e, baseline)
	for _ = 1, GAME.grab_tries do
		if steal_abort or not alive or not char_ok() then return false end
		local p = (e.prompt and e.prompt.Parent and e.prompt.Enabled) and e.prompt
			or find_prompt_near(e.pos, GAME.prompt_radius)
		if not p then
			p = find_prompt_near(e.pos, GAME.prompt_radius * 2)
		end
		local at = (p and get_prompt_pos(p)) or e.pos
		if not go(CFrame.new(at + Vector3.new(0, GAME.hover, 0))) then return false end
		task.wait(0.1)
		fire_prompt(p)
		if wait_until(function() return holding(baseline) end, 1.4) then
			held_tool = new_tool(baseline)
			return true
		end
		e.pos = pos_of(e.root) or e.pos
		e.prompt = e.root and e.root:FindFirstChildWhichIsA("ProximityPrompt", true)
	end
	skip[e.root] = os.clock() + 30
	return false
end

local function path_of(inst)
	local t, n = {}, inst
	while n and n ~= game do
		table.insert(t, 1, n.Name)
		n = n.Parent
	end
	return n == game and t or nil
end

local function resolve_path(t)
	local n = game
	for _, name in ipairs(t) do n = n and n:FindFirstChild(name) end
	return n
end

local function ser_arg(a)
	local ty = typeof(a)
	if ty == "number" then
		if a ~= a or math.abs(a) == math.huge then return nil end
		return { t = "v", v = a }
	end
	if ty == "string" or ty == "boolean" then return { t = "v", v = a } end
	if ty == "nil" then return { t = "nil" } end
	if ty == "Vector3" then return { t = "v3", x = a.X, y = a.Y, z = a.Z } end
	if ty == "CFrame" then return { t = "cf", c = { a:GetComponents() } } end
	if ty == "Instance" then
		if a:IsA("Tool") and a.Parent == lp.Character then return { t = "held" } end
		local p = path_of(a)
		if p then return { t = "i", path = p } end
	end
	return nil
end

local function deser_arg(d)
	if d.t == "v" then return true, d.v end
	if d.t == "nil" then return true, nil end
	if d.t == "v3" then return true, Vector3.new(d.x, d.y, d.z) end
	if d.t == "cf" then
		local c = cf_from(d.c)
		return c ~= nil, c
	end
	if d.t == "held" then
		local c = lp.Character
		local t = c and ((held_tool and held_tool.Parent == c) and held_tool or c:FindFirstChildOfClass("Tool"))
		return t ~= nil, t
	end
	if d.t == "i" and type(d.path) == "table" then
		local n = resolve_path(d.path)
		return n ~= nil, n
	end
	return false
end

local function replay_action(a)
	local r = type(a.path) == "table" and resolve_path(a.path)
	if not r or not (r:IsA("RemoteEvent") or r:IsA("RemoteFunction")) then return false end
	local n = math.floor(num(a.n, 0))
	if n < 0 or n > 20 or type(a.args) ~= "table" then return false end
	local args = {}
	for i = 1, n do
		local d = a.args[i]
		if type(d) ~= "table" then return false end
		local ok, v = deser_arg(d)
		if not ok then return false end
		args[i] = v
	end
	if r:IsA("RemoteEvent") then
		return (pcall(r.FireServer, r, table.unpack(args, 1, n)))
	end
	task.spawn(pcall, r.InvokeServer, r, table.unpack(args, 1, n))
	return true
end

local function press_key(name)
	local ok, code = pcall(function() return Enum.KeyCode[name] end)
	if not ok or not code then return false end
	return (pcall(function()
		local vim = game:GetService("VirtualInputManager")
		vim:SendKeyEvent(true, code, false, game)
		task.wait(0.03)
		vim:SendKeyEvent(false, code, false, game)
	end))
end

local function do_drop(baseline)
	local function verified() return wait_until(function() return not holding(baseline) end, 1.0) end
	
	-- 1. Learned Action
	if type(cfg.drop_action) == "table" and replay_action(cfg.drop_action) and verified() then return true end
	
	-- 2. Hardcoded Remote from dump
	local rf = resolve_path({"ReplicatedStorage", "Packages", "Networking", "RF", "EggWorld", "AskFieldEggDrop"})
	if rf and rf:IsA("RemoteFunction") then
		local tool = held_tool or (new_tool(baseline))
		pcall(function() rf:InvokeServer(tool) end)
		if verified() then return true end
	end

	-- 3. Key press
	if cfg.drop_key ~= "" and press_key(cfg.drop_key) and verified() then return true end
	
	-- 4. Unequip
	local hum = humanoid()
	if hum and pcall(hum.UnequipTools, hum) and verified() then return true end
	
	return false
end

local function regrab(baseline, income)
	for _ = 1, 3 do
		local h = hrp()
		if not h then return false end
		local best, bd
		for _, e in ipairs(scan_eggs()) do
			local d = (e.pos - h.Position).Magnitude
			if not e.holder and d < 30 and (not income or math.abs(e.income - income) <= income * 0.05) and (not bd or d < bd) then
				best, bd = e, d
			end
		end
		if best then
			local p = find_prompt_near(best.pos, GAME.prompt_radius)
			if p then
				local pp = get_prompt_pos(p)
				if pp and (pp - h.Position).Magnitude > 9 then go(CFrame.new(pp + Vector3.new(0, GAME.hover, 0))) end
				fire_prompt(p)
			end
		elseif held_tool and held_tool.Parent == lp:FindFirstChildOfClass("Backpack") then
			local hum = humanoid()
			if hum then pcall(hum.EquipTool, hum, held_tool) end
		end
		if wait_until(function() return holding(baseline) end, 0.6) then return true end
	end
	return false
end

local function drop_and_regrab(baseline, income)
	if not do_drop(baseline) then return false, "drop not confirmed (learn a drop action or set a drop key)" end
	task.wait(GAME.drop_wait)
	if not regrab(baseline, income) then return false, "dropped egg not re-grabbed" end
	return true
end

local function deliver(baseline, income)
	if not (safe_cf and base_cf) then
		if not holding(baseline) then return false, "egg lost before route check" end
		notify("No route set - holding the egg. Set base + safe in Steal tab.")
		return true, "held without route"
	end
	local h = hrp()
	if not h then return false, "no character" end
	local from, to = h.Position, safe_cf.Position
	local n = math.clamp(math.floor(num(cfg.steps, 3)), 1, 8)
	for i = 1, n do
		if steal_abort or not char_ok() then return false, "aborted or died" end
		if not go(ground_cf(from:Lerp(to, i / (n + 1)))) then return false, "move failed at step " .. i end
		task.wait(GAME.step_wait)
		local ok, why = drop_and_regrab(baseline, income)
		if not ok then return false, ("step %d: %s"):format(i, why) end
	end
	if steal_abort or not char_ok() then return false, "aborted or died" end
	if not go(safe_cf) then return false, "move to safe zone failed" end
	task.wait(GAME.step_wait)
	local ok, why = drop_and_regrab(baseline, income)
	if not ok then return false, "safe zone: " .. why end
	if not go(base_cf) then return false, "move to base failed" end
	if not holding(baseline) then return false, "egg lost on the way home" end
	return true
end

local function equip_bat()
	local function scan(container)
		if container then
			for _, t in ipairs(container:GetChildren()) do
				if t:IsA("Tool") and is_bat(t) then return t end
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
	local baseline = tool_snapshot()
	local t0 = os.clock()
	while alive and not steal_abort and os.clock() - t0 < GAME.bat_timeout do
		if not char_ok() then return false, "you died" end
		local tc = target.Character
		local th = tc and tc:FindFirstChild("HumanoidRootPart")
		if not th then return false, "holder left" end
		local bat = equip_bat()
		if not bat then
			notify("No bat found in your inventory")
			return false, "no bat"
		end
		local free
		for _, e in ipairs(scan_eggs()) do
			if not e.holder and (e.pos - th.Position).Magnitude < 60 and e.income >= egg.income * 0.5 then
				free = e
				break
			end
		end
		if free then
			if grab(free, baseline) then return deliver(baseline, free.income) end
		else
			move_to(th.CFrame * CFrame.new(0, 0, 3))
			pcall(function() bat:Activate() end)
		end
		task.wait(0.15)
	end
	return false, "timeout"
end

local spy_candidates = {}
local spy_render = function() end

local function install_spy()
	if genv.RADAR_SPY_HOOKED then return true end
	if typeof(hookmetamethod) ~= "function" or typeof(getnamecallmethod) ~= "function" then return false end
	local wrap = typeof(newcclosure) == "function" and newcclosure or function(f) return f end
	local cc = typeof(checkcaller) == "function" and checkcaller or function() return false end
	local old
	old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
		local buf = genv.RADAR_SPY_BUF
		if buf then
			local m = getnamecallmethod()
			if (m == "FireServer" or m == "InvokeServer") and not cc() and #buf < 80 then
				buf[#buf + 1] = { self, m, table.pack(...) }
			end
		end
		return old(self, ...)
	end))
	genv.RADAR_SPY_HOOKED = true
	return true
end

local function spy_word(name)
	local n = name:lower()
	for _, w in ipairs(GAME.spy_words) do
		if n:find(w, 1, true) then return true end
	end
	return false
end

local function learn_drop(seconds)
	if not install_spy() then
		notify("No hookmetamethod here: set a Drop key in Settings instead")
		return
	end
	genv.RADAR_SPY_BUF = {}
	set_status(("Recording %ds: drop your egg by hand now"):format(seconds))
	task.delay(seconds, function()
		local buf = genv.RADAR_SPY_BUF or {}
		genv.RADAR_SPY_BUF = nil
		local uniq, matched, every = {}, {}, {}
		for _, c in ipairs(buf) do
			local inst, method, packed = c[1], c[2], c[3]
			if typeof(inst) == "Instance" and (inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction")) and packed.n <= 20 then
				local p = path_of(inst)
				local key = p and (table.concat(p, ".") .. "|" .. method)
				if key and not uniq[key] then
					uniq[key] = true
					local args, ok = {}, true
					for i = 1, packed.n do
						local d = ser_arg(packed[i])
						if not d then ok = false break end
						args[i] = d
					end
					if ok then
						local cand = {
							path = p, method = method, n = packed.n, args = args,
							label = ("%s:%s (%d args)"):format(inst.Name, method, packed.n),
						}
						every[#every + 1] = cand
						if spy_word(inst.Name) then matched[#matched + 1] = cand end
					end
				end
			end
		end
		spy_candidates = (#matched > 0) and matched or every
		spy_render()
		log("Learn drop: %d candidates (%d with carry/drop/steal in the name)", #spy_candidates, #matched)
		set_status(#spy_candidates > 0 and "Pick the drop call in the Steal tab" or "Nothing recorded: try again, or set a Drop key")
	end)
end

local function copy_text(s)
	if typeof(setclipboard) == "function" then
		pcall(setclipboard, s)
		return true
	end
	return false
end

local function dump_prompts()
	local h = hrp()
	if not h then return end
	local list = {}
	for p in pairs(prompts) do
		if p:IsDescendantOf(workspace) then
			local pp = get_prompt_pos(p)
			if pp then list[#list + 1] = { p = p, d = (pp - h.Position).Magnitude } end
		end
	end
	table.sort(list, function(a, b) return a.d < b.d end)
	local lines = {}
	for i = 1, math.min(30, #list) do
		local p = list[i].p
		lines[#lines + 1] = ("%.1f studs | enabled=%s | action=[%s] object=[%s] hold=%s range=%s | %s"):format(
			list[i].d, tostring(p.Enabled), p.ActionText, p.ObjectText, tostring(p.HoldDuration),
			tostring(p.MaxActivationDistance), p:GetFullName())
	end
	local out = table.concat(lines, "\n")
	print("--- nearby prompts ---\n" .. out)
	log("Dumped %d prompts%s", #lines, copy_text(out) and " (copied)" or " (printed only)")
end

local function dump_eggs()
	local lines = {}
	for _, e in ipairs(scan_eggs()) do
		lines[#lines + 1] = ("%s | %s/s | %s | holder=%s | pos=%s | root=%s | prompt=%s"):format(
			e.egg and e.egg.name or "?", fmt(e.income), e.egg and e.egg.rarity or "?",
			e.holder and e.holder.Name or "none", tostring(e.pos), e.root:GetFullName(),
			e.prompt and e.prompt:GetFullName() or "none")
	end
	local out = table.concat(lines, "\n")
	print("--- eggs here ---\n" .. out)
	log("Dumped %d eggs%s", #lines, copy_text(out) and " (copied)" or " (printed only)")
end

local function find_match(eggs)
	local min_inc = parse_amount(cfg.match_min) or 0
	local max_inc = parse_amount(cfg.match_max) or 0
	local cats = split_list(cfg.match_cats)
	local biomes = split_list(cfg.match_biomes)
	local h = hrp()
	local best, best_score
	for _, e in ipairs(eggs) do
		local blocked = skip[e.root] and skip[e.root] > os.clock()
		local dist = h and (e.pos - h.Position).Magnitude or 9999
		
		-- Strict biome enforcement: Must be in VALID_BIOMES
		local zone_ok = false
		if e.egg and e.egg.biome then
			zone_ok = VALID_BIOMES[e.egg.biome:lower()] == true
		elseif not e.egg then
			zone_ok = not cfg.zone_strict
		end

		if zone_ok and e.holder ~= lp and not blocked and dist > 15
			and e.income >= min_inc
			and (max_inc == 0 or e.income <= max_inc)
			and text_matches(e.text, cats)
			and tier_ok(e.egg and e.egg.rarity, cfg.match_tier)
			and text_matches(e.egg and e.egg.biome and e.egg.biome:lower() or "", biomes)
			and (not e.holder or cfg.bat_holders) then
			local score = e.income
			if e.holder then score = score * 0.6 end
			score = score / (1 + dist / 200)
			if not best_score or score > best_score then
				best, best_score = e, score
			end
		end
	end
	return best
end

local function ping(egg)
	stats.matches += 1
	if not cfg.ping then return end
	local label = egg.egg and ("%s (%s, %s)"):format(egg.egg.name, egg.egg.rarity, egg.egg.biome) or "egg"
	local msg = ("%s %s/s %s | players %d/%d"):format(
		label, fmt(egg.income), egg.holder and ("held by " .. egg.holder.Name) or "on the ground",
		#Players:GetPlayers(), Players.MaxPlayers)
	notify(msg)
	set_status("MATCH: " .. msg)
	log("MATCH %s", msg)
	local req = request or http_request
	if cfg.webhook ~= "" and req then
		pcall(req, {
			Url = cfg.webhook, Method = "POST", Headers = { ["Content-Type"] = "application/json" },
			Body = HttpService:JSONEncode({
				content = ("Egg %s/s | %s | PlaceId %d | JobId %s"):format(
					fmt(egg.income), egg.holder and ("held by " .. egg.holder.Name) or "free", game.PlaceId, game.JobId),
				allowed_mentions = { parse = {} },
			}),
		})
	end
end

local function run_steal(egg)
	if busy then return false end
	busy, steal_abort = true, false
	local ok, res, why = pcall(function()
		if egg.holder and egg.holder ~= lp then
			set_status("Batting " .. egg.holder.Name)
			return steal_from_holder(egg)
		end
		set_status(("Stealing %s/s egg"):format(fmt(egg.income)))
		local baseline = tool_snapshot()
		if not grab(egg, baseline) then return false, "grab failed (no prompt in reach or not holding afterwards)" end
		return deliver(baseline, egg.income)
	end)
	busy = false
	if not ok then
		stats.fail += 1
		log("Steal error: %s", tostring(res))
		return false
	end
	if res then
		stats.ok += 1
		log("Stole %s/s egg", fmt(egg.income))
	else
		stats.fail += 1
		log("Steal failed: %s", tostring(why or "unknown"))
	end
	refresh_ui()
	return res and true or false
end

local function handle_matches(eggs)
	for _ = 1, 5 do
		local hit = find_match(eggs)
		if not hit then return true end
		ping(hit)
		if not cfg.auto_steal then
			cfg.scan_on = false
			save_cfg()
			sync_toggles()
			set_status("Match found. Scanning paused, you are in the server.")
			return false
		end
		local stole = run_steal(hit)
		skip[hit.root] = os.clock() + 30
		if stole and cfg.pause_after_steal then
			cfg.scan_on = false
			save_cfg()
			sync_toggles()
			set_status("Stole an egg. Scanning paused so it stays with you.")
			return false
		end
		eggs = scan_here()
	end
	return true
end

local function steal_row(r)
	for _, e in ipairs(scan_here()) do
		if math.abs(e.income - r.income) < 1 and (e.egg and e.egg.name or e.root.Name) == r.name then
			if cfg.zone_strict and e.egg and e.egg.biome then
				local ok = VALID_BIOMES[e.egg.biome:lower()] == true
				if not ok then
					set_status("Egg is outside main zones (Forest to Tundra)")
					return
				end
			end
			run_steal(e)
			return
		end
	end
	set_status("That egg is no longer here")
end

local function scan_loop()
	running.scan = true
	local scanned_here = false
	queue_resume()
	if #pool < RADAR.pool_target and not pool_busy then task.spawn(refill_pool) end
	while alive and cfg.scan_on do
		if not scanned_here then
			wait_ready()
			if not (alive and cfg.scan_on) then break end
			wait_until(char_ok, 8)
			local eggs = scan_here()
			scanned_here = true
			cfg.scanned = (tonumber(cfg.scanned) or 0) + 1
			task.spawn(function() save_seen() save_cfg() end)
			refresh_ui()
			set_status(("%d eggs here"):format(#eggs))
			log("scan %s: %d eggs", game.JobId:sub(1, 8), #eggs)
			if not handle_matches(eggs) then break end
			if not (alive and cfg.scan_on) then break end
		end
		if hop() then
			local r = wait_teleport()
			log("hop -> %s", r)
			if r == "flooded" then
				set_status("Teleport flooded, cooling down")
				task.wait(12)
			elseif r == "failed" then
				task.wait(2)
			end
		else
			if hop_result == "pending" then hop_result = "idle" end
			task.wait(1.5)
		end
	end
	running.scan = false
end

local ACCENT, DIM = Color3.fromRGB(235, 70, 130), Color3.fromRGB(26, 22, 44)
local WHITE = Color3.new(1, 1, 1)
local cam = workspace.CurrentCamera
local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
local W, H = math.clamp(vp.X - 20, 280, 360), math.clamp(vp.Y - 60, 320, 480)

function mk(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end

function corner(o, r)
	mk("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o)
end

function tween(o, goal, t)
	TweenService:Create(o, TweenInfo.new(t or 0.15, Enum.EasingStyle.Quad), goal):Play()
end

gui = mk("ScreenGui", { Name = "EggRadar", ResetOnSpawn = false, DisplayOrder = 999 }, nil)

frame = mk("Frame", {
	Size = UDim2.fromOffset(W, H), Position = UDim2.new(0, 16, 0.08, 0),
	BackgroundColor3 = Color3.fromRGB(14, 10, 28), BorderSizePixel = 0, Active = true, ClipsDescendants = true,
}, gui)
corner(frame, 10)
mk("UIStroke", { Color = ACCENT, Thickness = 2, Transparency = 0.2 }, frame)

bg_layer = mk("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 1 }, frame)
sky = mk("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE, BorderSizePixel = 0 }, bg_layer)
sky_grad = mk("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(18, 12, 44)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(70, 28, 96)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 60, 120)),
	}),
	Rotation = 90,
}, sky)
bg_image = mk("ImageLabel", {
	Size = UDim2.fromScale(1.12, 1.12), Position = UDim2.fromScale(-0.06, -0.06), BackgroundTransparency = 1,
	ScaleType = Enum.ScaleType.Crop, ImageTransparency = 0.05, Visible = false, Image = "",
}, bg_layer)
veil = mk("Frame", {
	Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(8, 6, 20), BorderSizePixel = 0,
}, bg_layer)
mk("UIGradient", {
	Rotation = 0,
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(0.55, 0.45), NumberSequenceKeypoint.new(1, 0.72),
	}),
}, veil)

petals = {}
for i = 1, 14 do
	local f = mk("Frame", {
		Size = UDim2.fromOffset(math.random(5, 9), math.random(4, 7)), BorderSizePixel = 0,
		BackgroundColor3 = Color3.fromRGB(255, math.random(150, 190), math.random(190, 215)),
		BackgroundTransparency = 0.25 + math.random() * 0.35, Rotation = math.random(0, 360),
	}, bg_layer)
	corner(f, 4)
	petals[i] = {
		f = f, x = math.random() * W, y = math.random() * H, vx = math.random(-8, 8),
		vy = math.random(16, 38), spin = math.random(-70, 70), ph = math.random() * 6.28,
	}
end

function fetch_bin(url)
	local req = request or http_request
	if req then
		local ok, r = pcall(req, { Url = url, Method = "GET" })
		if ok and r and r.StatusCode == 200 and type(r.Body) == "string" and #r.Body > 100 then return r.Body end
	end
	local ok, body = pcall(function() return game:HttpGet(url) end)
	if ok and type(body) == "string" and #body > 100 then return body end
end

function load_bg()
	if not cfg.bg_on or not has_fs or typeof(getcustomasset) ~= "function" then return end
	local url = cfg.bg_url ~= "" and cfg.bg_url or RADAR.bg_url
	task.spawn(function()
		if not isfile(RADAR.bg_file) or cfg.bg_loaded_url ~= url then
			local body = fetch_bin(url)
			if not body then return end
			pcall(writefile, RADAR.bg_file, body)
			cfg.bg_loaded_url = url
			save_cfg()
		end
		local ok, asset = pcall(getcustomasset, RADAR.bg_file)
		if ok and asset and alive then
			bg_image.Image = asset
			bg_image.Visible = true
		end
	end)
end

header = mk("Frame", { Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1, ZIndex = 2 }, frame)
title = mk("TextLabel", {
	Size = UDim2.new(1, -44, 1, 0), Position = UDim2.fromOffset(10, 0), BackgroundTransparency = 1, ZIndex = 3,
	Text = "EGG RADAR", TextColor3 = WHITE, Font = Enum.Font.GothamBlack,
	TextSize = 16, TextXAlignment = Enum.TextXAlignment.Left,
}, header)
title_grad = mk("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 130, 190)),
		ColorSequenceKeypoint.new(0.5, WHITE),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(130, 220, 255)),
	}),
}, title)

dragging, drag_from, frame_from = false, nil, nil
header.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging, drag_from, frame_from = true, input.Position, frame.Position
		input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then dragging = false end
		end)
	end
end)
connections[#connections + 1] = UserInputService.InputChanged:Connect(function(input)
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local d = input.Position - drag_from
		frame.Position = UDim2.new(frame_from.X.Scale, frame_from.X.Offset + d.X, frame_from.Y.Scale, frame_from.Y.Offset + d.Y)
	end
end)

status_label = mk("TextLabel", {
	Size = UDim2.new(1, -20, 0, 16), Position = UDim2.fromOffset(10, 26), BackgroundTransparency = 1, ZIndex = 3,
	Text = "Starting", TextColor3 = Color3.fromRGB(200, 230, 255), Font = Enum.Font.GothamMedium,
	TextSize = 12, TextTruncate = Enum.TextTruncate.AtEnd, TextXAlignment = Enum.TextXAlignment.Left,
}, frame)
stats_label = mk("TextLabel", {
	Size = UDim2.new(1, -20, 0, 14), Position = UDim2.fromOffset(10, 42), BackgroundTransparency = 1, ZIndex = 3,
	Text = "", TextColor3 = Color3.fromRGB(255, 170, 205), Font = Enum.Font.Gotham,
	TextSize = 11, TextTruncate = Enum.TextTruncate.AtEnd, TextXAlignment = Enum.TextXAlignment.Left,
}, frame)
set_status = function(t)
	status_label.Text = tostring(t)
	log_dirty = true
end

tabbar = mk("Frame", {
	Size = UDim2.new(1, -16, 0, 26), Position = UDim2.fromOffset(8, 62), BackgroundTransparency = 1, ZIndex = 3,
}, frame)
mk("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder,
}, tabbar)

TABS = { "Radar", "Steal", "Log", "Settings" }
pages, tab_buttons = {}, {}
current_page = "Radar"

function show_page(name)
	current_page = name
	for n, p in pairs(pages) do p.Visible = (n == name) end
	for n, b in pairs(tab_buttons) do
		tween(b, { BackgroundColor3 = (n == name) and ACCENT or DIM, BackgroundTransparency = (n == name) and 0.1 or 0.25 }, 0.12)
	end
	log_dirty = true
end

for i, name in ipairs(TABS) do
	local sf = mk("ScrollingFrame", {
		Position = UDim2.fromOffset(8, 94), Size = UDim2.new(1, -16, 1, -100), CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3, ScrollBarImageColor3 = ACCENT,
		BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, ZIndex = 3,
	}, frame)
	mk("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, sf)
	pages[name] = sf
	local tb = mk("TextButton", {
		Size = UDim2.new(1 / #TABS, -4, 1, 0), LayoutOrder = i, Text = name, BackgroundColor3 = DIM,
		TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 12, ZIndex = 3, AutoButtonColor = false,
	}, tabbar)
	corner(tb)
	tab_buttons[name] = tb
	tb.MouseButton1Click:Connect(function() show_page(name) end)
end

seq = 0
function nxt() seq += 1 return seq end

function row_label(parent, text)
	return mk("TextLabel", {
		Size = UDim2.new(1, -6, 0, 20), LayoutOrder = nxt(), BackgroundTransparency = 1, Text = text, ZIndex = 3,
		TextColor3 = Color3.fromRGB(255, 150, 190), Font = Enum.Font.GothamBold, TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, parent)
end

function row_note(parent, text)
	return mk("TextLabel", {
		Size = UDim2.new(1, -6, 0, 16), LayoutOrder = nxt(), BackgroundTransparency = 1, Text = text, ZIndex = 3,
		TextColor3 = Color3.fromRGB(200, 200, 225), Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, AutomaticSize = Enum.AutomaticSize.Y,
	}, parent)
end

function row_button(parent, text, fn)
	local b = mk("TextButton", {
		Size = UDim2.new(1, -6, 0, 28), LayoutOrder = nxt(), Text = text, BackgroundColor3 = DIM,
		BackgroundTransparency = 0.2, TextColor3 = WHITE, Font = Enum.Font.Gotham, TextSize = 13, ZIndex = 3,
		AutoButtonColor = false,
	}, parent)
	corner(b)
	b.MouseEnter:Connect(function() tween(b, { BackgroundTransparency = 0.02 }, 0.1) end)
	b.MouseLeave:Connect(function() tween(b, { BackgroundTransparency = 0.2 }, 0.1) end)
	b.MouseButton1Click:Connect(fn)
	return b
end

toggle_refreshers = {}
function row_toggle(parent, text, key, on_change)
	local f = mk("TextButton", {
		Size = UDim2.new(1, -6, 0, 30), LayoutOrder = nxt(), Text = "", BackgroundColor3 = DIM,
		BackgroundTransparency = 0.25, AutoButtonColor = false, ZIndex = 3,
	}, parent)
	corner(f)
	mk("TextLabel", {
		Size = UDim2.new(1, -60, 1, 0), Position = UDim2.fromOffset(10, 0), BackgroundTransparency = 1, Text = text,
		TextColor3 = WHITE, Font = Enum.Font.Gotham, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 4,
	}, f)
	local pill = mk("Frame", {
		Size = UDim2.fromOffset(38, 18), Position = UDim2.new(1, -46, 0.5, -9), BorderSizePixel = 0, ZIndex = 4,
		BackgroundColor3 = Color3.fromRGB(70, 64, 96),
	}, f)
	corner(pill, 9)
	local knob = mk("Frame", {
		Size = UDim2.fromOffset(14, 14), Position = UDim2.fromOffset(2, 2), BackgroundColor3 = WHITE, BorderSizePixel = 0, ZIndex = 5,
	}, pill)
	corner(knob, 7)
	local function refresh(animate)
		local on = cfg[key] and true or false
		local pc = on and Color3.fromRGB(60, 200, 140) or Color3.fromRGB(70, 64, 96)
		local kp = on and UDim2.fromOffset(22, 2) or UDim2.fromOffset(2, 2)
		if animate then
			tween(pill, { BackgroundColor3 = pc })
			tween(knob, { Position = kp })
		else
			pill.BackgroundColor3, knob.Position = pc, kp
		end
	end
	f.MouseButton1Click:Connect(function()
		cfg[key] = not cfg[key]
		refresh(true)
		save_cfg()
		if on_change then on_change(cfg[key]) end
	end)
	toggle_refreshers[#toggle_refreshers + 1] = refresh
	refresh(false)
end
sync_toggles = function()
	for _, f in ipairs(toggle_refreshers) do f(true) end
end

function row_input(parent, text, key, on_change)
	local f = mk("Frame", { Size = UDim2.new(1, -6, 0, 28), LayoutOrder = nxt(), BackgroundTransparency = 1, ZIndex = 3 }, parent)
	mk("TextLabel", {
		Size = UDim2.new(0.5, 0, 1, 0), BackgroundTransparency = 1, Text = text, TextColor3 = WHITE, ZIndex = 3,
		Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
	}, f)
	local tb = mk("TextBox", {
		Size = UDim2.new(0.5, 0, 1, 0), Position = UDim2.fromScale(0.5, 0), Text = tostring(cfg[key]),
		BackgroundColor3 = Color3.fromRGB(20, 16, 36), BackgroundTransparency = 0.15, TextColor3 = WHITE,
		Font = Enum.Font.Gotham, TextSize = 12, ClearTextOnFocus = false, ZIndex = 3,
	}, f)
	corner(tb)
	tb.FocusLost:Connect(function()
		cfg[key] = tb.Text
		save_cfg()
		if on_change then on_change() end
	end)
end

function row_cycle(parent, text, key, options, on_change)
	local b
	local function refresh() b.Text = text .. ": " .. tostring(cfg[key]) end
	b = row_button(parent, text, function()
		local idx = 1
		for i, o in ipairs(options) do
			if o == cfg[key] then idx = i end
		end
		cfg[key] = options[idx % #options + 1]
		refresh()
		save_cfg()
		if on_change then on_change() end
	end)
	refresh()
end

detail = mk("Frame", {
	Size = UDim2.fromOffset(300, 268), Position = UDim2.new(0.5, -150, 0.5, -134),
	BackgroundColor3 = Color3.fromRGB(14, 10, 22), BorderSizePixel = 0, Visible = false, ZIndex = 10, Active = true,
}, frame)
corner(detail, 8)
mk("UIStroke", { Color = ACCENT, Thickness = 2 }, detail)
detail_title = mk("TextLabel", {
	Size = UDim2.new(1, -16, 0, 26), Position = UDim2.fromOffset(8, 6), BackgroundTransparency = 1, ZIndex = 11,
	Text = "", TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left,
}, detail)
detail_info = mk("TextLabel", {
	Size = UDim2.new(1, -16, 0, 106), Position = UDim2.fromOffset(8, 34), BackgroundTransparency = 1, ZIndex = 11,
	Text = "", TextColor3 = Color3.fromRGB(220, 220, 230), Font = Enum.Font.Gotham, TextSize = 12,
	TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
}, detail)
detail_row = nil
function detail_button(text, x, w, y, fn)
	local b = mk("TextButton", {
		Size = UDim2.fromOffset(w, 30), Position = UDim2.fromOffset(x, y), Text = text, ZIndex = 11,
		BackgroundColor3 = DIM, TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 12,
	}, detail)
	corner(b)
	b.MouseButton1Click:Connect(fn)
	return b
end
detail_button("COPY JOB ID", 8, 284, 146, function()
	if detail_row and typeof(setclipboard) == "function" then
		pcall(setclipboard, detail_row.job)
		notify("JobId copied")
	end
end)
detail_steal = detail_button("STEAL THIS EGG", 8, 284, 182, function()
	detail.Visible = false
	if detail_row and detail_row.job == game.JobId then task.spawn(steal_row, detail_row) end
end)
detail_steal.BackgroundColor3 = Color3.fromRGB(150, 40, 80)
detail_join = detail_button("JOIN", 8, 140, 220, function()
	detail.Visible = false
	if detail_row then task.spawn(join_job, detail_row.job) end
end)
detail_join.BackgroundColor3 = Color3.fromRGB(150, 100, 20)
detail_button("CLOSE", 152, 140, 220, function() detail.Visible = false end)

function open_details(r)
	detail_row = r
	detail_title.Text = ("%s  %s/s"):format(tostring(r.name), fmt(r.income))
	detail_info.Text = ("%s\n%s\nServer: %s/%s\nSeen %s ago\nJobId: %s"):format(
		r.holder and ("Held by " .. tostring(r.holder)) or "Free on the ground",
		r.rarity and ("%s  -  %s  (entry speed %s)"):format(r.rarity, tostring(r.biome), tostring(r.gate)) or "Egg not in the database",
		tostring(r.players or "?"), tostring(r.maxPlayers or "?"), age_text(os.time() - r.ts), r.job)
	local here = r.job == game.JobId
	detail_join.Text = here and "THIS SERVER" or "JOIN"
	detail_steal.Visible = here
	detail.Visible = true
end

P = pages.Radar
list_box = mk("Frame", {
	Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 100000,
	BackgroundTransparency = 1, ZIndex = 3,
}, P)
mk("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, list_box)

row_pool, row_data = {}, {}
function get_row(i)
	local b = row_pool[i]
	if b then return b end
	b = mk("TextButton", {
		Size = UDim2.new(1, 0, 0, 58), LayoutOrder = i, ZIndex = 3, BackgroundTransparency = 0.2,
		TextColor3 = WHITE, Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, Visible = false,
	}, list_box)
	corner(b)
	mk("Frame", { Name = "Bar", Size = UDim2.new(0, 4, 1, -10), Position = UDim2.fromOffset(4, 5), BorderSizePixel = 0, ZIndex = 4 }, b)
	b.MouseButton1Click:Connect(function()
		local r = row_data[i]
		if r then open_details(r) end
	end)
	row_pool[i] = b
	return b
end

function render_list()
	local rows = build_rows()
	local n = math.min(#rows, RADAR.max_rows)
	for i = 1, n do
		local r = rows[i]
		local held = r.holder ~= nil
		local here = r.job == game.JobId
		row_data[i] = r
		local b = get_row(i)
		b.BackgroundColor3 = held and Color3.fromRGB(80, 26, 52) or Color3.fromRGB(24, 62, 66)
		b.Bar.BackgroundColor3 = TIER_COLOR[r.rarity or ""] or Color3.fromRGB(110, 110, 130)
		b.Text = ("   %s  -  %s/s%s\n   %s\n   %s  |  %s/%s  |  %s ago"):format(
			tostring(r.name), fmt(r.income), here and "  (HERE)" or "",
			r.rarity and (r.rarity .. "  -  " .. tostring(r.biome)) or "unknown egg",
			held and ("HELD by " .. tostring(r.holder)) or "FREE",
			tostring(r.players or "?"), tostring(r.maxPlayers or "?"), age_text(os.time() - r.ts))
		b.Visible = true
	end
	for i = n + 1, #row_pool do
		row_data[i] = nil
		row_pool[i].Visible = false
	end
end

gui_dirty = true
refresh_ui = function() gui_dirty = true end

function stop_all()
	cfg.scan_on, cfg.auto_steal = false, false
	steal_abort = true
	save_cfg()
	sync_toggles()
	set_status("Stopped")
end

row_toggle(P, "Scan all servers (hop)", "scan_on", function(v)
	if v and not running.scan then
		queue_resume()
		task.spawn(scan_loop)
	end
end)
row_toggle(P, "Auto steal on match", "auto_steal")
row_toggle(P, "Ping on match", "ping")
row_toggle(P, "Highlight + tag eggs here", "highlight")
row_input(P, "Show min $/s", "min_show", refresh_ui)
row_input(P, "Show max $/s (0 = none)", "max_show", refresh_ui)
row_input(P, "Show categories (a,b)", "cats", refresh_ui)
row_cycle(P, "Show min rarity", "show_tier", TIER_OPTIONS, refresh_ui)
row_toggle(P, "Strict zone filter (only known biomes)", "zone_strict", refresh_ui)
row_button(P, "Scan this server now", function()
	task.spawn(function()
		wait_ready()
		local eggs = scan_here()
		save_seen()
		refresh_ui()
		set_status(("%d eggs here"):format(#eggs))
	end)
end)
row_button(P, "Clear list", function()
	seen = {}
	save_seen()
	refresh_ui()
end)
row_label(P, "Radar list (tap an entry)")
list_box.LayoutOrder = nxt()

P = pages.Steal
row_label(P, "Match filter (ping + steal)")
row_toggle(P, "Auto steal on match", "auto_steal")
row_input(P, "Match min $/s", "match_min")
row_input(P, "Match max $/s (0 = none)", "match_max")
row_input(P, "Match categories (a,b)", "match_cats")
row_cycle(P, "Match min rarity", "match_tier", TIER_OPTIONS)
row_input(P, "Match biomes (a,b)", "match_biomes")
row_toggle(P, "Bat eggs held by players", "bat_holders")
row_toggle(P, "Pause scan after a steal", "pause_after_steal")
row_toggle(P, "Strict zone filter", "zone_strict")

row_label(P, "Route: egg > long steps > safe zone > base")
row_input(P, "Long steps (each drops + grabs)", "steps")
row_cycle(P, "Move mode", "move_mode", { "tp", "tween" })
row_input(P, "Tween speed (studs/s)", "tween_speed")
route_note = row_note(P, "")
function refresh_route_note()
	route_note.Text = ("Base: %s  |  Safe zone: %s"):format(base_cf and "set" or "NOT SET", safe_cf and "set" or "NOT SET")
end
row_button(P, "Set base here", function()
	local h = hrp()
	if not h then return end
	base_cf = h.CFrame
	cfg.base = { base_cf:GetComponents() }
	save_cfg()
	refresh_route_note()
	notify("Base saved")
end)
row_button(P, "Set safe zone here (stand just OUTSIDE it)", function()
	local h = hrp()
	if not h then return end
	safe_cf = h.CFrame
	cfg.safe = { safe_cf:GetComponents() }
	save_cfg()
	refresh_route_note()
	notify("Safe zone point saved")
end)
refresh_route_note()
row_button(P, "Steal best match here now", function()
	if busy then return end
	task.spawn(function()
		wait_ready()
		local hit = find_match(scan_here())
		if not hit then set_status("No egg here matches the filter") return end
		ping(hit)
		run_steal(hit)
	end)
end)
row_button(P, "Go to base", function()
	if base_cf then move_to(base_cf) else notify("Set your base first") end
end)

row_label(P, "Drop action (used at every step)")
drop_note = row_note(P, "")
function refresh_drop_note()
	if type(cfg.drop_action) == "table" then
		drop_note.Text = "Drop: learned call " .. tostring(cfg.drop_action.label or "?")
	elseif cfg.drop_key ~= "" then
		drop_note.Text = "Drop: key " .. cfg.drop_key
	else
		drop_note.Text = "Drop: RemoteEvent/RF or UnequipTools fallback"
	end
end
refresh_drop_note()
row_input(P, "Drop key (optional, e.g. G)", "drop_key", refresh_drop_note)
row_button(P, "Learn drop (10s): drop an egg by hand", function() learn_drop(10) end)
spy_box = mk("Frame", {
	Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt(),
	BackgroundTransparency = 1, ZIndex = 3,
}, P)
mk("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, spy_box)
spy_render = function()
	for _, c in ipairs(spy_box:GetChildren()) do
		if c:IsA("TextButton") then c:Destroy() end
	end
	for i, cand in ipairs(spy_candidates) do
		if i > 8 then break end
		local b = mk("TextButton", {
			Size = UDim2.new(1, 0, 0, 24), LayoutOrder = i, Text = "use: " .. cand.label, ZIndex = 3,
			BackgroundColor3 = Color3.fromRGB(80, 40, 90), TextColor3 = WHITE, Font = Enum.Font.Gotham, TextSize = 11,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, spy_box)
		corner(b)
		b.MouseButton1Click:Connect(function()
			cfg.drop_action = cand
			save_cfg()
			refresh_drop_note()
			notify("Drop action saved")
		end)
	end
end
row_button(P, "Test drop (hold an egg first)", function()
	task.spawn(function()
		local ok = do_drop({})
		set_status(ok and "Drop worked" or "Drop did not release the egg")
	end)
end)
row_button(P, "Clear learned drop action", function()
	cfg.drop_action = false
	save_cfg()
	refresh_drop_note()
end)
row_label(P, "Discovery (copies text, paste it to me)")
row_button(P, "Dump nearby prompts", dump_prompts)
row_button(P, "Dump eggs here", dump_eggs)

P = pages.Log
log_label = mk("TextLabel", {
	Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt(), BackgroundTransparency = 1,
	Text = "", TextColor3 = Color3.fromRGB(210, 220, 240), Font = Enum.Font.Code, TextSize = 11, TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 3,
}, P)
row_button(P, "Copy log", function()
	notify(copy_text(table.concat(LOG, "\n")) and "Log copied" or "No clipboard here")
end)

P = pages.Settings
row_input(P, "Discord webhook", "webhook")
row_toggle(P, "Anti-AFK", "anti_afk", function(v)
	if v and typeof(getconnections) == "function" then
		pcall(function()
			for _, c in ipairs(getconnections(lp.Idled)) do pcall(function() c:Disable() end) end
		end)
	end
end)
row_input(P, "Resume URL (blank = default)", "self_url")
row_label(P, "Background art")
row_toggle(P, "Anime background", "bg_on", function(v)
	if v then load_bg() else bg_image.Visible = false end
end)
row_input(P, "Image URL (blank = default)", "bg_url", function()
	cfg.bg_loaded_url = ""
	load_bg()
end)
row_button(P, "Hop once", function() task.spawn(hop) end)
row_button(P, "STOP ALL (scan + steal)", stop_all)

function unload(save_flags)
	alive = false
	steal_abort = true
	genv.RADAR_SPY_BUF = nil
	if save_flags then
		cfg.scan_on, cfg.auto_steal = false, false
		save_cfg()
		if has_fs then pcall(writefile, RADAR.boot_file, boot_blob()) end
	end
	for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
	if gui then gui:Destroy() end
end
genv.RADAR_CLEANUP = function() unload(false) end
row_button(P, "Unload", function() unload(true) end)

collapsed = false
mini = mk("TextButton", {
	Size = UDim2.fromOffset(26, 22), Position = UDim2.new(1, -32, 0, 3), Text = "-", ZIndex = 4,
	BackgroundColor3 = DIM, TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 14,
}, frame)
corner(mini)
mini.MouseButton1Click:Connect(function()
	collapsed = not collapsed
	status_label.Visible = not collapsed
	stats_label.Visible = not collapsed
	tabbar.Visible = not collapsed
	bg_layer.Visible = not collapsed
	detail.Visible = false
	if collapsed then
		for _, p in pairs(pages) do p.Visible = false end
	else
		show_page(current_page)
	end
	frame.Size = collapsed and UDim2.fromOffset(W, 28) or UDim2.fromOffset(W, H)
end)

t_anim = 0
connections[#connections + 1] = RunService.Heartbeat:Connect(function(dt)
	if collapsed or not gui.Enabled then return end
	t_anim += dt
	sky_grad.Rotation = 90 + math.sin(t_anim * 0.25) * 25
	bg_image.Position = UDim2.fromScale(-0.06 + math.sin(t_anim * 0.31) * 0.025, -0.06 + math.cos(t_anim * 0.23) * 0.02)
	bg_image.ImageTransparency = 0.05 + (math.sin(t_anim * 0.8) + 1) * 0.03
	title_grad.Offset = Vector2.new(math.sin(t_anim * 0.9) * 0.5, 0)
	for _, p in ipairs(petals) do
		p.y += p.vy * dt
		p.x += (p.vx + math.sin(t_anim * 1.3 + p.ph) * 14) * dt
		if p.y > H + 10 then p.y = -10 p.x = math.random() * W end
		if p.x > W + 10 then p.x = -10 elseif p.x < -10 then p.x = W + 10 end
		p.f.Position = UDim2.fromOffset(p.x, p.y)
		p.f.Rotation += p.spin * dt
	end
end)

task.spawn(function()
	local last = 0
	while alive do
		if gui.Enabled and not collapsed then
			if gui_dirty or os.clock() - last > 5 then
				gui_dirty = false
				last = os.clock()
				pcall(render_list)
				stats_label.Text = stats_text()
			end
			if log_dirty and current_page == "Log" then
				log_dirty = false
				log_label.Text = table.concat(LOG, "\n")
			end
		end
		task.wait(0.3)
	end
end)

marks = {}
task.spawn(function()
	while alive do
		if cfg.highlight and index_ready then
			local eggs = scan_eggs()
			table.sort(eggs, function(a, b) return a.income > b.income end)
			local keep = {}
			for i = 1, math.min(#eggs, 25) do
				local e = eggs[i]
				local part = base_part_of(e.root)
				if part then
					keep[e.root] = true
					local col = TIER_COLOR[e.egg and e.egg.rarity or ""] or Color3.fromRGB(255, 200, 0)
					local m = marks[e.root]
					if not m then
						local h = mk("Highlight", {
							Adornee = e.root, FillColor = col, FillTransparency = 0.6, OutlineColor = WHITE,
							DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
						}, gui)
						local b = mk("BillboardGui", {
							Adornee = part, Size = UDim2.fromOffset(170, 34), StudsOffset = Vector3.new(0, 3, 0), AlwaysOnTop = true,
						}, gui)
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
					m.l.Text = ("%s\n%s/s%s"):format(e.egg and e.egg.name or e.root.Name, fmt(e.income), e.holder and (" - " .. e.holder.Name) or "")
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
			for _, m in pairs(marks) do
				m.h:Destroy()
				m.b:Destroy()
			end
			marks = {}
		end
		task.wait(1.5)
	end
	for _, m in pairs(marks) do
		m.h:Destroy()
		m.b:Destroy()
	end
	marks = {}
end)

connections[#connections + 1] = UserInputService.InputBegan:Connect(function(input, gp)
	if gp then return end
	if input.KeyCode == Enum.KeyCode.RightShift then
		gui.Enabled = not gui.Enabled
	elseif input.KeyCode == Enum.KeyCode.End then
		stop_all()
	end
end)

if cfg.anti_afk and typeof(getconnections) == "function" then
	pcall(function()
		for _, c in ipairs(getconnections(lp.Idled)) do pcall(function() c:Disable() end) end
	end)
end
connections[#connections + 1] = lp.Idled:Connect(function()
	if not cfg.anti_afk then return end
	pcall(function()
		local vu = game:GetService("VirtualUser")
		vu:CaptureController()
		vu:ClickButton2(Vector2.new())
	end)
end)

do
	local ok = pcall(function()
		gui.Parent = (typeof(gethui) == "function" and gethui()) or game:GetService("CoreGui")
	end)
	if not ok or not gui.Parent then gui.Parent = lp:WaitForChild("PlayerGui") end
end
show_page("Radar")
set_status("Ready")
load_bg()
if cfg.scan_on then
	queue_resume()
	task.spawn(scan_loop)
end
log("Loaded. fs=%s queue=%s fireprompt=%s hook=%s", tostring(has_fs), tostring(typeof(queue_on_teleport) == "function"),
	tostring(typeof(fireproximityprompt) == "function"), tostring(typeof(hookmetamethod) == "function"))
