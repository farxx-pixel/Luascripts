-- Luau | sae.lua | Roblox executor (Delta) | Steal an Egg helper (farm, filters, finder, live feed, scanner)
-- Loaded by loader.lua, which also saves a copy as "sae.lua" in the executor workspace so hops can resume.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

if not game:IsLoaded() then game.Loaded:Wait() end
local lp = Players.LocalPlayer
if not lp.Character then lp.CharacterAdded:Wait() end

local genv = (typeof(getgenv) == "function" and getgenv()) or _G
if genv.SAE_CLEANUP then pcall(genv.SAE_CLEANUP) end

-- ===== game-specific values (nil = UNSET, nothing here is measured on a real build) =====
local GAME = {
	script_file = "sae.lua",
	cfg_file = "sae_cfg.json",
	visited_file = "sae_visited.json",
	recon_file = "sae_recon.txt",
	bat_pattern = "bat",            -- substring of the bat Tool name (assumption)
	drop_remote_path = nil,         -- UNSET: e.g. "ReplicatedStorage.Remotes.Drop"; nil = Humanoid:UnequipTools()
	drop_remote_args = nil,         -- UNSET: table of FireServer args
	base_skip_radius = 40,          -- assumption: ignore eggs this close to your saved base
	load_wait = 6,                  -- seconds to let a new server load before scanning
	step_wait = 0.12,
	farm_delay = 0.6,
	bat_timeout = 20,
}

local cfg = {
	auto_farm = false,
	min_income = "0",
	categories = "",
	finder = false,
	finder_min = "5b",
	esp = false,
	drop_at_base = false,
	anti_afk = true,
	webhook = "",
	base = nil,
	feed_url = "",          -- UNSET: https://your-host, no trailing slash
	client_key = "",
	scanner_key = "",
	feed_on = false,
	feed_auto_join = false,
	scanner_mode = false,
	report_min = "1b",
	pending_job = "",
}

-- ===== pure helpers =====
local SUFFIX = { [""] = 1, k = 1e3, m = 1e6, b = 1e9, t = 1e12, qa = 1e15, qi = 1e18 }

-- "$5B/s", "1,5B /sec" style text -> number per second, or nil
local function parse_income(text)
	if type(text) ~= "string" then return nil end
	local t = (text:gsub(",", ""))
	local num, suf = t:match("([%d%.]+)%s*(%a-)%s*/%s*[sS]")
	if not num then return nil end
	local n, mult = tonumber(num), SUFFIX[suf:lower()]
	if not n or not mult then return nil end
	return n * mult
end

-- UI input "5b", "500m", "1.5t", "2500000" -> number
local function parse_amount(s)
	local t = (tostring(s):lower():gsub("[%s,%$]", ""))
	local num, suf = t:match("^([%d%.]+)(%a*)$")
	local n, mult = tonumber(num), SUFFIX[suf or ""]
	if not n or not mult then return nil end
	return n * mult
end

