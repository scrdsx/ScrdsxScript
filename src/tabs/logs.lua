-- Logs panel: a live console of everything Feyzi logged (start-up steps and timings, toasts, feature errors picked up from the
-- engine output), level filter, counts, copy to clipboard, save to a file, clear. Redraws at most twice a second, and only while
-- the menu is open, so it costs nothing in play.
local Log = __import("core/log")

return function(ctx)
	local win = ctx.win
	local tLog = win:Tab("Logs", { Section = "Client", Icon = 22 })
	local filter = "All"
	local lCount = tLog:Label({ Name = "Logged", Value = "0" })
	tLog:Choice({ Name = "Show", NoSave = true, Options = { "All", "Warnings + errors", "Errors only" }, Default = "All", Callback = function(v) filter = v; ctx.redrawLogs() end })
	local box = tLog:LogBox({ Name = "log console", Height = 230 })

	local dirty, last = true, 0
	local function redraw()
		local lines = Log.Lines
		if filter ~= "All" then
			local out = {}
			for _, l in ipairs(lines) do
				if l.level == "error" or (filter == "Warnings + errors" and l.level == "warn") then out[#out + 1] = l end
			end
			lines = out
		end
		box:SetLines(lines, 90)
		local c = Log.Counts
		lCount:Set(("%d ok  %d info  %d warn  %d err"):format(c.ok, c.info, c.warn, c.error))
		dirty = false
	end
	ctx.redrawLogs = function() dirty = true end
	Log.OnLine(function() dirty = true end)
	task.spawn(function()
		while ctx.alive() do
			task.wait(.5)
			if dirty and win.visible and os.clock() - last > .45 then last = os.clock(); pcall(redraw) end
		end
	end)

	tLog:Button({ Name = "Copy logs", Callback = function()
		local ok = pcall(function() setclipboard(Log.Text()) end)
		win:Notify(ok and "Logs copied to the clipboard" or "This executor cannot copy to the clipboard", 3)
	end })
	tLog:Button({ Name = "Save logs to feyzi_log.txt", Callback = function()
		local ok = pcall(function() writefile("feyzi_log.txt", Log.Text()) end)
		win:Notify(ok and "Saved to feyzi_log.txt (executor workspace)" or "This executor cannot write files", 3)
	end })
	tLog:Button({ Name = "Clear", Callback = function() Log.Clear(); Log.Info("logs", "cleared") end })
	redraw()
end
