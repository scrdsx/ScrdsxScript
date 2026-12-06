-- Feyzi log: one ring buffer (last 300 lines) for everything the script wants to tell you: start-up steps, timings, toasts,
-- feature errors. Each line is printed to the executor console as "[Feyzi] ..." too. Errors thrown inside our own modules
-- (chunk names like "visuals/esp:123:") and our own warn() lines are picked up from LogService, so nothing is lost silently.
-- Listeners (the Logs panel) get a ping when lines arrive; they redraw at most twice a second.
local LogService = game:GetService("LogService")

local Log = { Lines = {}, Max = 300, Listeners = {}, Counts = { info = 0, ok = 0, warn = 0, error = 0 } }
local t0 = os.clock()

local OUR = { "core/", "ui/", "tabs/", "visuals/", "vehicle/", "drive/", "player/", "police/", "combat/", "client/", "main:" }
local function ours(msg)
	if msg:find("[Feyzi]", 1, true) then return false end -- our own echo, already in the buffer
	if msg:match("^%[[%a ]+%]") then return true end -- "[esp] ...", "[Scrdsx] ..."
	for _, p in ipairs(OUR) do
		if msg:find(p, 1, true) and msg:find(":%d+:") then return true end
	end
	return false
end

local function stamp()
	local s = os.clock() - t0
	return ("%02d:%04.1f"):format(math.floor(s / 60), s % 60)
end

-- level: "info" | "ok" | "warn" | "error"; src: short source name ("esp", "loader", "toast")
function Log.Add(level, src, msg, quiet)
	level = Log.Counts[level] and level or "info"
	local line = { t = stamp(), level = level, src = tostring(src or "feyzi"), msg = tostring(msg) }
	local L = Log.Lines
	L[#L + 1] = line
	if #L > Log.Max then table.remove(L, 1) end
	Log.Counts[level] = Log.Counts[level] + 1
	if not quiet then
		local out = ("[Feyzi] %s %s: %s"):format(level:upper(), line.src, line.msg)
		if level == "warn" or level == "error" then warn(out) else print(out) end
	end
	for _, f in ipairs(Log.Listeners) do pcall(f, line) end
	return line
end

function Log.Info(src, msg) return Log.Add("info", src, msg) end
function Log.Ok(src, msg) return Log.Add("ok", src, msg) end
function Log.Warn(src, msg) return Log.Add("warn", src, msg) end
function Log.Error(src, msg) return Log.Add("error", src, msg) end

function Log.Clear()
	table.clear(Log.Lines)
	for k in pairs(Log.Counts) do Log.Counts[k] = 0 end
	for _, f in ipairs(Log.Listeners) do pcall(f, nil) end
end

function Log.Text()
	local out = {}
	for _, l in ipairs(Log.Lines) do out[#out + 1] = ("%s  %-5s  %-10s %s"):format(l.t, l.level:upper(), l.src, l.msg) end
	return table.concat(out, "\n")
end

function Log.OnLine(f) table.insert(Log.Listeners, f) end

-- pick up our own errors / warnings from the engine output
local conn
function Log.Start()
	if conn then return end
	pcall(function()
		conn = LogService.MessageOut:Connect(function(msg, kind)
			if kind ~= Enum.MessageType.MessageError and kind ~= Enum.MessageType.MessageWarning then return end
			if not ours(msg) then return end
			local src = msg:match("^%[([%a ]+)%]") or msg:match("(%a+/%a+):%d+:") or "script"
			Log.Add(kind == Enum.MessageType.MessageError and "error" or "warn", src, (msg:gsub("^%[[%a ]+%]%s*", "")), true)
		end)
	end)
end

function Log.Stop()
	if conn then pcall(function() conn:Disconnect() end); conn = nil end
	table.clear(Log.Listeners)
end

return Log
