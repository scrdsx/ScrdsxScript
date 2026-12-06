-- script_watch.lua : WATCHES ANOTHER SCRIPT while it runs, so we can see how it does what it does.
-- Run THIS first, then run the other script and let it do one full farm loop (dealer, bank, jeweler...). Do not run Feyzi at the same time.
-- What it records:
--   * every remote the client sends (FireServer / InvokeServer), tagged EXEC (sent by an executor script = the other script) or game
--   * every property an executor script writes on the game's instances (CFrame, Position, velocity, CanCollide, Anchored, WalkSpeed,
--     Gravity...), counted per second with the last value, so we see HOW it moves the car / you
--   * calls to firetouchinterest / fireproximityprompt / fireclickdetector (if the executor has them)
--   * body movers / constraints that appear (BodyVelocity, LinearVelocity, AlignPosition...)
--   * your position, height, speed and car twice a second, plus a JUMP line whenever you move more than 40 studs between samples
--   * seat changes, workspace.Gravity changes, robbery doors / safes / vault opening
-- No marking needed: every robbery step is marked by itself (vault / safe opened, in / out of a car, deaths). It stops by itself
-- 30 s after the bank, the jeweler and the club have all been opened, or press ; or End to stop whenever. 15 minute limit.
-- Report -> clipboard + workspace/script_watch.txt
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local lp = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G
if env.ScriptWatch then pcall(env.ScriptWatch.Finish, "restarted") end

