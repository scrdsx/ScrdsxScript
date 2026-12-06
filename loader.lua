-- Feyzi loader: fetches every module from src/ at the same time, pins the commit, times it, and runs src/main.lua. No bundle needed.
-- Set getgenv().ScrdsxBase to the folder URL (ending in /) that holds loader.lua and src/.
-- Set getgenv().ScrdsxLocal = "ScrdsxScript/" to read from the executor workspace instead.
local env = getgenv and getgenv() or _G
local BASE = env.ScrdsxBase or "https://raw.githubusercontent.com/scrdsx/ScrdsxScript/main/"
local LOCAL = env.ScrdsxLocal
local MODULES = { "client/fps", "client/prank", "client/utility", "combat/aim", "combat/crosshair", "core/config", "core/hud", "core/icons", "core/loading", "core/log", "core/logo", "core/sfx", "drive/autodrive", "drive/autonpc", "drive/roaddata", "drive/roadplan", "farm/farm", "farm/overlay", "farm/sahur", "player/hop", "player/loot", "player/player", "player/world", "police/radar", "tabs/aim", "tabs/chams", "tabs/configs", "tabs/crosshair", "tabs/farm", "tabs/logs", "tabs/player", "tabs/police", "tabs/settings", "tabs/shaders", "tabs/skins", "tabs/utility", "tabs/vehicle", "tabs/visuals", "ui/base", "ui/colorpicker", "ui/controls", "ui/init", "ui/module", "ui/theme", "ui/window", "vehicle/anticrash", "vehicle/antiflat", "vehicle/fly", "vehicle/maybach", "vehicle/repair", "vehicle/speed", "vehicle/vehicle", "visuals/chams", "visuals/esp", "visuals/lootesp", "visuals/route", "visuals/shaders", "visuals/shops", "visuals/skins", "main" } -- written by build.py (every file in src/); main last

-- raw.githubusercontent.com caches files for ~5 minutes (and some executors cache on top), so a plain
-- fetch can hand back an old release. Pin to the latest commit SHA instead: those URLs never go stale.
-- The update watcher and "Update now" always use the BRANCH (main), even when you started from a commit-pinned link,
-- so pressing "Update now" in Settings always gets the newest version and you never have to change the script again.
local POLL_BASE = BASE
do
	local o, r = BASE:match("raw%.githubusercontent%.com/([^/]+)/([^/]+)/")
	if o then POLL_BASE = ("https://raw.githubusercontent.com/%s/%s/main/"):format(o, r) end
end
local commit
if not LOCAL then
	local owner, repo, branch = BASE:match("raw%.githubusercontent%.com/([^/]+)/([^/]+)/([^/]+)/")
	if owner then
		local ok, body = pcall(function()
			return game:HttpGet(("https://api.github.com/repos/%s/%s/commits/%s"):format(owner, repo, branch))
		end)
		if ok then
			local okj, data = pcall(function() return game:GetService("HttpService"):JSONDecode(body) end)
			if okj and type(data) == "table" and type(data.sha) == "string" then
				commit = data.sha
				BASE = ("https://raw.githubusercontent.com/%s/%s/%s/"):format(owner, repo, commit)
			end
		end
	end
end
env.ScrdsxCommit = commit and commit:sub(1, 7) or "unpinned"

local sources, cache = {}, {}

-- version check support: main.lua polls this to notice a new release
local function fetchVersion()
	local v
	if LOCAL then v = readfile(LOCAL .. "version.txt")
	else v = game:HttpGet(POLL_BASE .. "version.txt?t=" .. os.time()) end
	return (v:gsub("%s+", ""))
end
env.ScrdsxFetchVersion = fetchVersion
local okv, ver
if commit then okv, ver = pcall(function() return (game:HttpGet(BASE .. "version.txt"):gsub("%s+", "")) end)
else okv, ver = pcall(fetchVersion) end
env.ScrdsxVersion = okv and ver or "unknown"
env.ScrdsxReload = function() -- re-run this loader (used by "Update now")
	if LOCAL then return loadstring(readfile(LOCAL .. "loader.lua"))() end
	env.ScrdsxBase = POLL_BASE -- the new loader resolves the latest commit itself
	return loadstring(game:HttpGet(POLL_BASE .. "loader.lua?t=" .. os.time()))()
end

-- request() yields instead of blocking, so all modules download at the same time; HttpGet (blocking) is the fallback
local function httpGet(url)
	if type(request) == "function" then
		local ok, res = pcall(request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and res.StatusCode == 200 and type(res.Body) == "string" and #res.Body > 0 then return res.Body end
	end
	return game:HttpGet(url)
end

local function fetch(name)
	local path = "src/" .. name .. ".lua"
	if LOCAL then return readfile(LOCAL .. path) end
	return httpGet(BASE .. path .. "?t=" .. os.time()) -- bust caches while developing
end

local function req(name)
	if cache[name] == nil then
		local src = sources[name]
		assert(src, "unknown module: " .. tostring(name))
		-- inject `__import` on the first line so error line numbers stay correct (never shadow Roblox's require)
		local fn, err = loadstring("local __import = ...;" .. src, "=" .. name)
		assert(fn, name .. ": " .. tostring(err))
		cache[name] = fn(req)
		if cache[name] == nil then cache[name] = true end
	end
	return cache[name]
end

local pending, failed = #MODULES, nil
for _, name in ipairs(MODULES) do
	task.spawn(function()
		local ok, res = pcall(fetch, name)
		if ok and type(res) == "string" then sources[name] = res else failed = failed or (name .. ": " .. tostring(res)) end
		pending = pending - 1
	end)
end
local t0 = os.clock()
while pending > 0 and os.clock() - t0 < 60 do task.wait() end
if failed or pending > 0 then
	warn("[Feyzi] loader: could not download " .. tostring(failed or (pending .. " module(s), timed out after 60 s")))
	error("[Feyzi] failed to load " .. tostring(failed or "(timeout)"), 0)
end
-- timing for the loading screen and the Logs panel
env.FeyziLoad = { modules = #MODULES, ms = math.floor((os.clock() - t0) * 1000), commit = env.ScrdsxCommit, source = LOCAL and "workspace" or "github" }
print(("[Feyzi] loader: %d modules in %d ms (%s)"):format(#MODULES, env.FeyziLoad.ms, tostring(env.ScrdsxCommit)))

return req("main")
