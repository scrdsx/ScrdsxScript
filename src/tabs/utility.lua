-- Utility tab: field of view, hold-to-zoom, info bar, anti-AFK (client/utility.lua).
local UIS = game:GetService("UserInputService")
local Utility = __import("client/utility")

return function(ctx)
	local win, safe, cycle = ctx.win, ctx.safe, ctx.cycle
	local tUtil = win:Tab("Utility", { Section = "Game", Icon = 21 })
	local mFov = tUtil:Module({ Name = "Field of view", Default = false, Callback = function(on) Utility.Fov = on end })
	mFov:Slider({ Name = "FOV", Min = 40, Max = 120, Step = 1, Default = Utility.FovValue, Callback = function(v) Utility.FovValue = v end })
	local mZoom = tUtil:Module({ Name = "Hold to zoom", Default = true, Hidden = true, Callback = function() end })
	local zoomKey = mZoom:Keybind({ Name = "Zoom key", Default = Utility.ZoomKey, Callback = function(k) if k then Utility.ZoomKey = k end end })
	mZoom:Slider({ Name = "Zoom FOV", Min = 8, Max = 60, Step = 1, Default = Utility.ZoomFov, Callback = function(v) Utility.ZoomFov = v end })
	local mBar = tUtil:Module({ Name = "Info bar", Default = false, Callback = function(on) Utility.SetBar(on) end })
	mBar:Toggle({ Name = "FPS", Default = true, Callback = function(v) Utility.BarParts.Fps = v end })
	mBar:Toggle({ Name = "Ping", Default = true, Callback = function(v) Utility.BarParts.Ping = v end })
	mBar:Toggle({ Name = "Players", Default = true, Callback = function(v) Utility.BarParts.Players = v end })
	mBar:Toggle({ Name = "Police online", Default = true, Callback = function(v) Utility.BarParts.Police = v end })
	mBar:Toggle({ Name = "Clock", Default = true, Callback = function(v) Utility.BarParts.Clock = v end })
	mBar:Toggle({ Name = "Your cash", Default = true, Callback = function(v) Utility.BarParts.Money = v end })
	mBar:Toggle({ Name = "Earned this session (+ per hour)", Default = true, Callback = function(v) Utility.BarParts.Earned = v end })
	mBar:Toggle({ Name = "Stolen money (paid when your wanted level drops)", Default = true, Callback = function(v) Utility.BarParts.Pending = v end })
	mBar:Toggle({ Name = "Session length", Default = true, Callback = function(v) Utility.BarParts.Session = v end })
	local lSrc = mBar:Label({ Name = "Cash read from", Value = "-" })
	local lPend = mBar:Label({ Name = "Stolen money read from", Value = "-" })
	local SRC = { data = "game data", leaderstats = "leaderstats", none = "not found yet" }
	task.spawn(function()
		while ctx.alive() do
			lSrc:Set(SRC[Utility.Money.src] or "-")
			lPend:Set(Utility.Money.pendSrc or "-")
			task.wait(2)
		end
	end)
	mBar:Button({ Name = "Copy stolen-money report", Callback = function()
		local ok = pcall(function() setclipboard(Utility.StolenReport()) end)
		win:Notify(ok and "Report copied - be wanted with stolen money when you press this" or "This executor cannot copy to the clipboard", 4)
	end })
	mBar:Button({ Name = "Reset session earnings", Callback = function() Utility.ResetSession(); win:Notify("Session earnings reset", 2) end })
	local mAfk = tUtil:Module({ Name = "Anti AFK", Default = true, Hidden = true, Callback = function(on) Utility.AntiAfk = on end })
	safe("utility", Utility.Start)

end
