-- Feyzi (Emergency Hamburg). Entry point: log, loading screen, the panels, one file per tab (src/tabs/), configs, unload.
-- Folders:  core/ (config, sounds, logo, icons, loading)   ui/ (the UI library)   tabs/ (what each tab shows)
--           combat/  visuals/  vehicle/  police/  drive/  player/  client/   (the features themselves)
local UIS = game:GetService("UserInputService")
local UI = __import("ui/init")
local Sfx = __import("core/sfx")
local Loading = __import("core/loading")
local FPS = __import("client/fps")
local Prank = __import("client/prank")
local Log = __import("core/log")

local env = getgenv and getgenv() or _G
local TITLE = "Feyzi"
local VERSION = "v" .. tostring(env.ScrdsxVersion or "?")
local SUBTITLE = VERSION .. "  ·  " .. tostring(env.ScrdsxCommit or "local")
Log.Start()
Log.Info("feyzi", "starting " .. VERSION .. " (" .. tostring(env.ScrdsxCommit or "?") .. ")")

-- a second run replaces the first
if env.__ScrdsxScript then pcall(env.__ScrdsxScript) end

-- a module that fails to start must not take the whole script down: every Start() goes through safe()
local startErrors = {}
local function safe(name, f)
	local ok, err = pcall(f)
	if not ok then
		startErrors[#startErrors + 1] = name .. ": " .. tostring(err)
		Log.Error(name, "failed to start: " .. tostring(err))
	end
end

Loading.run(TITLE, SUBTITLE)
local tUi = os.clock()
local win = UI.new({ Title = TITLE, Subtitle = SUBTITLE, Version = VERSION })

local alive = true
local ctx = {
	win = win, UI = UI, safe = safe, startErrors = startErrors,
	alive = function() return alive end,
	-- a dropdown from a list (kept as a helper: many tabs build their choices this way)
	cycle = function(parent, title, list, get, set) return parent:Choice({ Name = title, Options = list, Default = get(), Callback = set }) end,
}

-- TABS (order = order in the sidebar) -------------------------------------------------------------------------------------------
for _, name in ipairs({ "aim", "visuals", "chams", "crosshair", "skins", "vehicle", "police", "player", "farm", "shaders", "utility" }) do
	local t = os.clock()
	safe("tab " .. name, function() __import("tabs/" .. name)(ctx) end)
	Log.Add("info", "ui", ("tab %s built in %d ms"):format(name, math.floor((os.clock() - t) * 1000)), true)
end
safe("fps", FPS.Start)
local configs = __import("tabs/configs")(ctx)

-- every feature module, for unload (each one puts back what it changed)
local FEATURES = {
	"vehicle/vehicle", "vehicle/maybach", "vehicle/fly", "vehicle/anticrash", "vehicle/antiflat", "vehicle/speed", "vehicle/repair", "police/radar",
	"drive/autonpc", "player/player", "player/world", "player/loot", "player/hop", "farm/farm",
	"visuals/esp", "visuals/shops", "visuals/route", "visuals/lootesp", "visuals/chams", "visuals/skins", "visuals/shaders",
	"combat/aim", "combat/crosshair", "client/utility", "client/fps",
}
local function unload()
	pcall(configs.save, true)
	alive = false
	pcall(function() __import("drive/autodrive").Stop() end)
	for _, path in ipairs(FEATURES) do
		local m = __import(path)
		m.Changed, m.OnPolice = nil, nil
		if m.Destroy then pcall(m.Destroy) end
	end
	win:Destroy()
	Log.Info("feyzi", "unloaded")
	Log.Stop()
	env.__ScrdsxScript = nil
end
ctx.unload = unload
env.__ScrdsxScript = unload

local settings = __import("tabs/settings")(ctx)
safe("tab logs", function() __import("tabs/logs")(ctx) end)

configs.loadStart()
settings.afterLoad()

-- KEYS --------------------------------------------------------------------------------------------------------------------------
table.insert(win.conns, UIS.InputBegan:Connect(function(i, gp)
	if i.KeyCode == Enum.KeyCode.RightShift then
		win:Toggle()
	elseif i.KeyCode == Enum.KeyCode.Slash and win.visible and not gp then -- menu open: search (chat uses / too, so not while typing)
		win.searchBox:CaptureFocus()
		task.defer(function() win.searchBox.Text = "" end)
	end
	if Sfx.Keys and i.UserInputType == Enum.UserInputType.Keyboard then Sfx.Key(i.KeyCode == Enum.KeyCode.Space) end
end))

Log.Ok("feyzi", ("ready: %d panels, %d modules, %d settings, UI built in %d ms"):format(#win.tabs, #win.modules, (function() local n = 0; for _ in pairs(win.flags) do n = n + 1 end; return n end)(), math.floor((os.clock() - tUi) * 1000)))
win:Notify(TITLE .. " loaded  " .. VERSION .. "  ·  RightShift to hide", 4, "success")
if #startErrors > 0 then win:Notify(#startErrors .. " part(s) failed to start - see the Logs panel", 6, "warn") end
Prank.Run(win, UI, function() settings.applyTheme(false) end) -- one-time joke for two friends, nothing for anybody else

-- update watcher: tells you when a newer version is published
task.spawn(function()
	local told = env.ScrdsxVersion
	task.wait(10)
	while alive and env.ScrdsxFetchVersion do
		local ok, latest = pcall(env.ScrdsxFetchVersion)
		if ok and latest ~= "" and latest ~= env.ScrdsxVersion and latest ~= told then
			told = latest
			Log.Info("update", "v" .. latest .. " is out")
			win:Notify("Update available: v" .. latest .. "  (Settings > Update now)", 12)
		end
		task.wait(60)
	end
end)
