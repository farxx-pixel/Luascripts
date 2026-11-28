-- Luau | loader.lua | Roblox executor (Delta) | PlaceId router; host this file in your own GitHub repo
local StarterGui = game:GetService("StarterGui")

if not game:IsLoaded() then game.Loaded:Wait() end
task.wait(math.random())

-- ===== fill these =====
local SCRIPT_FILE = "sae.lua" -- must match GAME.script_file in the main script
local ROUTES = {
	-- PlaceId copied from the BFLoader file you pasted; I did not verify it myself.
	[10563114921] = {
		name = "Steal an Egg",
		urls = {
			-- UNSET: raw URL of your sae.lua, e.g. "https://raw.githubusercontent.com/<user>/<repo>/main/sae.lua"
			-- a second entry works as a mirror, the first one that answers wins
		},
	},
}

local has_fs = typeof(writefile) == "function" and typeof(readfile) == "function" and typeof(isfile) == "function"

local function notify(text)
	print("[loader] " .. text)
	pcall(function()
		StarterGui:SetCore("SendNotification", { Title = "Loader", Text = text, Duration = 6 })
	end)
end

local function fetch(url)
	local full = url .. (url:find("?", 1, true) and "&" or "?") .. "t=" .. os.time()
	local ok, body = pcall(game.HttpGet, game, full)
	if ok and type(body) == "string" and #body > 0 then return body end
	local req = request or http_request
	if req then
		local ok2, r = pcall(req, { Url = full, Method = "GET" })
		if ok2 and r and r.StatusCode == 200 and type(r.Body) == "string" and #r.Body > 0 then return r.Body end
	end
end

local route = ROUTES[game.PlaceId] or ROUTES[game.GameId]
if not route then return end

local src, from_cache
for _, url in ipairs(route.urls) do
	src = fetch(url)
	if src then break end
end
if not src and has_fs and isfile(SCRIPT_FILE) then
	src, from_cache = readfile(SCRIPT_FILE), true
	notify("Network failed, running the cached copy")
end
if not src then
	notify(#route.urls == 0 and "No URL set in ROUTES" or "Could not download the script")
	return
end

local fn, err = loadstring(src)
if not fn then
	notify("Script has a syntax error, see console")
	warn(err)
	return
end
if has_fs and not from_cache then pcall(writefile, SCRIPT_FILE, src) end

local ok, run_err = pcall(fn)
if not ok then
	notify("Script errored, see console")
	warn(run_err)
end