local T0 = os.clock()
local out, conns, active, finished = {}, {}, true, false
local MAX_LINES = 7000
local function log(s)
	if #out >= MAX_LINES then return end
	out[#out + 1] = ("[+%7.2f] %s"):format(os.clock() - T0, s)
end
local function conn(c) conns[#conns + 1] = c end
local function full(i) local ok, r = pcall(game.GetFullName, i); return ok and r or tostring(i) end
local function v3(v) return ("(%.0f,%.0f,%.0f)"):format(v.X, v.Y, v.Z) end
local function fmt(v, d)
	d = d or 0
	local t = typeof(v)
	if t == "Instance" then return "<" .. v.ClassName .. " " .. full(v) .. ">"
	elseif t == "string" then return '"' .. v:sub(1, 70) .. '"'
	elseif t == "Vector3" then return v3(v)
	elseif t == "CFrame" then return "CF" .. v3(v.Position)
	elseif t == "number" then return (math.floor(v * 100 + .5) / 100) .. ""
	elseif t == "table" then
		if d > 2 then return "{...}" end
		local p, n = {}, 0
		for k, x in pairs(v) do
			n = n + 1
			if n > 8 then p[#p + 1] = "..."; break end
			p[#p + 1] = tostring(k) .. "=" .. fmt(x, d + 1)
		end
		return "{" .. table.concat(p, ", ") .. "}"
	end
	return tostring(v)
end
local function fmtArgs(pk)
	local p = {}
	for i = 1, math.min(pk.n, 8) do p[#p + 1] = fmt(pk[i]) end
	return table.concat(p, ", ")
end
local function hrp() local c = lp.Character; return c and c:FindFirstChild("HumanoidRootPart") end

-- PROPERTY WRITES (executor only) -----------------------------------------------------------------------------------------------
local WATCH = {
	CFrame = true, Position = true, PivotOffset = true, Velocity = true, AssemblyLinearVelocity = true, AssemblyAngularVelocity = true,
	CanCollide = true, CanTouch = true, CanQuery = true, Anchored = true, Massless = true, WalkSpeed = true, JumpPower = true, HipHeight = true,
	PlatformStand = true, Sit = true, Gravity = true, Transparency = true, LinearVelocity = true, VectorVelocity = true, MaxForce = true,
	MaxVelocity = true, Responsiveness = true, Enabled = true, Parent = true, Throttle = true, Steer = true, ThrottleFloat = true, SteerFloat = true,
}
local writes = {} -- key -> { n, last, first }
local function short(i)
	local ok, r = pcall(function()
		local p = i.Parent
		return (p and p.Parent and (p.Parent.Name .. ".") or "") .. (p and (p.Name .. ".") or "") .. i.Name
	end)
	return ok and r or "?"
end

local queue = {}
local finish
pcall(function()
	local oldNC
	oldNC = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local m = getnamecallmethod()
		if active and (m == "FireServer" or m == "InvokeServer") then
			local who = (checkcaller and checkcaller()) and "EXEC" or "game"
			queue[#queue + 1] = { self, m, table.pack(...), who }
		elseif active and (m == "PivotTo" or m == "SetPrimaryPartCFrame" or m == "MoveTo" or m == "ApplyImpulse" or m == "TranslateBy") and checkcaller and checkcaller() then
			local a = table.pack(...)
			local key = "EXEC call " .. m .. " on " .. short(self)
			local w = writes[key]
			if not w then w = { n = 0, first = os.clock() }; writes[key] = w end
			w.n = w.n + 1; w.last = fmt(a[1])
		end
		setnamecallmethod(m)
		return oldNC(self, ...)
	end))
	log("hooked __namecall")
end)
pcall(function()
	local oldNI
	oldNI = hookmetamethod(game, "__newindex", newcclosure(function(self, k, v)
		if active and WATCH[k] and checkcaller and checkcaller() then
			local key = "EXEC set " .. tostring(k) .. " on " .. (typeof(self) == "Instance" and (self.ClassName .. " " .. short(self)) or tostring(self))
			local w = writes[key]
			if not w then w = { n = 0, first = os.clock() }; writes[key] = w end
			w.n = w.n + 1; w.last = fmt(v)
		end
		return oldNI(self, k, v)
	end))
	log("hooked __newindex")
end)
-- executor helpers the other script may use
for _, name in ipairs({ "firetouchinterest", "fireproximityprompt", "fireclickdetector" }) do
	pcall(function()
		local f = env[name] or getfenv()[name]
		if type(f) ~= "function" or not hookfunction then return end
		local old
		old = hookfunction(f, newcclosure(function(...)
			if active then
				local a = table.pack(...)
				queue[#queue + 1] = { name, "call", a, "EXEC" }
			end
			return old(...)
		end))
		log("hooked " .. name)
	end)
end

-- remote / helper queue, with a limiter for spam
local rate = {}
local function allowed(key)
	local now = os.clock()
	local r = rate[key]
	if not r or now - r.t > 5 then r = { t = now, n = 0 }; rate[key] = r end
	r.n = r.n + 1
	if r.n <= 6 then return true end
	if r.n == 7 then log("(" .. key .. " is spamming - throttled)") end
	return r.n % 40 == 0
end
task.spawn(function()
	while active do
		task.wait(0.1)
		while #queue > 0 do
			local q = table.remove(queue, 1)
			local target = type(q[1]) == "string" and q[1] or full(q[1])
			local key = q[4] .. " " .. target
			if q[4] == "EXEC" or allowed(key) then
				log(("%s %s %s (%s)"):format(q[4], q[2], target, fmtArgs(q[3])))
			end
		end
	end
end)
-- property writes: one summary line per second per (property, instance)
task.spawn(function()
	while active do
		task.wait(1)
		local keys = {}
		for k in pairs(writes) do keys[#keys + 1] = k end
		table.sort(keys)
		for _, k in ipairs(keys) do
			local w = writes[k]
			log(("%s  x%d  last=%s"):format(k, w.n, tostring(w.last)))
		end
		writes = {}
	end
end)

-- MOVEMENT SAMPLER --------------------------------------------------------------------------------------------------------------
local lastPos
task.spawn(function()
	while active do
		local h = hrp()
		if h then
			local c = lp.Character
			local hum = c and c:FindFirstChildOfClass("Humanoid")
			local seat = hum and hum.SeatPart
			local car = seat and seat:FindFirstAncestorOfClass("Model")
			local p = h.Position
			local line = ("POS %s y=%.0f v=%.0f state=%s"):format(v3(p), p.Y, h.AssemblyLinearVelocity.Magnitude, hum and hum:GetState().Name or "?")
			if seat then
				line = line .. (" | car=%s v=%.0f collide=%s anchored=%s"):format(car and car.Name or seat.Name, seat.AssemblyLinearVelocity.Magnitude, tostring(seat.CanCollide), tostring(seat.Anchored))
				local ok, primary = pcall(function() return car and (car.PrimaryPart or car:FindFirstChildWhichIsA("BasePart")) end)
				if ok and primary and primary ~= seat then line = line .. (" body.collide=%s"):format(tostring(primary.CanCollide)) end
			end
			if lastPos and (p - lastPos).Magnitude > 40 then log(("JUMP %.0f studs %s -> %s"):format((p - lastPos).Magnitude, v3(lastPos), v3(p))) end
			lastPos = p
			log(line)
		end
		task.wait(0.5)
	end
end)

-- seat changes
local function watchChar(c)
	local hum = c:WaitForChild("Humanoid", 10)
	if not hum then return end
	conn(hum:GetPropertyChangedSignal("SeatPart"):Connect(function()
		local s = hum.SeatPart
		log(s and ("SEAT in " .. full(s)) or "SEAT out")
	end))
	conn(hum.Died:Connect(function() log("DIED") end))
end
if lp.Character then task.spawn(watchChar, lp.Character) end
conn(lp.CharacterAdded:Connect(function(c) log("CHARACTER respawned"); task.spawn(watchChar, c) end))
conn(workspace:GetPropertyChangedSignal("Gravity"):Connect(function() log("workspace.Gravity = " .. workspace.Gravity) end))
log(("start: gravity=%s FallenPartsDestroyHeight=%s"):format(tostring(workspace.Gravity), tostring(workspace.FallenPartsDestroyHeight)))

-- movers / constraints appearing anywhere in the workspace
local MOVERS = { BodyVelocity = true, BodyPosition = true, BodyGyro = true, BodyForce = true, BodyThrust = true, BodyAngularVelocity = true,
	LinearVelocity = true, AngularVelocity = true, AlignPosition = true, AlignOrientation = true, VectorForce = true, Torque = true }
conn(workspace.DescendantAdded:Connect(function(d)
	if active and MOVERS[d.ClassName] then log("MOVER added " .. d.ClassName .. " in " .. full(d.Parent)) end
end))
conn(workspace.DescendantRemoving:Connect(function(d)
	if active and MOVERS[d.ClassName] then log("MOVER removed " .. d.ClassName .. " from " .. full(d.Parent)) end
end))

-- robbery state
local rob = workspace:FindFirstChild("Robberies")
-- auto marks: which robbery an opened door / safe belongs to; all three done -> stop 30 s later (time to loot and leave)
local doneRob, stopping = {}, false
env.ScriptWatchOpened = function(i)
	local cur = i
	while cur and cur.Parent and cur.Parent ~= rob do cur = cur.Parent end
	local root = (cur and cur.Parent == rob) and cur.Name or "?"
	log(("==================== AUTO MARK: %s opened (%s) at %s ===================="):format(root, i.Name, hrp() and v3(hrp().Position) or "?"))
	local n = root:lower()
	if n:find("bank") then doneRob.bank = true elseif n:find("jewel") then doneRob.jeweler = true elseif n:find("club") then doneRob.club = true end
	if doneRob.bank and doneRob.jeweler and doneRob.club and not stopping then
		stopping = true
		log("all three robbed: stopping in 30 s")
		task.delay(30, function() finish("bank + jeweler + club all robbed") end)
	end
end
if rob then
	local function watchAttrs(i)
		conn(i.AttributeChanged:Connect(function(a)
			if active and (a == "Opened" or a == "Enabled" or a == "Destroyed" or a == "TimedOut" or a == "RobberyDisabled") then
				log(("ROBBERY %s.%s = %s"):format(full(i), a, tostring(i:GetAttribute(a))))
				if a == "Opened" and i:GetAttribute(a) == true then env.ScriptWatchOpened(i) end
			end
		end))
	end
	for _, d in ipairs(rob:GetDescendants()) do
		local ok, at = pcall(d.GetAttributes, d)
		if ok and next(at) then watchAttrs(d) end
	end
	watchAttrs(rob)
	for _, d in ipairs(rob:GetChildren()) do watchAttrs(d) end
end

-- FINISH ------------------------------------------------------------------------------------------------------------------------
function finish(why)
	if finished then return end
	finished, active = true, false
	log("FINISH: " .. tostring(why))
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	local txt = table.concat(out, "\n")
	local ok = pcall(function() setclipboard(txt) end)
	pcall(function() writefile("script_watch.txt", txt) end)
	print("[watch] " .. #out .. " lines " .. (ok and "copied to clipboard" or "(clipboard failed)") .. " + workspace/script_watch.txt")
end
env.ScriptWatch = { Finish = finish }

conn(UIS.InputBegan:Connect(function(i, gp)
	if i.KeyCode == Enum.KeyCode.End then finish("End pressed")
	elseif i.KeyCode == Enum.KeyCode.Semicolon and not gp then finish("; pressed") end
end))
task.delay(900, function() finish("15 minute limit") end)
print("[watch] recording. Now run the other script. Stops itself after bank + jeweler + club, or press ; / End.")
log("recording started")
