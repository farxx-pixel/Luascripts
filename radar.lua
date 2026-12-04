-- Luau | radar.lua v17 | Delta Fixed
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
	cfg_file = "radar_cfg.json",
	seen_file = "radar_seen.json",
	visited_file = "radar_visited.json",
	boot_file = "radar_boot.json",
	src_file = "radar_src.lua",
	log_max = 80,
}

local GAME = {
	bat_pattern = "bat",
	prompt_radius = 15,
	hover = 3,
	step_wait = 0.12,
	drop_wait = 0.08,
	bat_timeout = 20,
	grab_tries = 4,
}

local cfg = {
	scan_on = false, auto_steal = false, pet_finder = false, bat_holders = true,
	ping = true, webhook = "", match_min = "5b", match_tier = "any", 
	min_show = "0", anti_afk = true, scanned = 0, 
	move_mode = "tp", tween_speed = "150", drop_key = "", 
	self_url = "", bg_on = true, bg_loaded_url = "",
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
local pet_busy = false
local connections = {}
local running = { scan = false }
local skip = {}
local stats = { ok = 0, fail = 0, matches = 0 }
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
		StarterGui:SetCore("SendNotification", { Title = "Divine", Text = text, Duration = 5 })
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

do
	local src = (boot and type(boot.cfg) == "table") and boot.cfg or read_json(RADAR.cfg_file)
	if type(src) == "table" then
		for k, v in pairs(src) do
			local cur = cfg[k]
			if cur ~= nil and type(cur) == type(v) then
				cfg[k] = v
			end
		end
	end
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
		if n == "Plots" or n == "PlacedEggRenders" then return true end
		curr = curr.Parent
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

-- CACHED AUTO SAFE ZONE DETECTOR (Optimized for Delta)
local cached_safe_zone = nil
local function get_safe_zone_pos()
	if cached_safe_zone and cached_safe_zone.Parent then
		return cached_safe_zone.Position
	end
	local sz = workspace:FindFirstChild("SAFE_ZONE", true) or workspace:FindFirstChild("SafeZone", true) or workspace:FindFirstChild("Safe Zone", true)
	if sz and sz:IsA("BasePart") then
		cached_safe_zone = sz
		return sz.Position
	end
	for _, v in ipairs(workspace:GetDescendants()) do
		if v:IsA("BasePart") and (v.Name:lower():find("safe") or v.Name:lower():find("zone")) then
			cached_safe_zone = v
			return v.Position
		end
	end
	return nil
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
		
		if not e.pos or in_base or not steal_prompt then 
			table.remove(out, i) 
		else
			e.prompt = steal_prompt
		end
	end
	return out
end

local function wait_ready()
	wait_loaded()
	task.wait(0.6)
	local t0 = os.clock()
	local first
	while alive and os.clock() - t0 < 5 do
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

local function save_seen()
	local arr = {}
	for _, e in pairs(seen) do arr[#arr + 1] = e end
	write_json(RADAR.seen_file, arr)
end

local function scan_here()
	wait_loaded()
	local eggs = scan_eggs()
	for k, e in pairs(seen) do
		if e.job == game.JobId then seen[k] = nil end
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
	local rows = {}
	for _, e in pairs(seen) do
		if e.income >= min_inc then
			rows[#rows + 1] = e
		end
	end
	table.sort(rows, function(a, b) return a.income > b.income end)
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
	local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=%s&excludeFullGames=true&limit=100"):format(game.PlaceId, order)
	local body = http_get(url)
	if not body then return nil end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, body)
	if ok and type(data) == "table" and type(data.data) == "table" then return data.data end
end

local function refill_pool()
	if pool_busy then return 0 end
	pool_busy = true
	local results, pending = {}, 2
	for _, order in ipairs({ "Asc", "Desc" }) do
		task.spawn(function()
			local ok, list = pcall(fetch_servers, order)
			if ok and list then
				for _, s in ipairs(list) do results[#results + 1] = s end
			end
			pending -= 1
		end)
	end
	local t0 = os.clock()
	while pending > 0 and os.clock() - t0 < 10 do task.wait(0.05) end
	local have, fresh = {}, {}
	for _, id in ipairs(pool) do have[id] = true end
	for _, s in ipairs(results) do
		if type(s) == "table" and type(s.id) == "string" and s.id ~= game.JobId and not visited[s.id] and not have[s.id] then
			fresh[#fresh + 1] = s.id
			have[s.id] = true
		end
	end
	for i = #fresh, 2, -1 do
		local j = math.random(i)
		fresh[i], fresh[j] = fresh[j], fresh[i]
	end
	for _, id in ipairs(fresh) do pool[#pool + 1] = id end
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
	local p = {}
	for i = 1, math.min(#pool, 40) do p[i] = pool[i] end
	return HttpService:JSONEncode({ cfg = cfg, pool = p, visited = visited })
end

local function queue_resume()
	if typeof(queue_on_teleport) ~= "function" then return end
	if has_fs then
		pcall(writefile, RADAR.boot_file, boot_blob())
		pcall(queue_on_teleport, ([[local g=(getgenv and getgenv()) or _G
local ok,d=pcall(function() return game:GetService("HttpService"):JSONDecode(readfile("%s")) end)
if ok then g.RADAR_BOOT=d end
loadstring(game:HttpGet("%s"))()]]):format(RADAR.boot_file, cfg.self_url ~= "" and cfg.self_url or RADAR.self_url))
	end
end

local function persist_all()
	save_cfg()
	save_seen()
	write_json(RADAR.visited_file, visited)
	queue_resume()
end

local function hop()
	if hop_result == "pending" then return false end
	local id = take_from_pool()
	if not id then
		set_status("Fetching servers")
		refill_pool()
		id = take_from_pool()
	end
	if not id then return false end
	if #pool < 12 and not pool_busy then task.spawn(refill_pool) end
	mark_visited(game.JobId)
	mark_visited(id)
	persist_all()
	set_status("Hopping to " .. id:sub(1, 8))
	hop_result = "pending"
	local ok = pcall(TeleportService.TeleportToPlaceInstance, TeleportService, game.PlaceId, id, lp)
	if not ok then hop_result = "idle" return false end
	return true
end

local function wait_teleport()
	local t0 = os.clock()
	while alive and hop_result == "pending" and os.clock() - t0 < 12 do task.wait(0.1) end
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
	if not pcall(TeleportService.TeleportToPlaceInstance, TeleportService, game.PlaceId, job, lp) then 
		hop_result = "idle" 
	end
end

local function scan_loop()
	if running.scan then return end
	running.scan = true
	queue_resume()
	if #pool < 12 and not pool_busy then task.spawn(refill_pool) end
	
	while alive and cfg.scan_on do
		wait_ready()
		if not (alive and cfg.scan_on) then break end
		
		local eggs = scan_here()
		cfg.scanned = (tonumber(cfg.scanned) or 0) + 1
		task.spawn(function() save_seen() save_cfg() end)
		refresh_ui()
		set_status(("%d eggs here"):format(#eggs))
		
		if hop() then
			local r = wait_teleport()
			if r == "flooded" then
				set_status("Teleport flooded, cooling down")
				task.wait(12)
			elseif r == "failed" then
				task.wait(2)
			end
		else
			if hop_result == "pending" then hop_result = "idle" end
			task.wait(2)
		end
	end
	running.scan = false
end

local rp = RaycastParams.new()
rp.FilterType = Enum.RaycastFilterType.Exclude

local function find_prompt_near(pos, radius)
	local best, bd
	for p in pairs(prompts) do
		if p:IsDescendantOf(workspace) and p.Enabled and (p.Name == "CarryAreaEgg" or p.ActionText:lower():find("steal")) then
			local pp = get_prompt_pos(p)
			if pp then
				local d = (pp - pos).Magnitude
				if d <= radius and (not bd or d < bd) then best, bd = p, d end
			end
		end
	end
	return best
end

local function fire_prompt(p)
	if not (p and p.Parent) then return false end
	local hold = p.HoldDuration
	pcall(function() p.HoldDuration = 0 end)
	local ok = false
	if typeof(fireproximityprompt) == "function" then ok = pcall(fireproximityprompt, p) end
	if not ok then
		ok = pcall(function() p:InputHoldBegin() task.wait(0.1) p:InputHoldEnd() end)
	end
	pcall(function() p.HoldDuration = hold end)
	return ok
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

local function holding(baseline)
	if new_tool(baseline) then return true end
	local bp = lp:FindFirstChildOfClass("Backpack")
	if bp then
		for _, t in ipairs(bp:GetChildren()) do
			if t:IsA("Tool") and not baseline[t] and not is_bat(t) then return true end
		end
	end
	return false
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
		local p = (e.prompt and e.prompt.Parent and e.prompt.Enabled) and e.prompt or find_prompt_near(e.pos, GAME.prompt_radius)
		local at = (p and get_prompt_pos(p)) or e.pos
		if not go(CFrame.new(at + Vector3.new(0, GAME.hover, 0))) then return false end
		task.wait(0.1)
		fire_prompt(p)
		if wait_until(function() return holding(baseline) end, 1.4) then
			held_tool = new_tool(baseline)
			return true
		end
	end
	skip[e.root] = os.clock() + 30
	return false
end

local function resolve_path(t)
	local n = game
	for _, name in ipairs(t) do n = n and n:FindFirstChild(name) end
	return n
end

local function do_drop(baseline)
	local function verified() return wait_until(function() return not holding(baseline) end, 1.0) end
	local rf = resolve_path({"ReplicatedStorage", "Packages", "Networking", "RF", "EggWorld", "AskFieldEggDrop"})
	if rf and rf:IsA("RemoteFunction") then
		local tool = held_tool or (new_tool(baseline))
		pcall(function() rf:InvokeServer(tool) end)
		if verified() then return true end
	end
	local hum = humanoid()
	if hum and pcall(hum.UnequipTools, hum) and verified() then return true end
	return false
end

local function deliver(baseline, income)
	local safe_pos = get_safe_zone_pos()
	if not safe_pos then
		notify("Could not find SAFE_ZONE - holding the egg.")
		return true
	end
	
	local h = hrp()
	if not h then return false end
	
	if not go(CFrame.new(safe_pos + Vector3.new(0, GAME.hover, 0))) then
		return false, "move to safe zone failed"
	end
	
	task.wait(GAME.step_wait)
	if not do_drop(baseline) then return false, "drop not confirmed" end
	
	return true
end

local function run_steal(egg)
	if busy then return false end
	busy, steal_abort = true, false
	local ok, res, why = pcall(function()
		if egg.holder and egg.holder ~= lp then
			set_status("Batting " .. egg.holder.Name)
			local target = egg.holder
			local baseline = tool_snapshot()
			local t0 = os.clock()
			while alive and not steal_abort and os.clock() - t0 < GAME.bat_timeout do
				local tc = target.Character
				local th = tc and tc:FindFirstChild("HumanoidRootPart")
				if not th then return false, "holder left" end
				local bat = lp.Character:FindFirstChildOfClass("Tool") or lp:FindFirstChildOfClass("Backpack"):FindFirstChildWhichIsA("Tool")
				if bat and is_bat(bat) then
					if bat.Parent ~= lp.Character then humanoid():EquipTool(bat) end
					move_to(th.CFrame * CFrame.new(0, 0, 3))
					pcall(function() bat:Activate() end)
				end
				task.wait(0.15)
			end
		end
		set_status(("Stealing %s/s egg"):format(fmt(egg.income)))
		local baseline = tool_snapshot()
		if not grab(egg, baseline) then return false, "grab failed" end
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

local function find_match(eggs)
	local min_inc = parse_amount(cfg.match_min) or 0
	local h = hrp()
	local best, best_score
	for _, e in ipairs(eggs) do
		local blocked = skip[e.root] and skip[e.root] > os.clock()
		local dist = h and (e.pos - h.Position).Magnitude or 9999
		if e.holder ~= lp and not blocked and e.income >= min_inc and tier_ok(e.egg and e.egg.rarity, cfg.match_tier) then
			local score = e.income
			if e.holder then score = score * 0.6 end
			score = score / (1 + dist / 200)
			if not best_score or score > best_score then best, best_score = e, score end
		end
	end
	return best
end

local function auto_steal_loop()
	while alive and cfg.auto_steal do
		local eggs = scan_here()
		if #eggs > 0 then
			local target = find_match(eggs)
			if target then
				run_steal(target)
				skip[target.root] = os.clock() + 30
			end
		else
			set_status("No valid wild eggs in server.")
			task.wait(2)
		end
		task.wait(1)
	end
end

local function pet_finder_loop()
	while alive and cfg.pet_finder do
		local min_val = parse_amount(cfg.match_min) or 0
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= lp and plr.Character then
				for _, obj in ipairs(plr.Character:GetChildren()) do
					if obj:IsA("Tool") and not is_bat(obj) then
						local label = obj:FindFirstChildWhichIsA("TextLabel", true)
						if label and parse_income(label.Text) >= min_val then
							set_status("Targeting pet: " .. obj.Name)
							run_steal({ holder = plr, income = parse_income(label.Text), root = obj })
							break
						end
					end
				end
			end
		end
		task.wait(1)
	end
end

local ACCENT, DIM = Color3.fromRGB(170, 90, 240), Color3.fromRGB(26, 22, 44)
local WHITE = Color3.new(1, 1, 1)
local cam = workspace.CurrentCamera
local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)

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

gui = mk("ScreenGui", { Name = "DivineUI", ResetOnSpawn = false, DisplayOrder = 999 }, nil)

frame = mk("Frame", {
	Size = UDim2.fromOffset(420, 320), Position = UDim2.new(0, 16, 0.08, 0),
	BackgroundColor3 = Color3.fromRGB(20, 16, 36), BorderSizePixel = 0, Active = true, ClipsDescendants = true,
}, gui)
corner(frame, 10)
mk("UIStroke", { Color = ACCENT, Thickness = 2, Transparency = 0.2 }, frame)

header = mk("Frame", { Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1, ZIndex = 2 }, frame)
title = mk("TextLabel", {
	Size = UDim2.new(1, -44, 1, 0), Position = UDim2.fromOffset(10, 0), BackgroundTransparency = 1, ZIndex = 3,
	Text = "DIVINE", TextColor3 = WHITE, Font = Enum.Font.GothamBlack,
	TextSize = 16, TextXAlignment = Enum.TextXAlignment.Left,
}, header)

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

TABS = { "Home", "Auto Steal", "Finder", "Pet Finder", "Settings" }
pages, tab_buttons = {}, {}
current_page = "Home"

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
		TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 11, ZIndex = 3, AutoButtonColor = false,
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

P = pages.Home
local session_start = tick()
local home_stats_label = row_note(P, "")
row_button(P, "Rejoin", function() pcall(function() game:GetService("TeleportService"):Teleport(game.PlaceId, lp) end) end)
row_button(P, "Server Hop", function() task.spawn(hop) end)

task.spawn(function()
	while alive do
		if current_page == "Home" and not collapsed then
			local time_elapsed = math.floor(tick() - session_start)
			home_stats_label.Text = ("Stolen: %d | Failed: %d | Time: %ds"):format(stats.ok, stats.fail, time_elapsed)
		end
		task.wait(1)
	end
end)

P = pages["Auto Steal"]
row_toggle(P, "Auto Steal (Auto-Pilot)", "auto_steal", function(v)
	if v then task.spawn(auto_steal_loop) end
end)
row_toggle(P, "Steal from players (Bat)", "bat_holders")
row_cycle(P, "Move to egg", "move_mode", { "tp", "tween" })
row_input(P, "Min value /s", "match_min")

P = pages["Finder"]
row_toggle(P, "Auto Server Hop", "scan_on", function(v)
	if v and not running.scan then queue_resume(); task.spawn(scan_loop) end
end)
row_input(P, "Min Value /s", "min_show", refresh_ui)
row_label(P, "Found Eggs")

finder_list = mk("Frame", { Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 10000, BackgroundTransparency = 1, ZIndex = 3 }, P)
mk("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, finder_list)

task.spawn(function()
	while alive do
		if current_page == "Finder" and not collapsed then
			for _, c in ipairs(finder_list:GetChildren()) do
				if c:IsA("TextButton") then c:Destroy() end
			end
			local rows = build_rows()
			for _, e in ipairs(rows) do
				local row = mk("TextButton", { Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = Color3.fromRGB(30, 25, 50), Text = "", ZIndex = 3 }, finder_list)
				corner(row)
				mk("TextLabel", { Size = UDim2.new(0.7, 0, 1, 0), Position = UDim2.fromOffset(10, 0), Text = ("%s - %s/s (%s)"):format(tostring(e.name), fmt(e.income), e.job:sub(1, 8)), TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1 }, row)
				local join_btn = mk("TextButton", { Size = UDim2.new(0.3, -10, 0, 24), Position = UDim2.new(0.7, 0, 0.5, -12), Text = "JOIN", BackgroundColor3 = ACCENT, TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 12 }, row)
				join_btn.MouseButton1Click:Connect(function() task.spawn(join_job, e.job) end)
			end
		end
		task.wait(2)
	end
end)

P = pages["Pet Finder"]
row_toggle(P, "Auto Pet Steal", "pet_finder", function(v)
	if v then task.spawn(pet_finder_loop) end
end)
row_input(P, "Min pet value /s", "match_min")
row_label(P, "Detects pets held by other players and uses your bat to steal them automatically.")

P = pages.Settings
row_toggle(P, "Anti-AFK", "anti_afk")
row_input(P, "Discord Webhook", "webhook")
row_button(P, "Unload", function() unload(true) end)

gui_dirty = true
refresh_ui = function() gui_dirty = true end

function stop_all()
	cfg.scan_on, cfg.auto_steal, cfg.pet_finder = false, false, false
	steal_abort = true
	save_cfg()
	sync_toggles()
	set_status("Stopped")
end

function unload(save_flags)
	alive = false
	steal_abort = true
	if save_flags then
		cfg.scan_on, cfg.auto_steal, cfg.pet_finder = false, false, false
		save_cfg()
	end
	for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
	if gui then gui:Destroy() end
end
genv.RADAR_CLEANUP = function() unload(false) end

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
	if collapsed then
		for _, p in pairs(pages) do p.Visible = false end
	else
		show_page(current_page)
	end
	frame.Size = collapsed and UDim2.fromOffset(420, 28) or UDim2.fromOffset(420, 320)
end)

task.spawn(function()
	local last = 0
	while alive do
		if gui.Enabled and not collapsed then
			if gui_dirty or os.clock() - last > 5 then
				gui_dirty = false
				last = os.clock()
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
show_page("Home")
set_status("Ready")
if cfg.scan_on then
	queue_resume()
	task.spawn(scan_loop)
end
