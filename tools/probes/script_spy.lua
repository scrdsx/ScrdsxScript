-- script_spy.lua : records EVERYTHING another script does while it runs, so its farm can be rebuilt properly.
-- Run THIS first, then run the other script and let it do a full loop (dealer, bank, club, jeweler, park). Do not run Feyzi with it.
-- v3: LEAVE IT ON. Records until you press End (or ;), 2 hours max, no auto stop. Every remote call carries WHERE the actor stands, which way it
-- faces and what is closest (kind, distance to the surface, facing dot, state); NEAR lines every 0.5 s, HEADING = what it is walking toward,
-- ANIM = every non-idle animation (the punch swing), HTTP/request bodies. The log is appended to disk every 10 s (no loss on a crash).
-- v2: also traces thrown bombs (where they land / rest / attach), every Explosion (radius), destroyed robbery pieces, every health loss
-- with your position + distance to the bombs + who stands near, the car spawning, robbery geometry. M = note in the log.
-- Works while you play BY HAND too (best: rob the bank yourself, take the car out yourself, die if that is what happens).
--
-- What it records (EXEC = done by an executor script, i.e. the other script; game = done by the game's own code):
--   SOURCE    every chunk the other script loadstrings is SAVED to workspace/script_spy/src_N.lua, every HttpGet URL is logged
--   REMOTE    every FireServer / InvokeServer (EXEC and game) with full arguments (tables 4 deep) and InvokeServer return values
--   INCOMING  every OnClientEvent the server sends back (throttled per remote)
--   CALL      every method the other script calls on game objects (PivotTo, EquipTool, Activate, Sit, SendKeyEvent, ...) per second
--   SET       every property the other script writes (any property), per second, with the last value
--   FN        executor functions it uses: fireproximityprompt, firetouchinterest, fireclickdetector, firesignal, getconnections,
--             hookfunction, hookmetamethod, require (which game modules!), getgc, mouse/keyboard helpers, request, writefile...
--   TRACK     you and your car 10x a second (a line when you moved > 1.5 studs, a JUMP line for > 30 studs), seat in / out, states
--   DATA      changes in the game's player data (money, inventory, bombs, wanted, cooldowns ...) every half second
--   ROBBERY   every attribute / value change under workspace.Robberies, auto marks when a robbery opens
--   TOOLS     backpack / hand changes, GUI    which game screens open / close (shop, keypad ...)
-- Output: workspace/script_spy/log.txt (timeline) + summary.txt; the summary is also copied to the clipboard.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")
local CS = game:GetService("CollectionService")
local lp = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G
if env.ScriptSpy then pcall(env.ScriptSpy.Finish, "restarted") end

-- our own copies of everything we hook, taken before anything is replaced
local _writefile, _makefolder, _isfolder, _setclipboard = writefile, makefolder, isfolder, setclipboard
local _appendfile = appendfile
local _hookmetamethod, _newcclosure, _checkcaller, _getnamecallmethod = hookmetamethod, newcclosure or function(f) return f end, checkcaller, getnamecallmethod
local _getgc = getgc

-- every run gets its own folder (script_spy/run_MMDD_HHMMSS) so a second run never overwrites the first
local ROOT = "script_spy"
local DIR = ROOT .. "/run_" .. os.date("%m%d_%H%M%S")
pcall(function()
	if _makefolder then
		if not (_isfolder and _isfolder(ROOT)) then _makefolder(ROOT) end
		_makefolder(DIR)
	end
end)

local T0 = os.clock()
local out, conns, active, finished = {}, {}, true, false
local MAX_LINES = 600000
local function log(s)
	if #out >= MAX_LINES then return end
	out[#out + 1] = ("[+%8.2f] %s"):format(os.clock() - T0, s)
end
local function conn(c) conns[#conns + 1] = c end
local function exec() return _checkcaller and _checkcaller() end

-- formatting --------------------------------------------------------------------------------------------------------------------
local function full(i) local ok, r = pcall(game.GetFullName, i); return ok and r or tostring(i) end
local function v3(v) return ("(%.1f,%.1f,%.1f)"):format(v.X, v.Y, v.Z) end
local function fmt(v, d)
	d = d or 0
	local t = typeof(v)
	if t == "Instance" then
		local ok, cn = pcall(function() return v.ClassName end)
		return "<" .. (ok and cn or "?") .. " " .. full(v) .. ">"
	elseif t == "string" then return ("%q"):format(#v > 200 and (v:sub(1, 200) .. "...(" .. #v .. ")") or v)
	elseif t == "Vector3" then return v3(v)
	elseif t == "Vector2" then return ("V2(%.1f,%.1f)"):format(v.X, v.Y)
	elseif t == "CFrame" then
		local rx, ry, rz = v:ToEulerAnglesYXZ()
		return ("CF%s rot(%.0f,%.0f,%.0f)"):format(v3(v.Position), math.deg(rx), math.deg(ry), math.deg(rz))
	elseif t == "number" then return (v == math.floor(v)) and tostring(v) or ("%.3f"):format(v)
	elseif t == "EnumItem" then return tostring(v)
	elseif t == "table" then
		if d > 3 then return "{...}" end
		local p, n = {}, 0
		for k, x in pairs(v) do
			n = n + 1
			if n > 16 then p[#p + 1] = "..."; break end
			p[#p + 1] = "[" .. fmt(k, d + 1) .. "]=" .. fmt(x, d + 1)
		end
		return "{" .. table.concat(p, ", ") .. "}"
	elseif t == "function" then return "fn"
	end
	return t .. ":" .. tostring(v)
end
local function fmtArgs(pk, from)
	local p = {}
	for i = from or 1, math.min(pk.n, 12) do p[#p + 1] = fmt(pk[i]) end
	return table.concat(p, ", ")
end
local function hrp() local c = lp.Character; return c and c:FindFirstChild("HumanoidRootPart") end

-- summary counters
local S = { remotes = {}, calls = {}, sets = {}, fns = {}, urls = {}, requires = {}, sources = 0, incoming = {} }
local function count(tbl, key, example)
	local e = tbl[key]
	if not e then e = { n = 0, ex = example }; tbl[key] = e end
	e.n = e.n + 1
	if example and not e.ex then e.ex = example end
end

-- per-second aggregation for spammy things (property writes, method calls)
local agg = {}
local function aggregate(key, last)
	local a = agg[key]
	if not a then a = { n = 0 }; agg[key] = a end
	a.n = a.n + 1
	a.last = last
end
task.spawn(function()
	while active do
		task.wait(1)
		local keys = {}
		for k in pairs(agg) do keys[#keys + 1] = k end
		table.sort(keys)
		for _, k in ipairs(keys) do log(("%s  x%d  last=%s"):format(k, agg[k].n, agg[k].last)) end
		agg = {}
	end
end)

local function ownGui(i)
	local ok, r = pcall(function()
		local cg = game:GetService("CoreGui")
		if i:IsDescendantOf(cg) then return true end
		if gethui then local h = gethui(); if h and i:IsDescendantOf(h) then return true end end
		return false
	end)
	return ok and r
end
local function short(i)
	local ok, r = pcall(function()
		local p = i.Parent
		return (p and p.Parent and (p.Parent.Name .. ".") or "") .. (p and (p.Name .. ".") or "") .. i.Name
	end)
	return ok and r or "?"
end

-- REMOTES + EXEC METHOD CALLS (__namecall) ---------------------------------------------------------------------------------------
-- read-only / harmless methods the other script calls all the time: not interesting
local QUIET = {}
for m in ([[FindFirstChild FindFirstChildOfClass FindFirstChildWhichIsA FindFirstAncestor FindFirstAncestorOfClass FindFirstAncestorWhichIsA
WaitForChild GetChildren GetDescendants IsA IsDescendantOf IsAncestorOf GetAttribute GetAttributes GetPropertyChangedSignal
GetAttributeChangedSignal Connect Disconnect Once Wait GetService GetPivot GetBoundingBox GetExtentsSize GetPlayers GetMouse
GetFullName GetTags HasTag GetTagged IsKeyDown GetFocusedTextBox Raycast Blockcast Spherecast GetPartBoundsInBox GetPartBoundsInRadius
GetPartsInPart WorldToViewportPoint WorldToScreenPoint ViewportPointToRay ScreenPointToRay GetGuiInset ToObjectSpace ToWorldSpace
PointToObjectSpace PointToWorldSpace GetState GetPlayingAnimationTracks GetMass GetRootPart GetConnectedParts GetJoints
JSONEncode JSONDecode GetMouseLocation IsMouseButtonPressed FindPartOnRay FindPartOnRayWithIgnoreList GetPlayerFromCharacter
GetNetworkPing GetValue GetRealPhysicsFPS Clone]]):gmatch("%S+") do QUIET[m] = true end

local pending = {}
pcall(function()
	local oldNC
	oldNC = _hookmetamethod(game, "__namecall", _newcclosure(function(self, ...)
		local m = _getnamecallmethod()
		if active then
			if m == "FireServer" or m == "InvokeServer" or m == "Fire" or m == "Invoke" then
				if typeof(self) == "Instance" and (self:IsA("RemoteEvent") or self:IsA("RemoteFunction") or self:IsA("UnreliableRemoteEvent") or self:IsA("BindableEvent") or self:IsA("BindableFunction")) then
					local who = exec() and "EXEC" or "game"
					local pk = table.pack(...)
					if m == "InvokeServer" and who == "EXEC" then
						local res = table.pack(oldNC(self, ...))
						pending[#pending + 1] = { self, m, pk, who, res }
						return table.unpack(res, 1, res.n)
					end
					pending[#pending + 1] = { self, m, pk, who, t = os.clock() }
				end
			elseif (m == "HttpGet" or m == "HttpGetAsync" or m == "HttpPost" or m == "HttpPostAsync") and exec() then
				local url = tostring((...))
				S.urls[#S.urls + 1] = url
				pending[#pending + 1] = { "HTTP", m, table.pack(url, select(2, ...)), "EXEC" }
			elseif not QUIET[m] and exec() and typeof(self) == "Instance" and not ownGui(self) then
				local pk = table.pack(...)
				local key = ("CALL %s on %s %s"):format(m, self.ClassName, short(self))
				aggregate(key, fmtArgs(pk))
				count(S.calls, m .. " on " .. self.ClassName, fmtArgs(pk))
			end
		end
		return oldNC(self, ...)
	end))
	log("hooked __namecall")
end)

-- DIRECT CALLS: scripts that keep FireServer / InvokeServer as a plain function (local fs = remote.FireServer; fs(remote, ...))
-- never pass through __namecall, so the remote functions themselves are hooked as well. A call that comes through __namecall
-- and then reaches these (some executors route it that way) is dropped here when the same remote + argument count was just logged.
local function hookDirect(className, method)
	if type(hookfunction) ~= "function" then return end
	pcall(function()
		local inst = Instance.new(className)
		local fn = inst[method]
		local old
		old = hookfunction(fn, _newcclosure(function(self, ...)
			if active and typeof(self) == "Instance" then
				local pk = table.pack(...)
				local last = pending[#pending]
				if not (last and last[1] == self and last[2] == method and last[3].n == pk.n and last.t == os.clock()) then
					local e = { self, method, pk, exec() and "EXEC" or "game", direct = true }
					e.t = os.clock()
					pending[#pending + 1] = e
				end
			end
			return old(self, ...)
		end))
		inst:Destroy()
		log("hooked " .. className .. "." .. method .. " (direct calls)")
	end)
end
hookDirect("RemoteEvent", "FireServer")
hookDirect("UnreliableRemoteEvent", "FireServer")
hookDirect("RemoteFunction", "InvokeServer")

-- PROPERTY WRITES (__newindex, executor only, any property, not on its own GUI) ---------------------------------------------------
pcall(function()
	local oldNI
	oldNI = _hookmetamethod(game, "__newindex", _newcclosure(function(self, k, v)
		if active and exec() and typeof(self) == "Instance" and not ownGui(self) then
			local key = ("SET %s.%s (%s)"):format(short(self), tostring(k), self.ClassName)
			aggregate(key, fmt(v))
			count(S.sets, tostring(k) .. " on " .. self.ClassName, fmt(v))
		end
		return oldNI(self, k, v)
	end))
	log("hooked __newindex")
end)

-- EXECUTOR FUNCTIONS: replaced in the shared env, so the other script gets our wrapper (we keep the originals above) ----------------
local function wrap(name, describe)
	local orig = env[name]
	if type(orig) ~= "function" then return end
	env[name] = function(...)
		if active then
			local pk = table.pack(...)
			local ok, d = pcall(describe or fmtArgs, pk)
			pending[#pending + 1] = { name, "fn", pk, "EXEC", nil, ok and d or "?" }
			count(S.fns, name, ok and d or "?")
		end
		return orig(...)
	end
	log("wrapped " .. name)
end
for _, n in ipairs({ "fireproximityprompt", "firetouchinterest", "fireclickdetector", "firesignal", "mousemoverel", "mousemoveabs",
	"mouse1click", "mouse1press", "mouse1release", "mouse2click", "keypress", "keyrelease", "keyclick", "setfpscap", "queue_on_teleport",
	"setsimulationradius", "sethiddenproperty", "setscriptable", "fireserver" }) do wrap(n) end
wrap("getconnections", function(pk) return fmt(pk[1]) end)
wrap("hookfunction", function(pk) return "hooks " .. tostring(pk[1]) end)
wrap("hookmetamethod", function(pk) return "hooks " .. fmt(pk[1]) .. " " .. tostring(pk[2]) end)
wrap("getgc", function(pk) return "getgc(" .. tostring(pk[1]) .. ")" end)
local function reqDesc(pk)
	local r = pk[1]
	if type(r) ~= "table" then return "?" end
	local hn = {}
	if type(r.Headers) == "table" then for k in pairs(r.Headers) do hn[#hn + 1] = tostring(k) end end -- header NAMES only (values can hold tokens)
	table.sort(hn)
	return ("%s %s headers={%s} body=%s"):format(tostring(r.Method), tostring(r.Url), table.concat(hn, ","), tostring(r.Body or ""):sub(1, 600))
end
wrap("request", reqDesc)
wrap("http_request", reqDesc)
wrap("writefile", function(pk) return tostring(pk[1]) .. " (" .. #tostring(pk[2] or "") .. " bytes): " .. tostring(pk[2] or ""):sub(1, 300) end)
wrap("readfile", function(pk) return tostring(pk[1]) end)
wrap("setclipboard", function(pk) return tostring(pk[1]):sub(1, 200) end)
-- which game modules it reads: that is where its knowledge of the game comes from
do
	local orig = env.require or require
	env.require = function(m, ...)
		if active then
			local d = typeof(m) == "Instance" and full(m) or tostring(m)
			if not S.requires[d] then S.requires[d] = true; log("FN require " .. d) end
		end
		return orig(m, ...)
	end
end
-- every chunk of code it loads, saved as is (obfuscated or not)
do
	local orig = env.loadstring or loadstring
	env.loadstring = function(src, name, ...)
		if active and type(src) == "string" then
			S.sources = S.sources + 1
			local file = ("%s/src_%d.lua"):format(DIR, S.sources)
			pcall(_writefile, file, src)
			log(("SOURCE #%d loaded (%d bytes) -> %s"):format(S.sources, #src, file))
		end
		return orig(src, name, ...)
	end
end

-- WORLD CONTEXT (v3): where the actor stands, which way it faces, what is closest -------------------------------------------------
local interest, interestAt = {}, -99
local function anyPos(d)
	if d:IsA("Model") then local ok, cf = pcall(d.GetPivot, d); return ok and cf.Position or nil end
	if d:IsA("BasePart") then return d.Position end
end
-- distance from `from` to the nearest SURFACE of an object (what a punch / pickup range really measures), not to its centre
local function surfaceDist(d, from)
	local best
	local list = d:IsA("BasePart") and { d } or {}
	for _, x in ipairs(d:GetDescendants()) do if x:IsA("BasePart") then list[#list + 1] = x end end
	for _, p in ipairs(list) do
		local rel = p.CFrame:PointToObjectSpace(from)
		local h = p.Size / 2
		local c = Vector3.new(math.clamp(rel.X, -h.X, h.X), math.clamp(rel.Y, -h.Y, h.Y), math.clamp(rel.Z, -h.Z, h.Z))
		local dd = (p.CFrame:PointToWorldSpace(c) - from).Magnitude
		if not best or dd < best then best = dd end
	end
	return best
end
local function rescan()
	interestAt = os.clock()
	local list = {}
	local function add(d, kind)
		local p = anyPos(d)
		if p then list[#list + 1] = { inst = d, kind = kind, pos = p } end
	end
	for _, d in ipairs(CS:GetTagged("Cash Register")) do add(d, "register") end
	local robs = workspace:FindFirstChild("Robberies")
	if robs then
		for _, d in ipairs(robs:GetDescendants()) do
			local n = d.Name
			if n == "Destroyable Door" or n == "VaultDoor" or n == "SafeKeypad" or n == "ElectricalBox" or n == "Gold" or n == "Money" then
				if not (n == "Gold" or n == "Money") then add(d, n) end
			end
		end
	end
	for _, d in ipairs(CS:GetTagged("Money Collect Interactable")) do if d:GetAttribute("Enabled") == true then add(d, "moneyPile") end end
	for _, d in ipairs(CS:GetTagged("Item Collect Interactable")) do if d:GetAttribute("Enabled") == true then add(d, "itemPile") end end
	local dr = workspace:FindFirstChild("Drops")
	if dr then for _, d in ipairs(dr:GetChildren()) do add(d, "drop") end end
	local sp = workspace:FindFirstChild("Spawned")
	local dl = sp and sp:FindFirstChild("Dealer")
	if dl then for _, d in ipairs(dl:GetDescendants()) do if d:IsA("BasePart") and d:GetAttribute("ItemStore") == "Dealer" and d.Position.Y > -3 then add(d, "dealer") end end end
	local veh = workspace:FindFirstChild("Vehicles")
	local mine = veh and veh:FindFirstChild(lp.Name)
	local seat = mine and mine:FindFirstChild("DriveSeat", true)
	if seat then add(seat, "myCarSeat") end
	interest = list
end
local function stateOf(d)
	local t = {}
	for _, k in ipairs({ "Health", "Opened", "TimedOut", "Enabled", "Destroyed", "Disabled" }) do
		local v = d:GetAttribute(k)
		if v ~= nil then t[#t + 1] = k .. "=" .. tostring(v) end
	end
	return table.concat(t, ",")
end
local function nearest(h, n)
	if os.clock() - interestAt > 3 then pcall(rescan) end
	local res = {}
	local pos = h.Position
	for _, it in ipairs(interest) do
		if it.inst.Parent then
			local p = anyPos(it.inst) or it.pos
			res[#res + 1] = { it = it, d = (p - pos).Magnitude, p = p }
		end
	end
	table.sort(res, function(a, b) return a.d < b.d end)
	local out2 = {}
	local look = h.CFrame.LookVector
	for i = 1, math.min(n, #res) do
		local r = res[i]
		local flat = Vector3.new(r.p.X - pos.X, 0, r.p.Z - pos.Z)
		local dot = flat.Magnitude > 0.1 and (Vector3.new(look.X, 0, look.Z).Unit):Dot(flat.Unit) or 0
		local surf = (r.it.kind ~= "moneyPile" and r.it.kind ~= "itemPile" and r.it.kind ~= "drop") and surfaceDist(r.it.inst, pos) or nil
		out2[#out2 + 1] = ("%s '%s' d=%.1f%s dot=%.2f dy=%.1f %s"):format(r.it.kind, r.it.inst.Name, r.d, surf and (" surf=%.1f"):format(surf) or "", dot, r.p.Y - pos.Y, stateOf(r.it.inst))
	end
	return out2, res
end
local function ctx()
	local h = hrp()
	if not h then return "me=?" end
	local look = h.CFrame.LookVector
	local near = nearest(h, 3)
	local c = lp.Character
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	local tool = c and c:FindFirstChildOfClass("Tool")
	return ("me=%s look=(%.2f,%.2f) v=%.0f %s tool=%s | %s"):format(v3(h.Position), look.X, look.Z, h.AssemblyLinearVelocity.Magnitude,
		hum and hum:GetState().Name or "?", tool and tool.Name or "-", #near > 0 and table.concat(near, " ; ") or "nothing near")
end

-- pending queue -> log (remotes throttled per remote+side when spamming; EXEC remotes never throttled)
local rate = {}
local function allowed(key)
	local now = os.clock()
	local r = rate[key]
	if not r or now - r.t > 5 then r = { t = now, n = 0 }; rate[key] = r end
	r.n = r.n + 1
	if r.n <= 8 then return true end
	if r.n == 9 then log("(" .. key .. " is spamming - throttled)") end
	return r.n % 50 == 0
end
task.spawn(function()
	while active or #pending > 0 do
		task.wait(0.05)
		while #pending > 0 do
			local q = table.remove(pending, 1)
			if q[2] == "fn" then
				log(("FN %s %s"):format(q[1], q[6] or ""))
			elseif q[1] == "HTTP" then
				log(("HTTP %s %s%s"):format(q[2], tostring(q[3][1]), q[3][2] ~= nil and (" body=" .. tostring(q[3][2]):sub(1, 600)) or ""))
			else
				local target = full(q[1])
				local key = q[4] .. " " .. target
				local args = fmtArgs(q[3])
				count(S.remotes, q[4] .. " " .. q[2] .. " " .. target, args)
				if q[4] == "EXEC" or allowed(key) then
					local line = ("REMOTE %s %s %s (%s)"):format(q[4], q[2], target, args)
					if q[5] then line = line .. " -> " .. fmtArgs(q[5]) end
					if q.direct then line = line .. "  [direct call]" end
					local okc, cx = pcall(ctx)
					if okc then line = line .. "  @ " .. cx end
					log(line)
				end
			end
		end
	end
end)

-- INCOMING (server -> client) -----------------------------------------------------------------------------------------------------
local function watchIncoming(r)
	if r:IsA("RemoteEvent") or r:IsA("UnreliableRemoteEvent") then
		conn(r.OnClientEvent:Connect(function(...)
			if not active then return end
			local key = "IN " .. r.Name
			count(S.incoming, full(r), fmtArgs(table.pack(...)))
			if allowed(key) then log(("INCOMING %s (%s)"):format(full(r), fmtArgs(table.pack(...)))) end
		end))
	end
end
for _, d in ipairs(RS:GetDescendants()) do pcall(watchIncoming, d) end
conn(RS.DescendantAdded:Connect(function(d) pcall(watchIncoming, d) end))

-- TRACK: you + your car ---------------------------------------------------------------------------------------------------------
local function myCar()
	local v = workspace:FindFirstChild("Vehicles")
	return v and v:FindFirstChild(lp.Name)
end
local lastMe, lastCar, lastLine = nil, nil, 0
conn(RunService.Heartbeat:Connect(function()
	if not active then return end
	local now = os.clock()
	if now - lastLine < 0.1 then return end
	lastLine = now
	local h = hrp()
	local c = lp.Character
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	if h then
		local p = h.Position
		if lastMe and (p - lastMe).Magnitude > 30 then log(("JUMP me %.0f st %s -> %s"):format((p - lastMe).Magnitude, v3(lastMe), v3(p))) end
		if not lastMe or (p - lastMe).Magnitude > 1.5 then
			log(("TRACK me %s v=%.0f state=%s seat=%s"):format(v3(p), h.AssemblyLinearVelocity.Magnitude, hum and hum:GetState().Name or "?",
				hum and hum.SeatPart and hum.SeatPart.Name or "-"))
			lastMe = p
		end
	end
	local car = myCar()
	if car then
		local ok, cf = pcall(car.GetPivot, car)
		if ok then
			local p = cf.Position
			if lastCar and (p - lastCar).Magnitude > 30 then log(("JUMP car %.0f st %s -> %s"):format((p - lastCar).Magnitude, v3(lastCar), v3(p))) end
			if not lastCar or (p - lastCar).Magnitude > 3 then
				local seat = car:FindFirstChild("DriveSeat", true)
				log(("TRACK car %s v=%.0f anchored=%s"):format(v3(p), seat and seat.AssemblyLinearVelocity.Magnitude or -1, seat and tostring(seat.Anchored) or "?"))
				lastCar = p
			end
		end
	end
end))

-- humanoid + tools
local function watchChar(c)
	local hum = c:WaitForChild("Humanoid", 10)
	if not hum then return end
	conn(hum:GetPropertyChangedSignal("SeatPart"):Connect(function() log(hum.SeatPart and ("SEAT in " .. full(hum.SeatPart)) or "SEAT out") end))
	conn(hum.StateChanged:Connect(function(_, new) if active then log("STATE " .. new.Name) end end))
	conn(hum.Died:Connect(function() log("DIED") end))
	for _, p in ipairs({ "WalkSpeed", "JumpPower", "HipHeight", "PlatformStand", "Sit" }) do
		conn(hum:GetPropertyChangedSignal(p):Connect(function() if active then log(("HUMANOID %s = %s"):format(p, tostring(hum[p]))) end end))
	end
	conn(c.ChildAdded:Connect(function(t) if t:IsA("Tool") then log(("TOOL equipped %s attrs=%s"):format(t.Name, fmt(t:GetAttributes()))) end end))
	conn(c.ChildRemoved:Connect(function(t) if t:IsA("Tool") then log("TOOL unequipped " .. t.Name) end end))
end
if lp.Character then task.spawn(watchChar, lp.Character) end
conn(lp.CharacterAdded:Connect(function(c) log("CHARACTER respawned"); task.spawn(watchChar, c) end))
local bp = lp:FindFirstChild("Backpack")
if bp then
	conn(bp.ChildAdded:Connect(function(t) log(("BACKPACK + %s (%s) attrs=%s"):format(t.Name, t.ClassName, fmt(t:GetAttributes()))) end))
	conn(bp.ChildRemoved:Connect(function(t) log("BACKPACK - " .. t.Name) end))
end
conn(workspace:GetPropertyChangedSignal("Gravity"):Connect(function() log("workspace.Gravity = " .. workspace.Gravity) end))
local MOVERS = { BodyVelocity = true, BodyPosition = true, BodyGyro = true, BodyForce = true, BodyThrust = true, BodyAngularVelocity = true,
	LinearVelocity = true, AngularVelocity = true, AlignPosition = true, AlignOrientation = true, VectorForce = true, Torque = true,
	Weld = true, WeldConstraint = true, Motor6D = true }
conn(workspace.DescendantAdded:Connect(function(d)
	if not active or not MOVERS[d.ClassName] then return end
	local c, car = lp.Character, myCar()
	if (c and d:IsDescendantOf(c)) or (car and d:IsDescendantOf(car)) then log("MOVER added " .. d.ClassName .. " in " .. full(d.Parent)) end
end))

-- DATA: the game's player-data table (money, inventory ...) ------------------------------------------------------------------------
local data
local function findData()
	if type(_getgc) ~= "function" then return end
	pcall(function()
		for i, t in ipairs(_getgc(true)) do
			if type(t) == "table" and type(rawget(t, "money")) == "number" and rawget(t, "globalTransferCooldown") ~= nil then data = t; break end
			if i % 5000 == 0 then task.wait() end
		end
	end)
	log(data and "DATA player data found" or "DATA player data NOT found")
	if data then log("DATA start " .. fmt(data)) end
end
local function flat(t, prefix, outT, depth, seen)
	if depth > 4 or seen[t] then return end
	seen[t] = true
	for k, v in pairs(t) do
		local key = prefix .. tostring(k)
		if type(v) == "table" then flat(v, key .. ".", outT, depth + 1, seen)
		elseif type(v) ~= "function" and type(v) ~= "userdata" then outT[key] = tostring(v) end
	end
end
task.spawn(function()
	findData()
	local prev = {}
	if data then flat(data, "", prev, 0, {}) end
	while active and data do
		task.wait(0.5)
		local cur = {}
		pcall(flat, data, "", cur, 0, {})
		for k, v in pairs(cur) do if prev[k] ~= v then log(("DATA %s: %s -> %s"):format(k, tostring(prev[k]), v)) end end
		for k, v in pairs(prev) do if cur[k] == nil then log(("DATA %s: %s -> (gone)"):format(k, v)) end end
		prev = cur
	end
end)

-- GUI: game screens opening / closing (shop, keypad, phone ...) ---------------------------------------------------------------------
local pg = lp:FindFirstChildOfClass("PlayerGui")
if pg then
	local function watchGui(g)
		if g:IsA("ScreenGui") then
			conn(g:GetPropertyChangedSignal("Enabled"):Connect(function() if active then log(("GUI %s Enabled=%s"):format(g.Name, tostring(g.Enabled))) end end))
			for _, f in ipairs(g:GetChildren()) do
				if f:IsA("GuiObject") then
					conn(f:GetPropertyChangedSignal("Visible"):Connect(function() if active then log(("GUI %s.%s Visible=%s"):format(g.Name, f.Name, tostring(f.Visible))) end end))
				end
			end
		end
	end
	for _, g in ipairs(pg:GetChildren()) do watchGui(g) end
	conn(pg.ChildAdded:Connect(function(g) log("GUI added " .. g.Name); watchGui(g) end))
	conn(pg.ChildRemoved:Connect(function(g) log("GUI removed " .. g.Name) end))
end

-- ROBBERY state ---------------------------------------------------------------------------------------------------------------------
local rob = workspace:FindFirstChild("Robberies")
local doneRob, stopping = {}, false
local finish
local function opened(i)
	local cur = i
	while cur and cur.Parent and cur.Parent ~= rob do cur = cur.Parent end
	local root = (cur and cur.Parent == rob) and cur.Name or "?"
	log(("==================== MARK: %s opened (%s) me=%s ===================="):format(root, i.Name, hrp() and v3(hrp().Position) or "?"))
	local n = root:lower()
	if n:find("bank") then doneRob.bank = true elseif n:find("jewel") then doneRob.jeweler = true elseif n:find("club") then doneRob.club = true end
	if doneRob.bank and doneRob.jeweler and doneRob.club and not stopping then
		stopping = true
		log("all three robbed (v3: still recording, press End when you are done)")
	end
end
local watched = {}
local function watchRob(i)
	if watched[i] then return end
	watched[i] = true
	conn(i.AttributeChanged:Connect(function(a)
		if not active then return end
		local v = i:GetAttribute(a)
		log(("ROBBERY %s @%s = %s"):format(full(i), a, fmt(v)))
		if (a == "Opened" or a == "Open" or a == "Robbed") and v == true then opened(i) end
	end))
	if i:IsA("ValueBase") then
		conn(i.Changed:Connect(function(v) if active then log(("ROBBERY %s = %s"):format(full(i), fmt(v))) end end))
	end
end
if rob then
	for _, d in ipairs(rob:GetDescendants()) do watchRob(d) end
	watchRob(rob)
	conn(rob.DescendantAdded:Connect(function(d) watchRob(d) end))
	-- starting state of every robbery (open / cooldown attributes) so the log says what was already robbed
	for _, r in ipairs(rob:GetChildren()) do log(("ROBBERY start %s attrs=%s"):format(r.Name, fmt(r:GetAttributes()))) end
end
log(("start: me=%s car=%s gravity=%s"):format(hrp() and v3(hrp().Position) or "?", myCar() and v3(myCar():GetPivot().Position) or "none", tostring(workspace.Gravity)))

-- BOMB / EXPLOSION / HEALTH TRACE (v2) ----------------------------------------------------------------------------------------------
-- Works with ANY script or by hand: where a thrown bomb really lands and rests, what it welds to, every Explosion (radius!), what
-- gets destroyed, every health loss with your position, the distance to each bomb and who else stands near, and the car spawning.
local bombs, destroyedLines, lastDmg = {}, 0, {}
local function nm(d) return d.Name:lower() end
local function bombish(d)
	local n = nm(d)
	return n:find("bomb", 1, true) or n:find("explo", 1, true) or n:find("blast", 1, true)
end
local function posOf(d)
	if d:IsA("BasePart") then return d.Position end
	if d:IsA("Model") then local ok, cf = pcall(d.GetPivot, d); if ok then return cf.Position end end
	if d:IsA("Explosion") then return d.Position end
	return nil
end
local function mine(d)
	local c, bpk = lp.Character, lp:FindFirstChild("Backpack")
	if c and d:IsDescendantOf(c) then return true end
	if bpk and d:IsDescendantOf(bpk) then return true end
	return false
end
local function meDist(p) local h = hrp(); return (h and p) and (h.Position - p).Magnitude or -1 end
local function nearOthers(pos, r)
	local seen, list = {}, {}
	pcall(function()
		for _, part in ipairs(workspace:GetPartBoundsInRadius(pos, r)) do
			local m = part.Parent
			local hm = m and m:FindFirstChildOfClass("Humanoid")
			if hm and m ~= lp.Character and not seen[m] and #list < 6 then
				seen[m] = true
				list[#list + 1] = ("%s(%.0fst,hp%.0f)"):format(m.Name, (part.Position - pos).Magnitude, hm.Health)
			end
		end
	end)
	return #list > 0 and table.concat(list, ",") or "none"
end
conn(workspace.DescendantAdded:Connect(function(d)
	if not active then return end
	if d:IsA("Explosion") then
		local p = d.Position
		log(("EXPLOSION at %s radius=%.1f pressure=%.0f visible=%s dist to me=%.1f parent=%s | bombs known: %d"):format(v3(p), d.BlastRadius, d.BlastPressure, tostring(d.Visible), meDist(p), full(d.Parent), (function() local n = 0; for _ in pairs(bombs) do n = n + 1 end; return n end)()))
		return
	end
	if (d:IsA("BasePart") or d:IsA("Model")) and bombish(d) and not mine(d) then
		local par = d.Parent
		if par and par ~= workspace and bombish(par) then return end -- only the top of a bomb, not each of its parts
		local p = posOf(d)
		bombs[d] = { born = os.clock(), last = p, rested = false }
		log(("BOMB born %s [%s] at %s dist to me=%.1f parent=%s attrs=%s"):format(full(d), d.ClassName, p and v3(p) or "?", meDist(p), full(d.Parent), fmt(d:GetAttributes())))
	end
end))
conn(workspace.DescendantRemoving:Connect(function(d)
	if not active then return end
	if bombs[d] then
		log(("BOMB gone %s after %.2f s, last at %s (dist to me %.1f)"):format(d.Name, os.clock() - bombs[d].born, bombs[d].last and v3(bombs[d].last) or "?", meDist(bombs[d].last)))
		bombs[d] = nil
		return
	end
	-- pieces of a robbery that disappear (a blown vault door, a destroyed door)
	if rob and d:IsDescendantOf(rob) and destroyedLines < 80 then
		local p = posOf(d)
		if p and (d:IsA("BasePart") and d.Size.Magnitude > 3 or d:IsA("Model")) then
			destroyedLines = destroyedLines + 1
			log(("ROBBERY removed %s at %s (dist to me %.1f)"):format(full(d), v3(p), meDist(p)))
		end
	end
end))
conn(workspace.DescendantAdded:Connect(function(d)
	if not active or not (d:IsA("WeldConstraint") or d:IsA("Weld") or d:IsA("RopeConstraint")) then return end
	local cur = d.Parent
	while cur and cur ~= workspace do
		if bombs[cur] then
			local a1 = d:IsA("RopeConstraint") and d.Attachment1 or d.Part1
			log(("BOMB %s attached via %s to %s"):format(cur.Name, d.ClassName, a1 and full(a1) or "?"))
			return
		end
		cur = cur.Parent
	end
end))
-- positions of every tracked bomb while it flies / rests, plus a 0.25 s trace of your health and distance while bombs exist
local lastB, lastTrace, afterBomb = 0, 0, 0
conn(RunService.Heartbeat:Connect(function()
	if not active then return end
	local now = os.clock()
	local any = false
	if now - lastB >= 0.1 then
		lastB = now
		for d, b in pairs(bombs) do
			any = true
			local p = posOf(d)
			if p and (not b.last or (p - b.last).Magnitude > 0.7) then
				log(("BOMB %s moved to %s (v=%.0f, %.1f s old, dist to me %.1f)"):format(d.Name, v3(p), d:IsA("BasePart") and d.AssemblyLinearVelocity.Magnitude or -1, now - b.born, meDist(p)))
				b.last, b.rested = p, false
			elseif p and not b.rested and now - b.born > 0.5 then
				b.rested = true
				log(("BOMB %s RESTING at %s (%.1f s after it appeared, dist to me %.1f)"):format(d.Name, v3(p), now - b.born, meDist(p)))
			end
		end
	end
	if any then afterBomb = now end
	if now - afterBomb < 12 and now - lastTrace >= 0.25 then
		lastTrace = now
		local c = lp.Character
		local hm = c and c:FindFirstChildOfClass("Humanoid")
		local ds = {}
		for d, b in pairs(bombs) do ds[#ds + 1] = ("%.0f"):format(meDist(b.last)) end
		local h = hrp()
		log(("BTRACE hp=%s me=%s dist to bombs=[%s]"):format(hm and ("%.0f"):format(hm.Health) or "?", h and v3(h.Position) or "?", table.concat(ds, ",")))
	end
end))
-- every health loss (what, where, how far from each bomb, who is standing near) and the death with its last hits
local function watchHealth(c)
	local hm = c:WaitForChild("Humanoid", 10)
	if not hm then return end
	local last = hm.Health
	conn(hm.HealthChanged:Connect(function(hp)
		if not active then return end
		local d = hp - last
		last = hp
		if d > -0.5 then return end
		local h = hrp()
		local ds = {}
		for bd, b in pairs(bombs) do ds[#ds + 1] = ("%s %.0fst"):format(bd.Name, meDist(posOf(bd) or b.last)) end
		local line = ("HEALTH %.0f -> %.0f (%+.0f) me=%s state=%s bombs=[%s] near=%s"):format(hp - d, hp, d, h and v3(h.Position) or "?", hm:GetState().Name, table.concat(ds, ", "), h and nearOthers(h.Position, 60) or "?")
		log(line)
		lastDmg[#lastDmg + 1] = line
		if #lastDmg > 6 then table.remove(lastDmg, 1) end
	end))
	conn(hm.Died:Connect(function()
		local h = hrp()
		log(("==================== MARK: YOU DIED at %s ===================="):format(h and v3(h.Position) or "?"))
		for _, l in ipairs(lastDmg) do log("  last hit: " .. l) end
	end))
end
if lp.Character then task.spawn(watchHealth, lp.Character) end
conn(lp.CharacterAdded:Connect(function(c) lastDmg = {}; task.spawn(watchHealth, c) end))
-- the car appearing / disappearing: the remote call right before it in the log is the car spawn call
local function watchVehicles(v)
	conn(v.ChildAdded:Connect(function(c) if c.Name == lp.Name then log(("==================== MARK: YOUR CAR SPAWNED at %s ===================="):format(posOf(c) and v3(posOf(c)) or "?")) end end))
	conn(v.ChildRemoved:Connect(function(c) if c.Name == lp.Name then log("==================== MARK: YOUR CAR REMOVED ====================") end end))
end
if workspace:FindFirstChild("Vehicles") then watchVehicles(workspace.Vehicles) end
conn(workspace.ChildAdded:Connect(function(c) if c.Name == "Vehicles" then watchVehicles(c) end end))
-- geometry of the robberies once at the start: where the vault door / safes / piles really are (bounding boxes)
local function geo(i, tag)
	local ok, cf, size = pcall(function()
		if i:IsA("Model") then return i:GetBoundingBox() end
		if i:IsA("BasePart") then return i.CFrame, i.Size end
	end)
	if ok and cf then log(("GEO %s %s centre=%s size=%s attrs=%s"):format(tag, i.ClassName, v3(cf.Position), v3(size), fmt(i:GetAttributes()))) end
end
if rob then
	task.spawn(function()
		for _, r in ipairs(rob:GetChildren()) do
			geo(r, "robbery " .. r.Name)
			local n = 0
			for _, d in ipairs(r:GetChildren()) do
				if n < 14 then n = n + 1; geo(d, "  " .. r.Name .. "." .. d.Name) end
			end
		end
	end)
end
-- M = drop a note in the log (press it when you throw / when something goes wrong); the camera and body direction at every click
conn(UIS.InputBegan:Connect(function(i, gp)
	if i.KeyCode == Enum.KeyCode.M and not gp then
		log(("==================== NOTE (M) me=%s ===================="):format(hrp() and v3(hrp().Position) or "?"))
	elseif i.UserInputType == Enum.UserInputType.MouseButton1 and hrp() then
		local cam = workspace.CurrentCamera
		log(("AIM click: body look=%s camera look=%s"):format(v3(hrp().CFrame.LookVector), cam and v3(cam.CFrame.LookVector) or "?"))
	end
end))

-- NEAR / HEADING / ANIM trackers (v3) ----------------------------------------------------------------------------------------------
do
	local lastNear, lastPos, lastLook = -99, nil, nil
	local lastHead = -99
	conn(RunService.Heartbeat:Connect(function()
		if not active then return end
		local now = os.clock()
		local h = hrp()
		if not h then return end
		if now - lastNear >= 0.5 then
			local look = h.CFrame.LookVector
			local moved = not lastPos or (h.Position - lastPos).Magnitude > 1
			local turned = not lastLook or look:Dot(lastLook) < 0.97
			local near, all = nearest(h, 3)
			local close = all[1] and all[1].d < 45
			if (moved or turned) and close or now - lastNear >= 3 then
				lastNear, lastPos, lastLook = now, h.Position, look
				log("NEAR " .. ctx())
			else
				lastNear = now
			end
		end
		if now - lastHead >= 1 then
			lastHead = now
			local v = h.AssemblyLinearVelocity
			local flatV = Vector3.new(v.X, 0, v.Z)
			if flatV.Magnitude > 4 then
				local _, all = nearest(h, 1)
				local best, bs
				for i = 1, math.min(#all, 40) do
					local r = all[i]
					local dir = Vector3.new(r.p.X - h.Position.X, 0, r.p.Z - h.Position.Z)
					if dir.Magnitude > 3 and r.d < 400 then
						local a = flatV.Unit:Dot(dir.Unit)
						if a > 0.96 and (not bs or r.d < bs) then best, bs = r, r.d end
					end
				end
				if best then log(("HEADING toward %s '%s' d=%.0f speed=%.0f"):format(best.it.kind, best.it.inst.Name, best.d, flatV.Magnitude)) end
			end
		end
	end))
	-- animations (the punch swing shows up here with its id); idle / walk noise is skipped
	local NOISE = { "idle", "walk", "run", "jump", "fall", "climb", "swim", "sit", "land", "toolnone", "pose", "freefall" }
	local function hookAnim(c)
		local hum = c:WaitForChild("Humanoid", 10)
		local an = hum and (hum:FindFirstChildOfClass("Animator") or hum:WaitForChild("Animator", 10))
		if not an then return end
		conn(an.AnimationPlayed:Connect(function(t)
			if not active then return end
			local n = (t.Name or ""):lower()
			for _, w in ipairs(NOISE) do if n:find(w, 1, true) then return end end
			log(("ANIM %s id=%s len=%.2f prio=%s @ %s"):format(t.Name, tostring(t.Animation and t.Animation.AnimationId), t.Length, tostring(t.Priority), select(2, pcall(ctx))))
		end))
	end
	if lp.Character then task.spawn(hookAnim, lp.Character) end
	conn(lp.CharacterAdded:Connect(function(c) task.spawn(hookAnim, c) end))
end

-- FINISH ----------------------------------------------------------------------------------------------------------------------------
local function summary(why)
	local L = { "SCRIPT SPY SUMMARY  (" .. tostring(why) .. ", " .. ("%.0f"):format(os.clock() - T0) .. " s, " .. #out .. " log lines)", "" }
	local function block(title, tbl)
		L[#L + 1] = "== " .. title
		local keys = {}
		for k in pairs(tbl) do keys[#keys + 1] = k end
		table.sort(keys, function(a, b) return tbl[a].n > tbl[b].n end)
		for _, k in ipairs(keys) do L[#L + 1] = ("  x%-5d %s   e.g. %s"):format(tbl[k].n, k, tostring(tbl[k].ex):sub(1, 220)) end
		L[#L + 1] = ""
	end
	block("REMOTES (EXEC = the other script)", S.remotes)
	block("METHODS the other script called", S.calls)
	block("PROPERTIES the other script wrote", S.sets)
	block("EXECUTOR FUNCTIONS it used", S.fns)
	block("INCOMING from the server", S.incoming)
	L[#L + 1] = "== URLS"
	for _, u in ipairs(S.urls) do L[#L + 1] = "  " .. u end
	L[#L + 1] = "== GAME MODULES it required"
	for k in pairs(S.requires) do L[#L + 1] = "  " .. k end
	L[#L + 1] = ("== SOURCES saved: %d (workspace/%s/src_N.lua)"):format(S.sources, DIR)
	return table.concat(L, "\n")
end
local flushed = 0
local function flushLog()
	if flushed >= #out then return end
	local chunk = table.concat(out, "\n", flushed + 1, #out) .. "\n"
	if _appendfile then
		pcall(_appendfile, DIR .. "/log.txt", chunk)
	else
		pcall(_writefile, DIR .. "/log.txt", table.concat(out, "\n"))
	end
	flushed = #out
end
local function save(why)
	flushLog()
	local s = summary(why)
	pcall(_writefile, DIR .. "/summary.txt", s)
	return s
end
function finish(why)
	if finished then return end
	finished, active = true, false
	log("FINISH: " .. tostring(why))
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	local s = save(why)
	pcall(_setclipboard, s)
	print(("[spy] done: %d lines -> workspace/%s/log.txt + summary.txt (summary copied)"):format(#out, DIR))
end
env.ScriptSpy = { Finish = finish }
-- saved every 10 s too, so a crash or a kick does not lose the run
pcall(_writefile, DIR .. "/log.txt", "")
task.spawn(function() while active do task.wait(10); if active then save("running") end end end)

-- YOUR inputs too: pressing something by hand (detonating a bomb, a hotbar key, E on a pile) shows up next to the remote it fires
conn(UIS.InputBegan:Connect(function(i, gp)
	if i.UserInputType == Enum.UserInputType.Keyboard then log(("INPUT key down %s%s"):format(i.KeyCode.Name, gp and " (gui)" or ""))
	elseif i.UserInputType ~= Enum.UserInputType.MouseMovement and i.UserInputType ~= Enum.UserInputType.Touch then log(("INPUT %s down"):format(i.UserInputType.Name)) end
end))
conn(UIS.InputEnded:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.Keyboard then log("INPUT key up " .. i.KeyCode.Name)
	elseif i.UserInputType ~= Enum.UserInputType.MouseMovement and i.UserInputType ~= Enum.UserInputType.Touch then log(("INPUT %s up"):format(i.UserInputType.Name)) end
end))
conn(UIS.InputBegan:Connect(function(i, gp)
	if i.KeyCode == Enum.KeyCode.End then finish("End pressed")
	elseif i.KeyCode == Enum.KeyCode.Semicolon and not gp then finish("; pressed")
	elseif i.KeyCode == Enum.KeyCode.RightControl then finish("Right Ctrl pressed") end
end))
task.delay(7200, function() finish("2 hour limit") end)
print("[spy] v3 recording everything (positions, facing, nearest targets, requests, animations). Leave it on; press End or ; to finish.")
log("recording started")