local function fmt(n)
	local names = { { 1e18, "Qi" }, { 1e15, "Qa" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }
	for _, p in ipairs(names) do
		if n >= p[1] then return ("%.2f%s"):format(n / p[1], p[2]) end
	end
	return tostring(n)
end

local function parsed_cats()
	local t = {}
	for c in tostring(cfg.categories):gmatch("[^,]+") do
		c = c:lower():match("^%s*(.-)%s*$")
		if c ~= "" then t[#t + 1] = c end
	end
	return t
end

local function passes(egg, min_income, cats)
	if egg.income < min_income then return false end
	if #cats == 0 then return true end
	for _, c in ipairs(cats) do
		if egg.text:find(c, 1, true) then return true end
	end
	return false
end

-- ===== files / notifications =====
local has_fs = typeof(writefile) == "function" and typeof(readfile) == "function" and typeof(isfile) == "function"

local function read_json(path)
	if has_fs and isfile(path) then
		local ok, d = pcall(function() return HttpService:JSONDecode(readfile(path)) end)
		if ok then return d end
	end
end

local function write_json(path, t)
	if has_fs then pcall(writefile, path, HttpService:JSONEncode(t)) end
end

local function notify(title, text)
	pcall(function()
		StarterGui:SetCore("SendNotification", { Title = title, Text = text, Duration = 5 })
	end)
end

local set_status = function(_) end
local alive = true
local busy = false
local running = { farm = false, finder = false, feed = false, scanner = false }
local skip = {}
local base_cf = nil
local connections = {}

local function save_cfg()
	local out = {}
	for k, v in pairs(cfg) do out[k] = v end
	write_json(GAME.cfg_file, out)
end

do
	local saved = read_json(GAME.cfg_file)
	if saved then for k, v in pairs(saved) do if cfg[k] ~= nil or k == "base" then cfg[k] = v end end end
	if type(cfg.base) == "table" and #cfg.base == 12 then base_cf = CFrame.new(table.unpack(cfg.base)) end
end

-- ===== character helpers =====
local function hrp()
	local c = lp.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function tp(cf)
	local h = hrp()
	if h then
		h.CFrame = cf
		h.AssemblyLinearVelocity = Vector3.zero
	end
end

local function fire_prompt(p)
	if p and typeof(fireproximityprompt) == "function" then pcall(fireproximityprompt, p) end
end

-- ===== egg discovery (label based, no hardcoded model names) =====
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

local function pos_of(root)
	if root:IsA("BasePart") then return root.Position end
	if root:IsA("Model") then return root:GetPivot().Position end
	local h = root:FindFirstChild("Handle")
	return h and h:IsA("BasePart") and h.Position or nil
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

local function scan_eggs()
	local found, out = {}, {}
	for _, inst in ipairs(workspace:GetDescendants()) do
		if inst:IsA("TextLabel") then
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
		end
	end
	for i = #out, 1, -1 do
		local e = out[i]
		local texts = { e.root.Name:lower() }
		for _, d in ipairs(e.root:GetDescendants()) do
			if d:IsA("TextLabel") and d.Text ~= "" then texts[#texts + 1] = d.Text:lower() end
		end
		e.text = table.concat(texts, " ")
		e.prompt = e.root:FindFirstChildWhichIsA("ProximityPrompt", true)
		e.pos = pos_of(e.root)
		e.holder = holder_of(e.root)
		if not e.pos then table.remove(out, i) end
	end
	return out
end

local function find_prompt_near(pos, radius)
	local best, bd
	for _, d in ipairs(workspace:GetDescendants()) do
		if d:IsA("ProximityPrompt") and d.Enabled then
			local p = d.Parent
			local pp = p and ((p:IsA("BasePart") and p.Position) or (p:IsA("Attachment") and p.WorldPosition))
			if pp then
				local dist = (pp - pos).Magnitude
				if dist <= radius and (not bd or dist < bd) then best, bd = d, dist end
			end
		end
	end
	return best
end

local function near_base(pos)
	return base_cf ~= nil and (pos - base_cf.Position).Magnitude < GAME.base_skip_radius
end

local function farm_targets()
	local min_inc = parse_amount(cfg.min_income) or 0
	local cats = parsed_cats()
	local h = hrp()
	local list = {}
	for _, e in ipairs(scan_eggs()) do
		local blocked = skip[e.root] and skip[e.root] > os.clock()
		if not e.holder and not blocked and not near_base(e.pos) and passes(e, min_inc, cats) then
			e.dist = h and (e.pos - h.Position).Magnitude or 0
			list[#list + 1] = e
		end
	end
	table.sort(list, function(a, b)
		if a.income ~= b.income then return a.income > b.income end
		return a.dist < b.dist
	end)
	return list
end

-- ===== grab / drop / return =====
local function tool_snapshot()
	local s = {}
	local c = lp.Character
	if c then for _, t in ipairs(c:GetChildren()) do if t:IsA("Tool") then s[t] = true end end end
	return s
end

local function is_bat(t) return t.Name:lower():find(GAME.bat_pattern, 1, true) ~= nil end

local function holding(baseline)
	local c = lp.Character
	if c then
		for _, t in ipairs(c:GetChildren()) do
			if t:IsA("Tool") and not baseline[t] and not is_bat(t) then return true end
		end
	end
	for _, e in ipairs(scan_eggs()) do
		if e.holder == lp then return true end
	end
	return false
end

local function grab(e, baseline)
	for _ = 1, 4 do
		tp(CFrame.new(e.pos + Vector3.new(0, 3, 0)))
		task.wait(0.15)
		local p = (e.prompt and e.prompt.Parent) and e.prompt or find_prompt_near(e.pos, 15)
		fire_prompt(p)
		task.wait(0.25)
		if holding(baseline) then return true end
		e.pos = pos_of(e.root) or e.pos
	end
	skip[e.root] = os.clock() + 10
	return false
end

local function resolve(path)
	local node = game
	for part in path:gmatch("[^%.]+") do node = node and node:FindFirstChild(part) end
	return node
end

local function do_drop()
	if GAME.drop_remote_path then
		local r = resolve(GAME.drop_remote_path)
		if r and r:IsA("RemoteEvent") then
			r:FireServer(table.unpack(GAME.drop_remote_args or {}))
			return
		end
	end
	local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
	if hum then hum:UnequipTools() end
end

local function regrab()
	local h = hrp()
	if not h then return end
	local best
	for _, e in ipairs(scan_eggs()) do
		if not e.holder and (e.pos - h.Position).Magnitude < 30 and (not best or e.income > best.income) then
			best = e
		end
	end
	if best then
		fire_prompt((best.prompt and best.prompt.Parent) and best.prompt or find_prompt_near(best.pos, 15))
		return
	end
	local bp = lp:FindFirstChildOfClass("Backpack")
	local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
	if bp and hum then
		for _, t in ipairs(bp:GetChildren()) do
			if t:IsA("Tool") and not is_bat(t) then hum:EquipTool(t) return end
		end
	end
end

-- 3 quick legs toward base; after legs 1 and 2: drop, then grab again
local function return_to_base()
	if not base_cf then notify("SAE", "Set your base first") return false end
	local h = hrp()
	if not h then return false end
	local start = h.CFrame
	for i = 1, 3 do
		if i < 3 then
			tp(start:Lerp(base_cf, i / 3) + Vector3.new(0, 3, 0))
			task.wait(GAME.step_wait)
			do_drop()
			task.wait(0.08)
			regrab()
			task.wait(0.08)
		else
			tp(base_cf)
		end
	end
	if cfg.drop_at_base then task.wait(0.15) do_drop() end
	return true
end

-- ===== bat steal =====
local function find_bat()
	local function scan(container)
		if container then
			for _, t in ipairs(container:GetChildren()) do
				if t:IsA("Tool") and is_bat(t) then return t end
			end
		end
	end
	return scan(lp.Character) or scan(lp:FindFirstChildOfClass("Backpack"))
end

local function equip_bat()
	local t = find_bat()
	if not t then return nil end
	local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
	if hum and t.Parent ~= lp.Character then hum:EquipTool(t) end
	return t
end

local function steal_from_holder(egg)
	local target = egg.holder
	local baseline = tool_snapshot()
	local t0 = os.clock()
	while alive and os.clock() - t0 < GAME.bat_timeout do
		local tc = target.Character
		local th = tc and tc:FindFirstChild("HumanoidRootPart")
		if not th then return false end
		local bat = equip_bat()
		if not bat then notify("SAE", "No bat found in inventory") return false end
		local free
		for _, e in ipairs(scan_eggs()) do
			if not e.holder and (e.pos - th.Position).Magnitude < 60 and e.income >= egg.income * 0.5 then
				free = e
				break
			end
		end
		if free then
			if grab(free, baseline) then return return_to_base() end
		else
			tp(th.CFrame * CFrame.new(0, 0, 3))
			pcall(function() bat:Activate() end)
		end
		task.wait(0.15)
	end
	return false
end

-- ===== server finder =====
local visited = read_json(GAME.visited_file) or {}

local function mark_visited(id)
	visited[id] = os.time()
	for k, t in pairs(visited) do
		if os.time() - t > 3600 then visited[k] = nil end
	end
	write_json(GAME.visited_file, visited)
end

local function http_get(url)
	local ok, body = pcall(function() return game:HttpGet(url) end)
	if ok and body then return body end
	local req = request or http_request
	if req then
		local ok2, r = pcall(req, { Url = url, Method = "GET" })
		if ok2 and r and r.StatusCode == 200 then return r.Body end
	end
end

local function pick_server()
	local cursor, pool = nil, {}
	for _ = 1, 3 do
		local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100%s")
			:format(game.PlaceId, cursor and ("&cursor=" .. cursor) or "")
		local body = http_get(url)
		if not body then break end
		local ok, data = pcall(HttpService.JSONDecode, HttpService, body)
		if not ok or type(data) ~= "table" or not data.data then break end
		for _, s in ipairs(data.data) do
			if s.id ~= game.JobId and not visited[s.id] and s.playing and s.maxPlayers and s.playing < s.maxPlayers then
				pool[#pool + 1] = s
			end
		end
		cursor = data.nextPageCursor
		if not cursor then break end
		task.wait(0.5)
	end
	if #pool == 0 then return nil end
	return pool[math.random(#pool)].id
end

local queued = false
local function queue_resume()
	if not queued and typeof(queue_on_teleport) == "function" and has_fs and isfile(GAME.script_file) then
		queue_on_teleport(('loadstring(readfile("%s"))()'):format(GAME.script_file))
		queued = true
	end
end

local function hop()
	local id = pick_server()
	if not id then
		set_status("No servers returned, retrying")
		task.wait(5)
		return false
	end
	mark_visited(game.JobId)
	mark_visited(id)
	save_cfg()
	queue_resume()
	set_status("Hopping to " .. id:sub(1, 8))
	pcall(TeleportService.TeleportToPlaceInstance, TeleportService, game.PlaceId, id, lp)
	return true
end

local function find_jackpot()
	local min_inc = parse_amount(cfg.finder_min) or 5e9
	local best
	for _, e in ipairs(scan_eggs()) do
		if e.income >= min_inc and e.holder ~= lp and (not best or e.income > best.income) then best = e end
	end
	return best
end

local function send_webhook(egg)
	if cfg.webhook == "" then return end
	local req = request or http_request
	if not req then return end
	pcall(req, {
		Url = cfg.webhook,
		Method = "POST",
		Headers = { ["Content-Type"] = "application/json" },
		Body = HttpService:JSONEncode({
			content = ("Egg %s/s | PlaceId %d | JobId %s | holder: %s"):format(
				fmt(egg.income), game.PlaceId, game.JobId, egg.holder and egg.holder.Name or "none"),
		}),
	})
end

local function run_jackpot(egg)
	busy = true
	notify("SAE", ("Found %s/s egg"):format(fmt(egg.income)))
	send_webhook(egg)
	if egg.holder and egg.holder ~= lp then
		set_status("Batting " .. egg.holder.Name)
		steal_from_holder(egg)
	else
		set_status("Grabbing jackpot egg")
		if grab(egg, tool_snapshot()) then return_to_base() end
	end
	busy = false
end

local function finder_loop()
	running.finder = true
	while alive and cfg.finder do
		set_status("Scanning server...")
		task.wait(GAME.load_wait)
		local hit = find_jackpot()
		if hit then
			cfg.finder = false
			save_cfg()
			run_jackpot(hit)
			break
		end
		if hop() then task.wait(20) end
	end
	running.finder = false
end

local function farm_loop()
	running.farm = true
	while alive and cfg.auto_farm do
		if busy then
			task.wait(0.5)
		else
			local e = farm_targets()[1]
			if e then
				set_status(("Grabbing %s/s egg"):format(fmt(e.income)))
				if grab(e, tool_snapshot()) then return_to_base() end
			else
				set_status("No eggs match the filter")
			end
			task.wait(GAME.farm_delay)
		end
	end
	running.farm = false
end

-- ===== live feed: scanner accounts report, this client polls and joins =====
local function api(method, path, header, body)
	local base = (cfg.feed_url:gsub("/+$", ""))
	local req = request or http_request
	if base == "" or not req then return nil end
	local headers = { ["Content-Type"] = "application/json" }
	if header then headers[header[1]] = header[2] end
	local ok, r = pcall(req, {
		Url = base .. path, Method = method, Headers = headers,
		Body = body and HttpService:JSONEncode(body) or nil,
	})
	local code = ok and r and r.StatusCode or 0
	if code < 200 or code >= 300 then return nil end
	local ok2, data = pcall(HttpService.JSONDecode, HttpService, r.Body)
	return ok2 and data or nil
end

-- scanner side (alt accounts)
local function report_eggs()
	local min_inc = parse_amount(cfg.report_min) or 1e9
	local sent = 0
	for _, e in ipairs(scan_eggs()) do
		if e.income >= min_inc and sent < 20 then
			api("POST", "/report", { "x-scanner-key", cfg.scanner_key }, {
				placeId = game.PlaceId,
				jobId = game.JobId,
				income = e.income,
				name = e.root.Name,
				holder = e.holder and e.holder.Name or nil,
				text = e.text:sub(1, 200),
				players = #Players:GetPlayers(),
				maxPlayers = Players.MaxPlayers,
			})
			sent += 1
		end
	end
	return sent
end

local function scanner_loop()
	running.scanner = true
	while alive and cfg.scanner_mode do
		task.wait(GAME.load_wait)
		local n = report_eggs()
		set_status(("Scanner: reported %d eggs"):format(n))
		if hop() then task.wait(20) else task.wait(15) end
	end
	running.scanner = false
end

-- client side (your main account)
local feed = { list = {}, joining = false }

local function feed_poll()
	local min_inc = parse_amount(cfg.finder_min) or 5e9
	local data = api("GET", ("/feed?min=%.0f&limit=20"):format(min_inc), { "x-client-key", cfg.client_key })
	if type(data) ~= "table" or type(data.eggs) ~= "table" then return nil end
	local cats, out = parsed_cats(), {}
	for _, e in ipairs(data.eggs) do
		local ok = type(e.jobId) == "string" and type(e.income) == "number"
			and not visited[e.jobId] and e.jobId ~= game.JobId
		if ok and #cats > 0 then
			local hay = ((e.name or "") .. " " .. (e.text or "")):lower()
			ok = false
			for _, c in ipairs(cats) do
				if hay:find(c, 1, true) then ok = true break end
			end
		end
		if ok then out[#out + 1] = e end
	end
	return out
end

local function join_feed(e)
	if feed.joining then return end
	feed.joining = true
	cfg.pending_job = e.jobId
	save_cfg()
	mark_visited(e.jobId)
	queue_resume()
	set_status(("Joining %s/s server"):format(fmt(e.income)))
	local ok = pcall(TeleportService.TeleportToPlaceInstance, TeleportService, game.PlaceId, e.jobId, lp)
	if not ok then
		cfg.pending_job = ""
		save_cfg()
		feed.joining = false
		return
	end
	task.delay(30, function() feed.joining = false end)
end

local function feed_loop()
	running.feed = true
	while alive and cfg.feed_on do
		local list = feed_poll()
		if list then
			feed.list = list
			local best = list[1]
			set_status(best
				and ("Feed: %d eggs, best %s/s %s"):format(#list, fmt(best.income), best.name or "")
				or "Feed: nothing matches")
			if best and cfg.feed_auto_join and not busy and not feed.joining then join_feed(best) end
		else
			set_status("Feed unreachable, check URL and key")
		end
		task.wait(3)
	end
	running.feed = false
end

local function resume_pending()
	local job = cfg.pending_job
	if job == "" then return end
	cfg.pending_job = ""
	save_cfg()
	if game.JobId ~= job then return end
	busy = true
	task.spawn(function()
		task.wait(GAME.load_wait)
		local hit = find_jackpot()
		if hit then
			run_jackpot(hit)
		else
			api("POST", "/dead", { "x-client-key", cfg.client_key }, { jobId = job })
			set_status("Egg already gone, back to the feed")
		end
		busy = false
	end)
end

connections[#connections + 1] = TeleportService.TeleportInitFailed:Connect(function(player, result)
	if player ~= lp then return end
	local job = cfg.pending_job
	cfg.pending_job = ""
	feed.joining = false
	save_cfg()
	if job ~= "" then api("POST", "/dead", { "x-client-key", cfg.client_key }, { jobId = job }) end
	set_status("Join failed: " .. tostring(result))
end)

-- ===== recon dump (finds the real names for the GAME table) =====
local function recon()
	local lines = { ("PlaceId=%d JobId=%s"):format(game.PlaceId, game.JobId) }
	local n = 0
	for _, d in ipairs(workspace:GetDescendants()) do
		if d:IsA("ProximityPrompt") then
			n += 1
			if n <= 300 then
				lines[#lines + 1] = ("PROMPT %s | action=%q object=%q hold=%s"):format(
					d:GetFullName(), d.ActionText, d.ObjectText, tostring(d.HoldDuration))
			end
		end
	end
	n = 0
	for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
		if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
			n += 1
			if n <= 300 then lines[#lines + 1] = ("REMOTE %s (%s)"):format(d:GetFullName(), d.ClassName) end
		end
	end
	for _, e in ipairs(scan_eggs()) do
		lines[#lines + 1] = ("EGG %s | income=%s | pos=%s | holder=%s | text=%s"):format(
			e.root:GetFullName(), fmt(e.income), tostring(e.pos), e.holder and e.holder.Name or "none", e.text:sub(1, 120))
	end
	local bp = lp:FindFirstChildOfClass("Backpack")
	if bp then for _, t in ipairs(bp:GetChildren()) do lines[#lines + 1] = "TOOL " .. t.Name end end
	local out = table.concat(lines, "\n")
	if has_fs then pcall(writefile, GAME.recon_file, out) end
	print(out)
	notify("SAE", has_fs and ("Recon saved: " .. GAME.recon_file) or "Recon printed to console")
end

-- ===== ESP =====
local esp = {}
local gui

local function esp_clear()
	for _, h in pairs(esp) do h:Destroy() end
	esp = {}
end

local function esp_update()
	local min_inc, cats = parse_amount(cfg.min_income) or 0, parsed_cats()
	local seen = {}
	for _, e in ipairs(scan_eggs()) do
		if passes(e, min_inc, cats) then
			seen[e.root] = true
			if not esp[e.root] then
				local h = Instance.new("Highlight")
				h.Adornee = e.root
				h.FillColor = Color3.fromRGB(255, 200, 0)
				h.FillTransparency = 0.6
				h.OutlineColor = Color3.new(1, 1, 1)
				h.Parent = gui
				esp[e.root] = h
			end
		end
	end
	for r, h in pairs(esp) do
		if not seen[r] then h:Destroy() esp[r] = nil end
	end
end

-- ===== UI =====
local function mk(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end

gui = mk("ScreenGui", { Name = "SAE", ResetOnSpawn = false }, nil)
local okp = pcall(function() gui.Parent = (typeof(gethui) == "function" and gethui()) or game:GetService("CoreGui") end)
if not okp or not gui.Parent then gui.Parent = lp:WaitForChild("PlayerGui") end

local frame = mk("Frame", {
	Size = UDim2.fromOffset(290, 400), Position = UDim2.new(0, 20, 0.2, 0),
	BackgroundColor3 = Color3.fromRGB(24, 24, 32), BorderSizePixel = 0, Active = true, Draggable = true,
}, gui)
mk("UICorner", { CornerRadius = UDim.new(0, 8) }, frame)
mk("TextLabel", {
	Size = UDim2.new(1, -40, 0, 28), Position = UDim2.fromOffset(8, 0), BackgroundTransparency = 1,
	Text = "Steal an Egg helper", TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold,
	TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left,
}, frame)
local status_label = mk("TextLabel", {
	Size = UDim2.new(1, -16, 0, 30), Position = UDim2.fromOffset(8, 30), BackgroundTransparency = 1,
	Text = "Idle", TextColor3 = Color3.fromRGB(180, 220, 255), Font = Enum.Font.Gotham,
	TextSize = 12, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
}, frame)
set_status = function(t) status_label.Text = t end

local scroll = mk("ScrollingFrame", {
	Position = UDim2.fromOffset(6, 66), Size = UDim2.new(1, -12, 1, -72), CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 4, BackgroundTransparency = 1, BorderSizePixel = 0,
}, frame)
mk("UIListLayout", { Padding = UDim.new(0, 4) }, scroll)

local collapsed = false
local mini = mk("TextButton", {
	Size = UDim2.fromOffset(26, 22), Position = UDim2.new(1, -32, 0, 3), Text = "-",
	BackgroundColor3 = Color3.fromRGB(50, 50, 66), TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 14,
}, frame)
mini.MouseButton1Click:Connect(function()
	collapsed = not collapsed
	scroll.Visible = not collapsed
	status_label.Visible = not collapsed
	frame.Size = collapsed and UDim2.fromOffset(290, 28) or UDim2.fromOffset(290, 400)
end)

local function row_button(text, fn)
	local b = mk("TextButton", {
		Size = UDim2.new(1, -6, 0, 28), Text = text, BackgroundColor3 = Color3.fromRGB(50, 50, 66),
		TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.Gotham, TextSize = 13,
	}, scroll)
	mk("UICorner", { CornerRadius = UDim.new(0, 6) }, b)
	b.MouseButton1Click:Connect(fn)
	return b
end

local function row_toggle(text, key, on_change)
	local b
	local function refresh()
		b.Text = text .. ": " .. (cfg[key] and "ON" or "OFF")
		b.BackgroundColor3 = cfg[key] and Color3.fromRGB(40, 110, 70) or Color3.fromRGB(50, 50, 66)
	end
	b = row_button(text, function()
		cfg[key] = not cfg[key]
		refresh()
		save_cfg()
		if on_change then on_change(cfg[key]) end
	end)
	refresh()
end

local function row_input(text, key)
	local f = mk("Frame", { Size = UDim2.new(1, -6, 0, 28), BackgroundTransparency = 1 }, scroll)
	mk("TextLabel", {
		Size = UDim2.new(0.5, 0, 1, 0), BackgroundTransparency = 1, Text = text, TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
	}, f)
	local tb = mk("TextBox", {
		Size = UDim2.new(0.5, 0, 1, 0), Position = UDim2.fromScale(0.5, 0), Text = tostring(cfg[key]),
		BackgroundColor3 = Color3.fromRGB(38, 38, 52), TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.Gotham,
		TextSize = 12, ClearTextOnFocus = false,
	}, f)
	mk("UICorner", { CornerRadius = UDim.new(0, 6) }, tb)
	tb.FocusLost:Connect(function()
		cfg[key] = tb.Text
		save_cfg()
	end)
end

row_toggle("Auto farm", "auto_farm", function(v)
	if v and not running.farm then task.spawn(farm_loop) end
end)
row_input("Min $/s (e.g. 500m)", "min_income")
row_input("Categories (a,b)", "categories")
row_button("Set base here", function()
	local h = hrp()
	if not h then return end
	base_cf = h.CFrame
	cfg.base = { base_cf:GetComponents() }
	save_cfg()
	notify("SAE", "Base saved")
end)
row_toggle("Drop at base", "drop_at_base")
row_toggle("Egg ESP", "esp", function(v) if not v then esp_clear() end end)
row_toggle("Live egg finder (hop)", "finder", function(v)
	if v and not running.finder then task.spawn(finder_loop) end
end)
row_input("Finder min $/s", "finder_min")
row_input("Discord webhook", "webhook")
row_toggle("Anti-AFK", "anti_afk")
row_button("Scan now", function()
	local n = #scan_eggs()
	set_status(("%d eggs visible in this server"):format(n))
end)
row_button("Recon dump", function() task.spawn(recon) end)
row_button("Hop once", function() task.spawn(hop) end)
row_input("Feed URL", "feed_url")
row_input("Feed key", "client_key")
row_toggle("Live feed", "feed_on", function(v)
	if v and not running.feed then task.spawn(feed_loop) end
end)
row_toggle("Feed auto-join", "feed_auto_join")
row_button("Join best now", function()
	local best = feed.list[1]
	if best then join_feed(best) else set_status("Feed list empty") end
end)
row_input("Scanner key", "scanner_key")
row_input("Report min $/s", "report_min")
row_toggle("Scanner mode (alts)", "scanner_mode", function(v)
	if v and not running.scanner then task.spawn(scanner_loop) end
end)

local function unload()
	alive = false
	cfg.auto_farm, cfg.finder, cfg.feed_on, cfg.scanner_mode = false, false, false, false
	esp_clear()
	for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
	if gui then gui:Destroy() end
end
genv.SAE_CLEANUP = unload
row_button("Unload", unload)

connections[#connections + 1] = UserInputService.InputBegan:Connect(function(input, gp)
	if not gp and input.KeyCode == Enum.KeyCode.RightShift then gui.Enabled = not gui.Enabled end
end)
connections[#connections + 1] = lp.Idled:Connect(function()
	if cfg.anti_afk then
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end
end)

task.spawn(function()
	while alive do
		if cfg.esp then pcall(esp_update) end
		task.wait(2)
	end
end)

-- ===== startup =====
if cfg.auto_farm then task.spawn(farm_loop) end
if cfg.finder then task.spawn(finder_loop) end
if cfg.feed_on then task.spawn(feed_loop) end
if cfg.scanner_mode then task.spawn(scanner_loop) end
resume_pending()
set_status("Ready. RightShift hides the menu")
