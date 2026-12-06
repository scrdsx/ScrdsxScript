-- Robbery autofarm: jeweler (storage safe + office safe), bank, club, then parks the car under the map.
-- How it moves (measured from a working farm with tools/probes/script_spy.lua, 2026-12-06):
--   * only the CAR travels, with you seated in it: straight up in 600-stud steps (one per 0.1 s) to about 0.85x the trip length,
--     one jump to 30 studs over the spot, then it sinks down at 40 studs/s. Bare-character teleports are what got the old farm pulled back.
--   * on foot it follows the recorded routes through the buildings (stairs, the bench, the office chair) at ~60 studs/s, walls off.
--   * robbing uses the game's own interact remote (keypads, office chairs, the car seat) plus the bomb / power box / keypad-code remotes.
-- The remote names re-roll when the game updates. Every remote and id here is LEARNED again the moment the game fires it itself
-- (rob a safe / throw a bomb / sit in your car by hand once), and saved to feyzi_farm.json.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CS = game:GetService("CollectionService")
local Http = game:GetService("HttpService")
local lp = Players.LocalPlayer

local Loot = __import("player/loot")
local O = __import("farm/overlay")
local Sahur = __import("farm/sahur")
local Log = __import("core/log")
local Util = __import("client/utility")

local Farm = {
	Running = false, Info = "idle",
	Bank = true, Club = true, Storage = true, Office = true, Registers = false, -- off for now: the register punch never landed
	RealWalk = true, RealSpeed = 22, -- v1.10: the body walks by its own physics (real velocity, state Running) like the measured farm (v 20-24); never teleported or pinned
	Tween = false, TweenSpeed = 190, -- experimental: travel as the body (no car). OFF by default: the server did not follow a tweened body (sale, keypad and bomb throws all failed)
	Sahur = true, -- a little wooden log character walks the route while the hidden body is tweened (client-side only)
	-- sunk into the floor with the head just showing, like the other autorob script does (v1.9.19). 24 st deep was too deep: the server kept the
	-- body where the car landed and the club bomb flew from the roof. Root is 3 st above the feet, so 4.5 = root 1.5 under the floor.
	-- 7 st: root ~4 under the floor, the head does not show (v1.9.24). Collecting runs from under the floor beneath the piles, so the bank doors never
	-- have to be broken; the bomb throw / punches come up first. History: deeper (24 st) and 4.5 st were followed by the server keeping the body at the car.
	Hide = true, HideWalk = 7, HideLoot = 7, HideThrow = 0, -- 0 = the bomb is thrown from the surface. At 4.5 the charge went off at the car roof (16:15): the server only registers a body that stands above ground for ~1.5 s -- body kept under the floor while walking / collecting (studs below where the route puts you)
	BuyBombs = true, Sell = true, Park = true, Hop = true, Repeat = false, RepeatWait = 10,
	Lift = 300, Climb = 0.85, MaxClimb = 800, Step = 600, FootSpeed = 60,
	Notify = nil, Changed = nil,
}

-- measured 2026-12-06 (KOx folder); overwritten by whatever the game is seen firing
local R = {
	interact = "cf383dd6-44a2-45fa-9c3c-a98d7bfc3d0b", -- (part, kindId, "start" | "stop" | "cancel")
	bomb = "e35f3474-9e22-4fe4-9f0a-48a303241bf1",     -- (bombTool, Vector3 target)
	box = "1424579e-9d30-4e7c-80c6-a92b4fcecf53",      -- (JewelleryStore.ElectricalBox model): power off, no range check
	aim = "c7a728e7-c87c-4a62-b37e-5fdf782b4009",      -- (pitch): the bomb's aim-up (Q): -0.110 ... -0.875 over ~0.6 s, then the click throws
	detonate = "efc5458a-5fcf-4ffd-a2fd-982a39e06347", -- (): the Q key; seen 0.15 s after Q, ~2 s before the club opened
	submit = "7e0ce8e3-ae34-4748-a2cb-8d1f31e62413",   -- (): keypad code entered, the safe you are at opens
	code = "97e00e27-b844-4234-90e0-ebbe17230213",     -- (SafeKeypad model, digits typed so far): "6", "69", "697", "6977"
	sell = "01984919-e615-45c8-af2a-7616588a51f9",     -- (itemName, "Dealer"): sells that item stack, from the car next to a dealer
	hit = "8ac30d9c-afab-4c0d-8dd5-418e827190ed",      -- (): one punch; 5-7 of them ~0.5 s apart break a bank "Destroyable Door"
	buy = "58d2b4de-4a76-4fdd-ae1b-8cbf62946a6c",      -- ("Bomb", "Dealer"): works from the car seat next to a dealer (big run)
	equip = "34d67b1e-49a7-4709-9294-16ebc64b1fc6",    -- ("Bomb"): puts the bomb in your hand
}
local ID = { money = "Ljv", item = "OZp", keypad = "aeR", chair = "K7W", seat = "BLJ", dealer = "Z56" }

-- where things are (world positions from the recordings); the live parts are used whenever they are loaded
local P = {
	clubCar = Vector3.new(-1786, 68, 3055), clubBomb = Vector3.new(-1743, 2, 3012),
	jewelCar = Vector3.new(-396, 28, 3672), officeStand = Vector3.new(-438, 21, 3554),
	park = Vector3.new(-1211, 52, 3553), parkDepth = -24,
}

-- what the buy call is sent with: ("Bomb", "Dealer") in the old protocol; replaced by the exact arguments the game is seen sending
local BUY_ARGS = { "Bomb", "Dealer" }
local DETONATE_ARGS = {}
local COOL_SECS = 600 -- BankRobbery.RobberyTimeout; the jeweler / club show no timer, so the same is assumed
local cool = { job = "", t = {} }
local function coolActive(name)
	if cool.job ~= game.JobId then return false end
	local t = cool.t[name]
	return t ~= nil and os.time() - t < COOL_SECS
end
local function coolMark(name)
	if cool.job ~= game.JobId then cool = { job = game.JobId, t = {} } end
	cool.t[name] = os.time()
	pcall(function() if writefile then writefile("feyzi_farm_cool.json", game:GetService("HttpService"):JSONEncode(cool)) end end)
end
pcall(function()
	if isfile and isfile("feyzi_farm_cool.json") then
		local d = game:GetService("HttpService"):JSONDecode(readfile("feyzi_farm_cool.json"))
		if type(d) == "table" and type(d.t) == "table" then cool = d end
	end
end)
local SAVE = "feyzi_farm.json"
local function save()
	pcall(function()
		if writefile then writefile(SAVE, Http:JSONEncode({ remotes = R, ids = ID, buyArgs = BUY_ARGS, spawn = Farm.SpawnCall })) end
	end)
end
local function load()
	pcall(function()
		if not (isfile and isfile(SAVE)) then return end
		local d = Http:JSONDecode(readfile(SAVE))
		-- the detonate remote is NEVER taken from the save: an earlier "learner" stored the BUY remote there (it picked up the
		-- next call another script made), so every first detonate was a buy call and the real one only fired from the second try
		for k, v in pairs(d.remotes or {}) do if type(v) == "string" and k ~= "detonate" then R[k] = v end end
		for k, v in pairs(d.ids or {}) do if type(v) == "string" then ID[k] = v end end
		if type(d.buyArgs) == "table" and #d.buyArgs > 0 then BUY_ARGS = d.buyArgs end
		if type(d.spawn) == "table" and type(d.spawn.remote) == "string" and type(d.spawn.args) == "table" then Farm.SpawnCall = d.spawn end
	end)
end

-- every farm line also goes to feyzi_farm_log.txt in the workspace folder, so a run can be read back after it went wrong
pcall(function()
	if isfile and isfile("feyzi_farm_log.txt") and writefile then writefile("feyzi_farm_log_prev.txt", readfile("feyzi_farm_log.txt")) end
end)
local fileLines = {}
local function flog(m)
	Log.Add("info", "farm", m, true)
	fileLines[#fileLines + 1] = os.date("%H:%M:%S") .. "  " .. tostring(m)
	if #fileLines > 400 then table.remove(fileLines, 1) end
	pcall(function() if writefile then writefile("feyzi_farm_log.txt", table.concat(fileLines, "\n")) end end)
end

local function changed() if Farm.Changed then task.defer(Farm.Changed) end end
local function say(s)
	if s ~= Farm.Info and Farm.Running then flog(s) end
	Farm.Info = s
	O.Status(s)
	changed()
end
local function notify(m, kind) if Farm.Notify then Farm.Notify(m, kind) end end

-- remotes ----------------------------------------------------------------------------------------------------------------------
local rcache = {}
local function remote(key)
	local name = R[key]
	if not name then return nil end
	local c = rcache[key]
	if c and c.Parent and c.Name == name then return c end
	for _, d in ipairs(RS:GetDescendants()) do
		if d.Name == name and (d:IsA("RemoteEvent") or d:IsA("UnreliableRemoteEvent")) then rcache[key] = d; return d end
	end
	return nil
end
local selfFire = false
local function fire(key, ...)
	local r = remote(key)
	if not r then flog("remote missing: " .. key .. " (" .. tostring(R[key]) .. ")"); return false end
	selfFire = true
	local ok, err = pcall(r.FireServer, r, ...)
	selfFire = false
	if not ok then flog("fire " .. key .. " failed: " .. tostring(err)) end
	return ok
end
local function interact(part, kind, mode)
	local id = ID[kind]
	if not (part and id) then return false end
	return fire("interact", part, id, mode)
end

-- what kind of interactable a part is (for learning its id)
local function kindOf(p)
	if typeof(p) ~= "Instance" then return nil end
	if p.Name == "DriveSeat" then return "seat" end
	if p:FindFirstAncestor("ElectricalBox") then return "box" end
	if p.Parent and p.Parent.Name == "SafeKeypad" then return "keypad" end
	if p:IsA("Seat") and p:FindFirstAncestor("Office") then return "chair" end
	if p:GetAttribute("ItemStore") == "Dealer" then return "dealer" end
	if CS:HasTag(p, "Money Collect Interactable") then return "money" end
	if CS:HasTag(p, "Item Collect Interactable") then return "item" end
	return nil
end
local function learn(key, value, tbl)
	tbl = tbl or R
	if tbl[key] ~= value then
		tbl[key] = value
		rcache[key] = nil
		flog(("learned %s = %s"):format(key, tostring(value)))
		save()
		changed()
	end
end

-- passive learner (called from the loot module's FireServer hook for every call the game makes)
local zeroArg = {} -- recent zero-argument calls, to find the keypad-code remote when a safe opens
local recentCalls = {} -- the game's own calls made by hand (not while the farm runs): the car-out call is found in here
local function encodeArg(v)
	if type(v) == "string" or type(v) == "number" or type(v) == "boolean" then return v end
	if typeof(v) == "Instance" then return { inst = v:GetFullName() } end
	return nil
end
function Farm.Tap(r, ...)
	if not selfFire and R.hit and r.Name == R.hit then Farm.HitCount = (Farm.HitCount or 0) + 1 end -- the game's own punch call (an F press that landed as a swing)
	if selfFire or Loot.Busy then return end -- our own calls and the quick loot's teach nothing
	local n = select("#", ...)
	if not Farm.Running and n <= 4 then
		local args = {}
		for i = 1, n do
			local e = encodeArg((select(i, ...)))
			if e == nil then args = nil; break end
			args[#args + 1] = e
		end
		if args then
			recentCalls[#recentCalls + 1] = { remote = r.Name, args = args, t = os.clock() }
			if #recentCalls > 12 then table.remove(recentCalls, 1) end
		end
	end
	local a, b, c = ...
	if Farm.LearnDetonate and r.Name ~= R.interact and r.Name ~= R.bomb and r.Name ~= R.hit and r.Name ~= R.code and r.Name ~= R.submit then
		local okArgs = n <= 2
		for i = 1, n do
			local v = select(i, ...)
			if not (typeof(v) == "Instance" or typeof(v) == "Vector3" or v == nil or type(v) == "string") then okArgs = false end
		end
		if okArgs then
			Farm.LearnDetonate = false
			DETONATE_ARGS = n > 0 and { ... } or {}
			learn("detonate", r.Name)
			flog(("learned detonate args: %d"):format(n))
			return
		end
	end
	if n == 0 then
		zeroArg[#zeroArg + 1] = { name = r.Name, t = os.clock() }
		if #zeroArg > 8 then table.remove(zeroArg, 1) end
		return
	end
	if typeof(a) == "Instance" and type(b) == "string" and #b <= 6 and (c == "start" or c == "stop" or c == "cancel") then
		learn("interact", r.Name)
		local k = kindOf(a)
		if k then learn(k, b, ID) end
	elseif typeof(a) == "Instance" and a:IsA("Tool") and a.Name:lower():find("bomb") and typeof(b) == "Vector3" then
		learn("bomb", r.Name)
	elseif typeof(a) == "Instance" and a.Name == "ElectricalBox" and n == 1 then
		learn("box", r.Name)
	elseif (a == "Bomb" and b == "Dealer") or (Farm.Shopping and n >= 2 and n <= 4 and type(a) == "string" and a:lower():find("bomb") and r.Name ~= R.equip) then
		-- a shop call: remember its exact arguments (strings / numbers only) so the farm can repeat it
		local args = {}
		for i = 1, n do
			local v = select(i, ...)
			if type(v) == "string" or type(v) == "number" then args[#args + 1] = v else args = nil; break end
		end
		if args then BUY_ARGS = args end
		learn("buy", r.Name)
	elseif a == "Bomb" and n == 1 then
		learn("equip", r.Name)
	elseif typeof(a) == "Instance" and a.Name == "SafeKeypad" and type(b) == "string" and b:match("^%d+$") then
		learn("code", r.Name)
		if #b >= 4 then Farm.SeenCodes = Farm.SeenCodes or {}; Farm.SeenCodes[a] = b; flog(("seen code %s on %s"):format(b, a:GetFullName())) end
	elseif (a == "Gold" or a == "Jewelry") and b == "Dealer" then
		learn("sell", r.Name)
	end
end

-- a safe that opens right after a zero-argument call: that call was the keypad code
local function safes()
	local js = workspace:FindFirstChild("Robberies") and workspace.Robberies:FindFirstChild("JewelleryStore")
	local s = js and js:FindFirstChild("Safes")
	return s and s:GetChildren() or {}
end
local function isOpen(safe)
	if safe:GetAttribute("Opened") == true then return true end
	local v = safe:FindFirstChild("Opened")
	return v and v:IsA("BoolValue") and v.Value == true
end
local watchOn = false
local function watchSafes()
	if watchOn then return end
	watchOn = true
	task.spawn(function()
		local was = {}
		while watchOn do
			for _, s in ipairs(safes()) do
				local o = isOpen(s)
				if o and was[s] == false and not Farm.Running then
					for i = #zeroArg, 1, -1 do
						if os.clock() - zeroArg[i].t < 2 then learn("submit", zeroArg[i].name); break end
					end
				end
				was[s] = o
			end
			task.wait(0.5)
		end
	end)
end

-- the ids for kinds nobody has used by hand yet: ask the game's own interactable objects (they answer :getIdentifier())
local function scanIds()
	if type(getgc) ~= "function" then return 0 end
	local n = 0
	pcall(function()
		local gc = getgc(true)
		for i = 1, #gc do
			local t = gc[i]
			if type(t) == "table" then
				local okI, inst = pcall(rawget, t, "instance")
				if okI and typeof(inst) == "Instance" then
					local k = kindOf(inst)
					if k and k ~= "money" and k ~= "item" then
						local okId, id = pcall(function() return t:getIdentifier() end)
						if okId and type(id) == "string" and #id > 0 and #id <= 8 then learn(k, id, ID); n = n + 1 end
					end
				end
			end
			if i % 5000 == 0 then task.wait() end
		end
	end)
	return n
end

-- run control ------------------------------------------------------------------------------------------------------------------
local stopFlag = false
local function alive() return Farm.Running and not stopFlag end
local function sleep(s)
	local t = os.clock()
	while os.clock() - t < s do
		if not alive() then return false end
		task.wait(0.05)
	end
	return true
end
local Stop = {} -- error value used to unwind a run when it is stopped
local Dead = {} -- error value used to unwind a run when the character died / was replaced
local runChar -- the character the current run started with
local findInv -- defined with the bomb helpers
local robbedState -- defined before runOnce
local function char() return lp.Character end
local function hum() local c = char(); return c and c:FindFirstChildOfClass("Humanoid") end
-- arrested = inside the prison building: nothing works there (throws are refused, the car is far), so the run is unwound like a death
local prisonBox, prisonAt = nil, 0
local function inPrison()
	local c = char()
	local r = c and c:FindFirstChild("HumanoidRootPart")
	if not r then return false end
	if not prisonBox then
		local b = workspace:FindFirstChild("Buildings")
		local m = b and b:FindFirstChild("Prison")
		if m and m:IsA("Model") then
			local ok, cf, sz = pcall(m.GetBoundingBox, m)
			if ok then prisonBox = { cf = cf, sz = sz } end
		end
	end
	if not prisonBox then return false end
	local rel = prisonBox.cf:PointToObjectSpace(r.Position)
	return math.abs(rel.X) < prisonBox.sz.X / 2 and math.abs(rel.Y) < prisonBox.sz.Y / 2 and math.abs(rel.Z) < prisonBox.sz.Z / 2
end
-- every health loss goes to the log with where it happened and who is close (a death used to leave no trace of its cause)
local lastHp, lastHpAt = nil, 0
local function traceHp(h)
	local hp = h.Health
	if lastHp and hp < lastHp - 0.5 and os.clock() - lastHpAt > 0.25 then
		lastHpAt = os.clock()
		local r = char() and char():FindFirstChild("HumanoidRootPart")
		local near = {}
		if r then
			for _, pl in ipairs(game:GetService("Players"):GetPlayers()) do
				local c = pl.Character
				local pr = pl ~= lp and c and c:FindFirstChild("HumanoidRootPart")
				if pr then
					local d = (pr.Position - r.Position).Magnitude
					if d < 200 then near[#near + 1] = ("%s[%s] %.0f st"):format(pl.Name, pl.Team and pl.Team.Name or "?", d) end
				end
			end
		end
		-- NPCs (guards, police) and anything that looks like a projectile / fire / explosion within 60 st: the club took 66 hp with "nobody" near
		local things = {}
		if r then
			pcall(function()
				local Pls = game:GetService("Players")
				local seenM = {}
				for _, p in ipairs(workspace:GetPartBoundsInRadius(r.Position, 80)) do
					if #things >= 6 then break end
					local m = p:FindFirstAncestorOfClass("Model")
					if m and not seenM[m] and m ~= char() and m:FindFirstChildOfClass("Humanoid") and not Pls:GetPlayerFromCharacter(m) then
						seenM[m] = true
						things[#things + 1] = ("npc %s %.0f st"):format(m.Name, (p.Position - r.Position).Magnitude)
					elseif (p.Position - r.Position).Magnitude < 25 then
						local n = p:GetFullName():lower()
						if n:find("bomb") or n:find("explo") or n:find("bullet") or n:find("projectile") or n:find("laser") or p:FindFirstChildWhichIsA("Fire") then
							things[#things + 1] = p:GetFullName():sub(-44)
						end
					end
				end
			end)
		end
		flog(("hp %.0f -> %.0f, state %s, seated %s, at %s, near: %s, things: %s"):format(lastHp, hp, tostring(h:GetState()), tostring(h.SeatPart ~= nil),
			r and ("(%.0f,%.0f,%.0f)"):format(r.Position.X, r.Position.Y, r.Position.Z) or "?", #near > 0 and table.concat(near, ", ", 1, math.min(#near, 5)) or "nobody", #things > 0 and table.concat(things, " | ") or "none"))
	end
	lastHp = hp
end
local function check()
	if not alive() then error(Stop, 0) end
	if runChar then
		local h = hum()
		if h then traceHp(h) end
		if char() ~= runChar or not h or h.Health <= 0 then error(Dead, 0) end
		if os.clock() - prisonAt > 0.5 then
			prisonAt = os.clock()
			if inPrison() then error(Dead, 0) end
		end
	end
end
local function hrp() local c = char(); return c and c:FindFirstChild("HumanoidRootPart") end
local function car()
	local v = workspace:FindFirstChild("Vehicles")
	return v and v:FindFirstChild(lp.Name)
end
local function seat() local c = car(); return c and c:FindFirstChild("DriveSeat", true) end
-- THE CAR-OUT CALL: nobody knows the game's call that takes the car out, so it is learned: the first time a car named after you appears
-- while you are doing it by hand, the game call made in the 4 s before it is saved (feyzi_farm.json) and repeated whenever the car is gone
-- (after a server hop, after the car was destroyed).
local function findRemoteNamed(name)
	for _, d in ipairs(RS:GetDescendants()) do
		if d.Name == name and (d:IsA("RemoteEvent") or d:IsA("RemoteFunction")) then return d end
	end
end
local function decodeArg(v)
	if type(v) == "table" and type(v.inst) == "string" then
		local cur = game
		for part in v.inst:gmatch("[^%.]+") do
			cur = cur and cur:FindFirstChild(part)
			if not cur then return nil end
		end
		return cur
	end
	return v
end
local function ensureCar(timeout)
	if car() then return true end
	local sp = Farm.SpawnCall
	if not sp then return false end
	local r = findRemoteNamed(sp.remote)
	if not r then flog("car spawn: remote " .. tostring(sp.remote) .. " does not exist (renamed?)"); return false end
	local args = {}
	for i = 1, #sp.args do args[i] = decodeArg(sp.args[i]) end
	flog(("car spawn: calling %s with %d argument(s)"):format(sp.remote, #sp.args))
	selfFire = true
	pcall(function() if r:IsA("RemoteFunction") then r:InvokeServer(table.unpack(args, 1, #sp.args)) else r:FireServer(table.unpack(args, 1, #sp.args)) end end)
	selfFire = false
	local t = os.clock()
	while os.clock() - t < (timeout or 10) do
		if car() and seat() then flog(("car spawn: the car is out after %.1f s"):format(os.clock() - t)); task.wait(1.5); return true end
		task.wait(0.25)
	end
	flog("car spawn: no car after the call")
	return false
end
local spawnConn
local function watchCarSpawn()
	if spawnConn then pcall(function() spawnConn:Disconnect() end); spawnConn = nil end
	local vf = workspace:FindFirstChild("Vehicles")
	if not vf then return end
	spawnConn = vf.ChildAdded:Connect(function(c)
		if c.Name ~= lp.Name or Farm.Running then return end
		local now = os.clock()
		local known = {}
		for _, v in pairs(R) do known[v] = true end
		for i = #recentCalls, 1, -1 do
			local c2 = recentCalls[i]
			if now - c2.t < 4 and not known[c2.remote] then
				Farm.SpawnCall = { remote = c2.remote, args = c2.args }
				flog(("learned the car-out call: %s with %d argument(s)"):format(c2.remote, #c2.args))
				save()
				return
			end
		end
	end)
end
local function seated()
	local h, s = hum(), seat()
	return h and s and h.SeatPart == s
end

-- per-frame holders: the car (while flying / parked) and the character (while working on foot) ---------------------------------
local holdCar, pin -- CFrames, or nil
-- HIDING: the body is only ever shown above ground for the break itself (bomb, punches, keypad). Walking runs `HideWalk` studs under
-- the route; collecting runs `HideLoot` under it (the pickup call is range-checked at 10 st from the real body, so that one stays
-- shallow). If a collecting round yields nothing while hidden, hiding while collecting is switched off for the rest of the run.
local walking, lootHideOff, parkHold, lootSession = false, false, false, false
local throwHideUntil = 0
local hideSuspend = false -- getting into the car happens on the surface
local keypadHide, keypadHideOff = false, false -- typing the safe code from under the floor (falls back to above ground when nothing is granted)
local wasBusy, busyCount0, busyHidden, zeroHidden = false, 0, false, 0
local function hideOffset()
	if hideSuspend then return 0 end
	if Farm.Hide and Farm.HideThrow > 0 and throwHideUntil > os.clock() then return Farm.HideThrow end
	if parkHold then return 60 end -- parked: the body waits out the wanted level far under the map
	if Farm.RealWalk ~= false then return 0 end
	if not Farm.Hide then return 0 end
	if walking then return Farm.HideWalk end
	if (lootSession or Loot.Busy) and not lootHideOff then return Farm.HideLoot end
	if keypadHide then return Farm.HideLoot end
	return 0
end
local sinkCar = false -- the car settles at 40 studs/s after a jump
local carParts, carOf = {}, nil
local noclip, collideWas = false, {}
local conns = {}
local function partsOf(m)
	if carOf == m then return carParts end
	carParts, carOf = {}, m
	for _, d in ipairs(m:GetDescendants()) do if d:IsA("BasePart") then carParts[#carParts + 1] = d end end
	return carParts
end
local ZERO = Vector3.zero
local function startLoops()
	if #conns > 0 then return end
	conns[#conns + 1] = RunService.Heartbeat:Connect(function()
		if holdCar then
			local m = car()
			if m then
				pcall(function() m:PivotTo(holdCar) end)
				for _, p in ipairs(partsOf(m)) do p.AssemblyLinearVelocity = ZERO; p.AssemblyAngularVelocity = ZERO end
			end
		end
		if sinkCar and not holdCar then
			local m = car()
			if m then
				local down = Vector3.new(0, -40, 0)
				for _, p in ipairs(partsOf(m)) do p.AssemblyLinearVelocity = down; p.AssemblyAngularVelocity = ZERO end
			end
		end
		-- FALL NET: an ejection or a rollback at flight height ends in a fall from 800 st (100 hp -> 15 -> dead, twice in the 15:42 log).
		-- While the farm runs and nothing holds the body, the fall speed is capped so the landing cannot hurt.
		if Farm.Running then
			local hh, hm = hrp(), hum()
			if hh and hm and not hm.SeatPart and not pin then
				local v = hh.AssemblyLinearVelocity
				if v.Y < -40 then hh.AssemblyLinearVelocity = Vector3.new(v.X, -28, v.Z) end
			end
		end
		-- watch the collecting rounds: two hidden rounds in a row that took nothing = the pickup does not work from down there
		local busy = Loot.Busy == true
		if busy and not wasBusy then busyCount0, busyHidden = Loot.Count, Farm.Hide and not lootHideOff end
		if wasBusy and not busy and busyHidden then
			if Loot.Count == busyCount0 then
				zeroHidden = zeroHidden + 1
				if zeroHidden >= 2 and not lootHideOff then lootHideOff = true; pcall(flog, "hiding: two collecting rounds under the floor took nothing, collecting above ground from now on") end
			else
				zeroHidden = 0
			end
		end
		wasBusy = busy
		if pin and Farm.RealWalk ~= false and not parkHold then
			-- REAL MODE: nothing is written to the body but its facing; the pin just follows where the physics put it
			local h = hrp()
			if h then
				if Farm.Face and not walking then h.CFrame = CFrame.lookAt(h.Position, h.Position + Farm.Face) end
				pin = CFrame.new(h.Position) * h.CFrame.Rotation
			end
		elseif pin then
			local h = hrp()
			if h then
				local off = hideOffset()
				h.CFrame = off ~= 0 and (pin - Vector3.new(0, off, 0)) or pin
				h.AssemblyLinearVelocity = ZERO
			end
		end
	end)
	conns[#conns + 1] = RunService.Stepped:Connect(function()
		if not noclip then return end
		local c = char()
		if not c then return end
		for _, p in ipairs(c:GetDescendants()) do
			if p:IsA("BasePart") and p.CanCollide then
				if collideWas[p] == nil then collideWas[p] = true end
				p.CanCollide = false
			end
		end
	end)
end
local function stopLoops()
	for _, c in ipairs(conns) do c:Disconnect() end
	conns = {}
	holdCar, pin, noclip, sinkCar, walking, parkHold, keypadHide, lootSession = nil, nil, false, false, false, false, false, false
	for p in pairs(collideWas) do pcall(function() if p.Parent then p.CanCollide = true end end) end
	collideWas = {}
end

-- world helpers ----------------------------------------------------------------------------------------------------------------
local function rayParams()
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local ex = {}
	if char() then ex[#ex + 1] = char() end
	if workspace:FindFirstChild("Vehicles") then ex[#ex + 1] = workspace.Vehicles end
	rp.FilterDescendantsInstances = ex
	return rp
end
-- the surface under a point (searching from `above` studs over it), or the point itself when nothing is loaded there yet
local function ground(p, above)
	local hit = workspace:Raycast(p + Vector3.new(0, above or 40, 0), Vector3.new(0, -((above or 40) + 200), 0), rayParams())
	return hit and hit.Position or p
end
-- a free spot to stand next to `target` (a part): about `dist` studs out, on a floor near its height, with room for a body and a clear
-- line to it. `inside` (the safe / room model) counts as solid for room but not for the line of sight. Returns a FEET position.
local function standNear(target, dist, inside)
	local tp = target.Position
	local me = (pin and pin.Position) or (hrp() and hrp().Position) or tp
	local ex = { target }
	if char() then ex[#ex + 1] = char() end
	if workspace:FindFirstChild("Vehicles") then ex[#ex + 1] = workspace.Vehicles end
	local op = OverlapParams.new()
	op.FilterType = Enum.RaycastFilterType.Exclude
	op.FilterDescendantsInstances = ex
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = ex
	-- spots inside the safe / room box count as a lot further away, so it stands in front of it, not in it
	local boxCF, boxSize
	if inside and inside:IsA("Model") then pcall(function() boxCF, boxSize = inside:GetBoundingBox() end) end
	local function within(p)
		if not boxCF then return false end
		local l = boxCF:PointToObjectSpace(p)
		return math.abs(l.X) < boxSize.X / 2 and math.abs(l.Z) < boxSize.Z / 2 and math.abs(l.Y) < boxSize.Y / 2 + 3
	end
	local best, bs
	for ring = 0, 2 do
		local r = dist + ring * 1.5
		for i = 0, 15 do
			local a = i / 16 * math.pi * 2
			local flat = tp + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
			local hit = workspace:Raycast(flat + Vector3.new(0, 2, 0), Vector3.new(0, -12, 0), rp)
			if hit and math.abs(hit.Position.Y - tp.Y) < 7 then
				local body = hit.Position + Vector3.new(0, 3, 0)
				local free = true
				for _, p in ipairs(workspace:GetPartBoundsInBox(CFrame.new(body), Vector3.new(1.8, 4.2, 1.8), op)) do
					if p.CanCollide and p.Transparency < 1 then free = false; break end
				end
				if free then
					local los = workspace:Raycast(body, tp - body, rp)
					if not los or (inside and los.Instance:IsDescendantOf(inside)) then
						local score = (body - me).Magnitude + ring * 4 + (within(body) and 30 or 0)
						if not bs or score < bs then best, bs = hit.Position, score end
					end
				end
			end
		end
		if best then break end
	end
	if not best then flog(("no free spot next to %s, standing at it"):format(target:GetFullName())) end
	return best or (tp - Vector3.new(0, 3, 0))
end
local function path(...)
	local cur = workspace
	for _, n in ipairs({ ... }) do
		cur = cur and cur:FindFirstChild(n)
	end
	return cur
end
local function waitPath(timeout, ...)
	local t = os.clock()
	while os.clock() - t < timeout do
		local x = path(...)
		if x then return x end
		check()
		task.wait(0.2)
	end
	return nil
end
local function piles(folder)
	local out = {}
	if not folder then return out end
	for _, d in ipairs(folder:GetDescendants()) do
		if d:IsA("BasePart") and (CS:HasTag(d, "Money Collect Interactable") or CS:HasTag(d, "Item Collect Interactable")) then out[#out + 1] = d end
	end
	return out
end
local function anyEnabled(folder)
	for _, p in ipairs(piles(folder)) do if p:GetAttribute("Enabled") == true then return true end end
	return false
end

-- car travel -------------------------------------------------------------------------------------------------------------------
local function levelYaw(cf)
	local look = cf.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-3 then flat = Vector3.new(0, 0, -1) end
	return CFrame.lookAt(Vector3.zero, flat.Unit)
end
-- fly the car (you in it) to `dest` (a point on the ground), the way the measured farm does it
local fly, walk, carBefore
local leaveCar
fly = function(dest, label)
	check()
	local m = car()
	if Farm.Tween or not (m and seated()) then
		-- on foot: the body itself is tweened to the spot (hidden under the map on the way), no car, no seat, nothing to be thrown out of
		if seated() then
			-- really out of the seat first: a body that is still welded to it drags the whole car along when it is moved
			pcall(leaveCar)
			local h, r = hum(), hrp()
			if h and h.SeatPart and r then
				for _, w in ipairs(r:GetChildren()) do if w:IsA("Weld") or w:IsA("WeldConstraint") then pcall(function() w:Destroy() end) end end
				h.Sit = false
				task.wait(0.2)
			end
			r = hrp()
			pin = r and r.CFrame or nil
			flog(("tween: out of the seat = %s"):format(tostring(not (hum() and hum().SeatPart))))
		end
		startLoops()
		local m0 = car()
		carBefore = m0 and m0:GetPivot().Position or nil
		local from = (pin and pin.Position) or (hrp() and hrp().Position) or dest
		say(("%s: tweening %d st"):format(label, math.floor((Vector3.new(dest.X, 0, dest.Z) - Vector3.new(from.X, 0, from.Z)).Magnitude)))
		flog(("tween %s: (%.0f,%.0f,%.0f) -> (%.0f,%.0f,%.0f) at %d st/s"):format(label, from.X, from.Y, from.Z, dest.X, dest.Y, dest.Z, Farm.TweenSpeed))
		walk(dest, nil, Farm.TweenSpeed)
		task.wait(0.5) -- let the server see the new position before anything is asked of it
		local m1 = car()
		if carBefore and m1 then flog(("tween: the car moved %.0f st while you tweened"):format((m1:GetPivot().Position - carBefore).Magnitude)) end
		return
	end
	if dest.Y < -3 then error(("target is under the map (y %.0f), not flying there"):format(dest.Y), 0) end
	startLoops()
	noclip = true
	pin = nil
	local rot = levelYaw(m:GetPivot())
	local from = m:GetPivot().Position
	local flat = Vector3.new(dest.X - from.X, 0, dest.Z - from.Z)
	-- the height is capped: every flight that threw the character out (1855, 1926, 1989, 2200 st) climbed to 1600-1700 st, and the thrown-out
	-- events came while high up (hop 7/7, descent at y 1091 and 491); flights that stayed under ~940 st of climb never lost anybody
	local top = from.Y + math.min(math.max(Farm.Lift, flat.Magnitude * Farm.Climb), Farm.MaxClimb)
	local over = dest + Vector3.new(0, 30, 0)
	O.Path({ from, Vector3.new(from.X, top, from.Z), over, dest }, dest)
	O.Tracer(nil)
	say(("%s: flying %d st"):format(label, math.floor(flat.Magnitude)))
	flog(("fly %s: (%.0f,%.0f,%.0f) -> (%.0f,%.0f,%.0f), climb to %.0f"):format(label, from.X, from.Y, from.Z, dest.X, dest.Y, dest.Z, top))
	-- THE LEASH: every step waits until the character is really beside the seat again before the car moves on. Flights over ~1500 st
	-- (1855, 1926 and 2200 st in the last logs, all thrown out) left the character far behind: seated=true is only the local
	-- state, the body arrives later (up to 3 s) or never, and it then fell from the climb height (65 hp, then the void).
	-- out of the seat while flying: put the car right under wherever the body is and sit again (also from inside the waits, so a body that
	-- was thrown out or rolled back never just hangs / falls until the next step looks at it)
	local function rescueOnce()
		local r, st, h = hrp(), seat(), hum()
		if not (r and st and h) or seated() then return end
		holdCar = CFrame.new(r.Position - Vector3.new(0, 2.5, 0)) * rot
		task.wait(0.05)
		pcall(function() st:Sit(h) end)
		interact(st, "seat", "start")
		task.wait(0.05)
		interact(st, "seat", "stop")
	end
	local function leash(maxwait)
		local t0 = os.clock()
		while os.clock() - t0 < maxwait do
			local r, st = hrp(), seat()
			if r and st and seated() and (r.Position - st.Position).Magnitude < 25 then return true end
			if not seated() then rescueOnce() end
			task.wait(0.05)
		end
		return false
	end
	-- straight up in steps
	local y = from.Y
	while y < top do
		check()
		if not seated() then
			-- shaken out of the seat by a big step: put the car right under the falling character and sit back in, then carry on
			local st, h = seat(), hum()
			for _ = 1, 14 do
				local r = hrp()
				if seated() or not (r and st and h) then break end
				holdCar = CFrame.new(r.Position - Vector3.new(0, 2.5, 0)) * rot
				task.wait(0.05)
				pcall(function() st:Sit(h) end)
				interact(st, "seat", "start")
				task.wait(0.05)
				interact(st, "seat", "stop")
			end
			flog(("climb: thrown out at y %.0f, re-seated: %s"):format(y, tostring(seated())))
			if not seated() then holdCar = nil; error("thrown out of the car during the climb", 0) end
			from = Vector3.new(hrp().Position.X, from.Y, hrp().Position.Z)
		end
		y = math.min(top, y + math.max(Farm.Step, 50))
		holdCar = CFrame.new(Vector3.new(from.X, y, from.Z)) * rot
		task.wait(0.1)
		if not leash(1.5) and seated() then leash(3) end
	end
	-- sideways at the top, then DOWN IN STEPS: the single diagonal jump from hundreds of studs up to 30 over the spot is what shook the
	-- character out of the seat on the park flights (log 14:16: seated right after the jump, 4 s later 98 st away, 67 hp of fall damage and
	-- dead; the same thing at 14:07 and three times before). Vertical steps are what the climb does and it never lost anybody.
	-- the sideways leg in hops of at most 350 st (a 1855 st teleport in one frame threw you out of the seat on the first frame, 3 times)
	do
		local cx, cz = from.X, from.Z
		local dx, dz = over.X - cx, over.Z - cz
		local n = math.max(1, math.ceil(math.sqrt(dx * dx + dz * dz) / 250))
		for i = 1, n do
			check()
			if not seated() then
				local st, h = seat(), hum()
				for _ = 1, 14 do
					local r = hrp()
					if seated() or not (r and st and h) then break end
					holdCar = CFrame.new(r.Position - Vector3.new(0, 2.5, 0)) * rot
					task.wait(0.05)
					pcall(function() st:Sit(h) end)
					interact(st, "seat", "start")
					task.wait(0.05)
					interact(st, "seat", "stop")
				end
				flog(("hop %d/%d: thrown out, re-seated: %s"):format(i, n, tostring(seated())))
				if not seated() then holdCar = nil; error("thrown out of the car during the flight", 0) end
			end
			holdCar = CFrame.new(Vector3.new(cx + dx * i / n, top, cz + dz * i / n)) * rot
			task.wait(0.3) -- ~800 st/s on average: the long flights that were thrown out / rolled back ran at 2500
			if not leash(1.5) and seated() then
				local okL = leash(3)
				if not okL then flog(("hop %d/%d: the character is not following (%.0f st behind)"):format(i, n, (function() local r, st = hrp(), seat(); return (r and st) and (r.Position - st.Position).Magnitude or -1 end)())) end
			end
		end
	end
	do
		local yy = top
		while yy > over.Y + 1 do
			check()
			if not seated() then
				local st, h = seat(), hum()
				for _ = 1, 14 do
					local r = hrp()
					if seated() or not (r and st and h) then break end
					holdCar = CFrame.new(r.Position - Vector3.new(0, 2.5, 0)) * rot
					task.wait(0.05)
					pcall(function() st:Sit(h) end)
					interact(st, "seat", "start")
					task.wait(0.05)
					interact(st, "seat", "stop")
				end
				flog(("descent: thrown out at y %.0f, re-seated: %s"):format(yy, tostring(seated())))
				if not seated() then holdCar = nil; error("thrown out of the car during the descent", 0) end
			end
			yy = math.max(over.Y, yy - math.max(Farm.Step, 50))
			holdCar = CFrame.new(Vector3.new(over.X, yy, over.Z)) * rot
			task.wait(0.1)
			if not leash(1.5) and seated() then leash(3) end
		end
	end
	holdCar = CFrame.new(over) * rot
	task.wait(0.1)
	do
		local r0, h0 = hrp(), hum()
		flog(("fly %s: after the jump seated=%s hp=%s state=%s, %.0f st from the car"):format(label, tostring(seated()), h0 and ("%.0f"):format(h0.Health) or "?",
			h0 and tostring(h0:GetState()) or "?", r0 and (r0.Position - m:GetPivot().Position).Magnitude or -1))
	end
	do
		-- far destinations are not streamed in yet: sinking onto "nothing" dropped the car to y -1600 (the character followed and died). Hover
		-- over the spot until the ground under it exists.
		local tw, hit = os.clock(), nil
		while os.clock() - tw < 5 do
			check()
			hit = workspace:Raycast(dest + Vector3.new(0, 40, 0), Vector3.new(0, -120, 0), rayParams())
			if hit then break end
			task.wait(0.1)
		end
		if not hit then
			flog(("fly %s: no ground loaded under (%.0f,%.0f,%.0f) after 5 s, not sinking into the void"):format(label, dest.X, dest.Y, dest.Z))
			holdCar = nil
			error("the destination is not loaded (no ground under it)", 0)
		end
	end
	-- sink onto it at 40 studs/s
	holdCar = nil
	sinkCar = true
	local t = os.clock()
	while os.clock() - t < 3 do
		check()
		local py = m:GetPivot().Position.Y
		if py - dest.Y < 4 then break end
		task.wait()
	end
	sinkCar = false
	for _, p in ipairs(partsOf(m)) do p.AssemblyLinearVelocity = ZERO; p.AssemblyAngularVelocity = ZERO end
	task.wait(0.2)
	O.Clear()
	do
		-- the car jumps hundreds of studs in one frame and the character follows over the network: on a slow second it is still on its way
		-- (243 st behind in the last park flight). Give it up to 3 s to arrive and sit before anything is "rescued"
		local waited = 0
		while not seated() and waited < 3 do rescueOnce(); task.wait(0.1); waited = waited + 0.1 end
		if waited > 0 then flog(("character caught up after %.1f s: seated=%s"):format(waited, tostring(seated()))) end
		local r = hrp()
		local sp = seat()
		local gap = (r and sp) and (r.Position - sp.Position).Magnitude or -1
		flog(("landed: seated=%s, %.0f st between you and the seat"):format(tostring(seated()), gap))
		-- shaken out of the seat on touchdown but right beside the car (club, 7 st): sit straight back in instead of failing the job
		if not seated() and gap >= 0 and gap < 300 then
			local st, h = seat(), hum()
			for n = 1, 8 do
				if seated() or not (st and h) then break end
				local r2 = hrp()
				-- a character that slid off (68 st away in the last run): put the car right under it, then sit
				if gap >= 12 and r2 then holdCar = CFrame.new(r2.Position - Vector3.new(0, 2.5, 0)) * rot end
				task.wait(0.1)
				pcall(function() st:Sit(h) end)
				interact(st, "seat", "start")
				task.wait(0.15)
				interact(st, "seat", "stop")
				task.wait(0.2)
			end
			holdCar = nil
			if seated() then for _, p in ipairs(partsOf(m)) do p.AssemblyLinearVelocity = ZERO; p.AssemblyAngularVelocity = ZERO end end
			flog(("re-seated after the landing: %s"):format(tostring(seated())))
		end
		if not seated() then error(("not in the car after the flight (%.0f st from the seat)"):format(gap), 0) end
		-- the rescue puts the car under the CHARACTER, which can still be high in the air or 100 st from where the flight was meant to
		-- end (park flight: 103 st off, then "stand up" over the street from that height = 55 hp of fall damage and a death). Bring the
		-- car to the real landing spot and set it down before anything gets out of it.
		local pv = m:GetPivot().Position
		local off = Vector3.new(pv.X - dest.X, 0, pv.Z - dest.Z).Magnitude
		if off > 15 or pv.Y - dest.Y > 8 then
			flog(("landed %.0f st off / %.0f st high: setting the car down on the spot"):format(off, pv.Y - dest.Y))
			holdCar = CFrame.new(dest + Vector3.new(0, 3, 0)) * rot
			task.wait(0.5)
			holdCar = nil
			sinkCar = true
			local t2 = os.clock()
			while os.clock() - t2 < 3 do
				check()
				if m:GetPivot().Position.Y - dest.Y < 4 then break end
				task.wait()
			end
			sinkCar = false
			for _, p in ipairs(partsOf(m)) do p.AssemblyLinearVelocity = ZERO; p.AssemblyAngularVelocity = ZERO end
			task.wait(0.4)
		end
	end
end

-- on foot ----------------------------------------------------------------------------------------------------------------------
leaveCar = function()
	local h = hum()
	if not h then error("no character", 0) end
	if not h.SeatPart then return end
	h.Sit = false
	h.Jump = true
	local t = os.clock()
	while h.SeatPart and os.clock() - t < 2 do task.wait(0.05) end
	for _ = 1, 4 do
		if not h.SeatPart then break end
		check()
		h.Sit = false
		pcall(function() h:ChangeState(Enum.HumanoidStateType.Jumping) end)
		h.Jump = true
		local t2 = os.clock()
		while h.SeatPart and os.clock() - t2 < 1 do task.wait(0.05) end
	end
	if h.SeatPart then error("could not get out of the car", 0) end
	local r = hrp()
	pin = r and r.CFrame or nil
end
-- slide to `to` (feet position) in a straight line through walls, then stay pinned there
local function restoreCollide()
	noclip = false
	for p in pairs(collideWas) do pcall(function() if p.Parent then p.CanCollide = true end end) end
	collideWas = {}
end
Farm.WalkOld = function(to, label, speed, solid)
	check()
	startLoops()
	if solid then restoreCollide() else noclip = true end
	local r = hrp()
	if not r then error("no character", 0) end
	local goal = to + Vector3.new(0, 3, 0)
	local from = pin and pin.Position or r.Position
	local dist = (goal - from).Magnitude
	O.Tracer(goal)
	if label then say(label) end
	if dist > 150 then flog(("long walk: %.0f st from (%.0f,%.0f,%.0f) to (%.0f,%.0f,%.0f)"):format(dist, from.X, from.Y, from.Z, goal.X, goal.Y, goal.Z)) end
	local t0, dur = os.clock(), dist / math.max(speed or Farm.FootSpeed, 1)
	walking = true
	local face = Vector3.new(goal.X - from.X, 0, goal.Z - from.Z)
	local rot = face.Magnitude > 0.1 and CFrame.lookAt(Vector3.zero, face.Unit) or (pin and pin.Rotation or CFrame.identity)
	while true do
		check()
		local a = dur > 0 and math.min((os.clock() - t0) / dur, 1) or 1
		pin = CFrame.new(from:Lerp(goal, a)) * rot
		if Farm.Sahur then Sahur.Move(from:Lerp(goal, a) - Vector3.new(0, 3, 0), face) end
		if a >= 1 then break end
		task.wait()
	end
	walking = false
	if Farm.Sahur then Sahur.Hide(0.8) end
	O.Tracer(nil)
end
-- REAL WALK (v1.10). The measured farm's body moves with real velocity (20-24 st/s, state Running) and is never written to; mine was
-- teleported at 60 st/s with the velocity zeroed every frame and the server then kept the body at the spawn point (club, 16:22: the bomb
-- left from 2968 st away). The body now walks by the humanoid with its parts non-colliding (walls ignored, the floor sensor still holds it up).
walk = function(to, label, speed, solid)
	if Farm.RealWalk == false then return Farm.WalkOld(to, label, speed, solid) end
	check()
	startLoops()
	local r, h = hrp(), hum()
	if not (r and h) then error("no character", 0) end
	local goal = to + Vector3.new(0, 3, 0)
	if label then say(label) end
	O.Tracer(goal)
	Farm.Face = nil
	noclip = true
	pin = pin or r.CFrame
	walking = true
	local ws0 = h.WalkSpeed
	local sp = (speed and speed >= 70) and 26 or Farm.RealSpeed
	h.WalkSpeed = sp
	local dist0 = (goal - r.Position).Magnitude
	if dist0 > 150 then flog(("long walk: %.0f st from (%.0f,%.0f,%.0f) to (%.0f,%.0f,%.0f)"):format(dist0, r.Position.X, r.Position.Y, r.Position.Z, goal.X, goal.Y, goal.Z)) end
	local t0, lastP, lastT, arrived = os.clock(), r.Position, os.clock(), false
	local limit = dist0 / sp * 1.8 + 4
	local ok, err = pcall(function()
		while true do
			check()
			r = hrp()
			if not r then error("no character", 0) end
			local flat = Vector3.new(goal.X - r.Position.X, 0, goal.Z - r.Position.Z)
			if flat.Magnitude < 2 and math.abs(goal.Y - r.Position.Y) < 7 then arrived = true; return end
			if os.clock() - t0 > limit then return end
			h:MoveTo(goal)
			if os.clock() - lastT > 1 then
				if (r.Position - lastP).Magnitude < 2 then h.Jump = true end
				lastP, lastT = r.Position, os.clock()
			end
			task.wait(0.1)
		end
	end)
	pcall(function() h.WalkSpeed = ws0; h:Move(Vector3.zero) end)
	walking = false
	if solid then restoreCollide() end
	O.Tracer(nil)
	if not ok then error(err, 0) end
	if not arrived then
		local rr = hrp()
		local left = rr and (goal - rr.Position).Magnitude or 0
		flog(("walk: stopped %.0f st short of the step (%s)"):format(left, tostring(label)))
		if rr and left < 30 then
			pcall(function() rr.CFrame = CFrame.new(goal) * rr.CFrame.Rotation end)
		elseif rr then
			-- far off the route (stuck on something): finish this step the old way so the run goes on
			pcall(Farm.WalkOld, to, nil, 40, solid)
		end
	end
end
-- follow a recorded route (root-part positions). A step can carry an action done on arrival:
--   { pos, sit = seatPath }  -> interact with that seat (start, then cancel), as the recorded farm does on the way
-- put the body back on solid ground: the routes run with noclip, which leaves the humanoid in Freefall at the throw spot; the
-- clean recorded runs threw standing (state Running, v=0), mine threw falling and the bomb never reached the door
local function standSolid()
	restoreCollide()
	local h = hum()
	local t = os.clock()
	while h and os.clock() - t < 1 do
		local st = h:GetState()
		if st == Enum.HumanoidStateType.Running or st == Enum.HumanoidStateType.Landed or st == Enum.HumanoidStateType.RunningNoPhysics then break end
		check(); task.wait(0.05)
	end
	flog(("standing: state %s after %.2f s"):format(h and tostring(h:GetState()) or "?", os.clock() - t))
end
-- 12 s of eyes on the blast: every Explosion (position, radius, distance to you), the bomb object under Objects.Throwables, your hp
local function traceBlast(label)
	local cs = {}
	local function done() for _, c in ipairs(cs) do pcall(function() c:Disconnect() end) end end
	local function me() local r = hrp(); return r and r.Position or nil end
	local function seen(d)
		if d:IsA("Explosion") then
			local m = me()
			flog(("%s: EXPLOSION at (%.1f,%.1f,%.1f) radius %.0f, %.1f st from you, hp %s"):format(label, d.Position.X, d.Position.Y, d.Position.Z, d.BlastRadius, m and (m - d.Position).Magnitude or -1, tostring(hum() and hum().Health)))
		end
	end
	cs[#cs + 1] = workspace.DescendantAdded:Connect(seen)
	local th = path("Objects", "Throwables")
	if th then
		cs[#cs + 1] = th.ChildAdded:Connect(function(c)
			local ok, cf = pcall(function() return c:IsA("Model") and c:GetPivot() or c.CFrame end)
			local m = me()
			flog(("%s: throwable '%s' appeared at %s, %.1f st from you"):format(label, c.Name, ok and cf and ("(%.1f,%.1f,%.1f)"):format(cf.X, cf.Y, cf.Z) or "?", (ok and cf and m) and (m - cf.Position).Magnitude or -1))
		end)
	end
	local h0 = hum()
	if h0 then
		local last = h0.Health
		cs[#cs + 1] = h0.HealthChanged:Connect(function(hp)
			if hp < last - 0.5 then local m = me(); flog(("%s: hp %.0f -> %.0f at %s"):format(label, last, hp, m and ("(%.0f,%.0f,%.0f)"):format(m.X, m.Y, m.Z) or "?")) end
			last = hp
		end)
	end
	task.delay(12, done)
end
local function seatAt(pathList)
	local s = path(table.unpack(pathList))
	if not s then flog("seat not loaded: " .. table.concat(pathList, ".")); return end
	interact(s, "chair", "start")
	task.wait(0.15)
	interact(s, "chair", "cancel")
	local h = hum()
	if h and h.SeatPart then h.Sit = false; h.Jump = true; task.wait(0.2) end
end
-- speed / solid: the other script's recorded routes are followed at ~75 st/s with the body solid (state Running, no noclip), and
-- only the first step is announced (59 log lines per route otherwise)
local function route(steps, label, speed, solid)
	for i, st in ipairs(steps) do
		check()
		walk(st[1] - Vector3.new(0, 3, 0), label and (i == 1 or not speed) and (("%s (%d/%d)"):format(label, i, #steps)) or nil, speed, solid)
		if st.sit then seatAt(st.sit) end
	end
end
local function enterCarInner()
	check()
	if Farm.Tween then return end -- on foot: no car needed
	local s = seat()
	if not s and ensureCar(12) then s = seat() end
	if not s then error("your car is gone", 0) end
	do
		-- the seat can be hundreds of studs away or under the map (it fell to y -1600 once): walking there dragged the character through
		-- the void and killed it. Bring the car to the character instead.
		local r0 = hrp()
		local m0 = car()
		if r0 and m0 and ((s.Position - r0.Position).Magnitude > 120 or s.Position.Y < -40) then
			local gp = ground(r0.Position + Vector3.new(0, 5, 0), 30)
			flog(("enter car: the seat is %.0f st away (y %.0f): bringing the car to you"):format((s.Position - r0.Position).Magnitude, s.Position.Y))
			startLoops()
			pin = nil
			holdCar = CFrame.new(gp + Vector3.new(6, 4, 0)) * levelYaw(m0:GetPivot())
			task.wait(0.4)
			holdCar = nil
			for _, pt in ipairs(partsOf(m0)) do pt.AssemblyLinearVelocity = ZERO; pt.AssemblyAngularVelocity = ZERO end
			task.wait(0.3)
			s = seat() or s
		end
	end
	-- stand beside the driver's door like before (that way worked every time), then the server-side seat call (start, stop) first,
	-- the recorded stop + cancel + Humanoid.Sit second, and Seat:Sit last
	local side = s.Position + s.CFrame.RightVector * -4
	walk(side, "back to the car")
	local h = hum()
	for attempt = 1, 4 do
		check()
		if attempt % 2 == 1 then
			interact(s, "seat", "start")
			task.wait(0.25)
			interact(s, "seat", "stop")
		else
			interact(s, "seat", "stop")
			interact(s, "seat", "cancel")
			if h then h.Sit = true end
		end
		local t = os.clock()
		while not seated() and os.clock() - t < 1.5 do task.wait(0.05) end
		if seated() then break end
		pcall(function() s:Sit(h) end)
		task.wait(0.4)
		if seated() then break end
		flog(("enter car: attempt %d failed (seat at %.0f,%.0f,%.0f, me %s)"):format(attempt, s.Position.X, s.Position.Y, s.Position.Z, tostring(hrp() and hrp().Position)))
		walk(side + Vector3.new(0, 0, attempt % 2 == 0 and 1 or -1))
	end
	if not seated() then
		-- last resort (worked for the landing rescue): put the car right under the character and sit
		local m, st = car(), seat()
		if m and st and h then
			startLoops()
			local rot = levelYaw(m:GetPivot())
			for n = 1, 8 do
				local r = hrp()
				if seated() or not r then break end
				holdCar = CFrame.new(r.Position - Vector3.new(0, 2.5, 0)) * rot
				task.wait(0.15)
				pcall(function() st:Sit(h) end)
				interact(st, "seat", "start")
				task.wait(0.15)
				interact(st, "seat", "stop")
				task.wait(0.15)
			end
			holdCar = nil
			if seated() then
				for _, pt in ipairs(partsOf(m)) do pt.AssemblyLinearVelocity = ZERO; pt.AssemblyAngularVelocity = ZERO end
			end
			flog(("enter car: car brought to you, seated=%s"):format(tostring(seated())))
		end
	end
	pin = nil
	if not seated() then error("could not get back in the car (sit in it and press Start again)", 0) end
	noclip = false
end
local function enterCar()
	hideSuspend = true
	local ok, err = pcall(enterCarInner)
	hideSuspend = false
	if not ok then error(err, 0) end
end

-- robbing ----------------------------------------------------------------------------------------------------------------------
local function waitLoot(folder, timeout)
	local t = os.clock()
	while os.clock() - t < timeout do
		check()
		if anyEnabled(folder) then return true end
		task.wait(0.2)
	end
	return false
end
-- collect every enabled pile of `folder`: stand at the nearest one, quick-loot everything in reach, repeat
-- pick up from where you stand (no walking to piles): rounds of the quick loot until nothing is left in reach or the time is up
-- a collecting session keeps the body down for its whole length (not just while a pickup round runs), then comes up again
local function lootSessionOf(fn)
	return function(...)
		lootSession = true
		local r = table.pack(pcall(fn, ...))
		lootSession = false
		if not r[1] then error(r[2], 0) end
		return table.unpack(r, 2, r.n)
	end
end
local lootHere
lootHere = lootSessionOf(function(folder, label, secs, wide)
	-- wide (the bank): like the other script, start EVERY pile of the room at once, one round per call; only piles within 10 st can finish
	if wide then Loot.Reach, Loot.MaxRounds = 60, 1 end
	local t = os.clock()
	local c0 = Loot.Count
	local ok, err = pcall(function()
		while os.clock() - t < secs do
			check()
			if not anyEnabled(folder) then return end
			say(label .. ": looting from here")
			local c1 = Loot.Count
			local ran = Loot.Run(true)
			if ran then
				task.wait(0.1)
				while Loot.Busy do check(); task.wait(0.1) end
				-- a whole round held for ~5 s and the server took nothing: what is in reach cannot be taken from here (door 2 held 7 piles for
				-- 40 s that way), so do not keep holding
				if Loot.Count == c1 then return end
			else
				task.wait(0.4)
			end
		end
	end)
	Loot.Reach, Loot.MaxRounds = nil, nil
	if not ok then error(err, 0) end
	return Loot.Count - c0
end)
local lootAll
lootAll = lootSessionOf(function(folder, label)
	local t, tries = os.clock(), 0
	while os.clock() - t < 45 and tries < 14 do
		check()
		local r = hrp()
		local base = pin and pin.Position or (r and r.Position)
		if not base then error("no character", 0) end
		local best, bd
		for _, p in ipairs(piles(folder)) do
			if p:GetAttribute("Enabled") == true then
				local d = (p.Position - base).Magnitude
				if not bd or d < bd then best, bd = p, d end
			end
		end
		if not best then return true end
		tries = tries + 1
		if bd > 8.5 then walk(standNear(best, 4, folder), label .. ": to the loot") end
		say(label .. ": looting")
		local ok = Loot.Run(true)
		if ok then
			task.wait(0.1)
			while Loot.Busy do check(); task.wait(0.1) end
		else
			task.wait(0.4)
		end
	end
	return not anyEnabled(folder)
end)

local function bombTools()
	local out = {}
	for _, holder in ipairs({ lp:FindFirstChild("Backpack"), char() }) do
		if holder then
			for _, t in ipairs(holder:GetChildren()) do
				if t:IsA("Tool") and t.Name:lower():find("bomb") then out[#out + 1] = t end
			end
		end
	end
	return out
end
-- bombs in the inventory. The game keeps its player data in one heap table (money / globalTransferCooldown, the same one the info bar
-- reads); look in it for a "Bomb" key with a number, or an item entry named Bomb with a count. Each top-level branch is counted on its
-- own and the biggest wins, so a hotbar that mirrors the inventory is not counted twice.
local function bombsIn(t, depth, seen, want)
	want = want or "bomb"
	if depth > 5 or seen[t] then return 0 end
	seen[t] = true
	local n = 0
	for k, v in pairs(t) do
		if type(k) == "string" and k:lower() == want and type(v) == "number" then
			n = n + v
		elseif type(v) == "table" then
			local nm = rawget(v, "name") or rawget(v, "id") or rawget(v, "item") or rawget(v, "itemName")
			if type(nm) == "string" and nm:lower() == want then
				n = n + (tonumber(rawget(v, "count") or rawget(v, "amount") or rawget(v, "quantity") or rawget(v, "stack")) or 1)
			else
				n = n + bombsIn(v, depth + 1, seen, want)
			end
		end
	end
	return n
end
local ownData
-- live copies of what the server pushes ("money", n) / ("inventory", t) on its data remote; the tables found in memory can be
-- stale copies (money read the same in two runs while bombs were bought in between), so these win once they arrive
local live = {}
local function playerData()
	local d = Util.Money and Util.Money.data
	if d and type(rawget(d, "money")) == "number" then return d end
	if ownData and type(rawget(ownData, "money")) == "number" then return ownData end
	return nil
end
-- the info bar finds the data table only while it runs; the farm looks once itself at start
local function findData()
	if playerData() or type(getgc) ~= "function" then return end
	pcall(function()
		local heap = getgc(true)
		for i, t in ipairs(heap) do
			if type(t) == "table" and type(rawget(t, "money")) == "number" and rawget(t, "globalTransferCooldown") ~= nil then ownData = t; break end
			if i % 5000 == 0 then task.wait() end
		end
	end)
	flog("player data " .. (playerData() and "found" or "NOT found"))
end
local function money()
	if type(live.money) == "number" then return live.money end
	local d = playerData()
	return d and rawget(d, "money") or nil
end
-- gold bars you carry (inventory entry { name = "Gold", count = n }); they sell at a dealer for 1200 each
-- bombs you really carry: inventory entries named "Bomb" (no count field = 1), or bomb tools. The old version also counted
-- any number stored under a "bomb" key anywhere in the data (stats, shop info) and read 4-5 bombs that did not exist.
local function invOf()
	if type(live.inventory) == "table" then return live.inventory end
	local d = playerData()
	local inv = d and rawget(d, "inventory")
	if type(inv) == "table" then return inv end
	local ok, pd = pcall(function() return require(lp.PlayerScripts.Code.producer).producer:getState().playerData end)
	if ok and type(pd) == "table" and type(pd.inventory) == "table" then return pd.inventory end
	return nil
end
local function countItem(want)
	local inv = invOf()
	local n = 0
	if inv then
		for _, list in pairs(inv) do
			if type(list) == "table" then
				for _, e in pairs(list) do
					if type(e) == "table" and type(rawget(e, "name")) == "string" and rawget(e, "name"):lower() == want then
						n = n + (tonumber(rawget(e, "count")) or 1)
					end
				end
			end
		end
	end
	return n, inv ~= nil
end
local function goldCount() return (countItem("gold")) end
local function bombCount()
	local n = countItem("bomb")
	local tools = 0
	for _, t in ipairs(bombTools()) do
		local c = t:GetAttribute("Amount") or t:GetAttribute("Quantity") or t:GetAttribute("Count") or 1
		tools = tools + (tonumber(c) or 1)
	end
	return math.max(n, tools)
end
-- the game's inventory controller: the table in memory that has an equipTool function
local invCtrl
local invAll = {}
local function vim_tostr(t) local o = {} for i, v in ipairs(t) do o[#o + 1] = tostring(v) end return o end
findInv = function()
	if invCtrl then return invCtrl end
	if type(getgc) ~= "function" then return nil end
	pcall(function()
		local gc = getgc(true)
		local best, bestScore
		invAll = {}
		for i = 1, #gc do
			local t = gc[i]
			if type(t) == "table" then
				local ok, f = pcall(function() return t.equipTool end)
				if ok and type(f) == "function" then
					-- the class table holds only functions; the live object also holds data (bindables, state): prefer that
					local score = 0
					for k, v in pairs(t) do if type(v) ~= "function" then score = score + 1 end end
					invAll[#invAll + 1] = t
					if not bestScore or score > bestScore then best, bestScore = t, score end
				end
			end
			if i % 5000 == 0 then task.wait() end
		end
		invCtrl = best
		if best then
			local fns, data = {}, {}
			for k, v in pairs(best) do if type(v) == "function" then fns[#fns + 1] = tostring(k) else data[#data + 1] = tostring(k) end end
			flog(("inventory controller: %d table(s) found, using one with %d data field(s): %s | functions: %s"):format(#invAll, #data, table.concat(data, ","), table.concat(fns, ",")))
			if debug and debug.getconstants and type(best.detonateBombs) == "function" then
				pcall(function() flog("detonateBombs constants: " .. table.concat(vim_tostr(debug.getconstants(best.detonateBombs)), ", ")) end)
			end
		else
			flog("inventory controller NOT found")
		end
	end)
	return invCtrl
end
local function heldBomb()
	local c = char()
	if not c then return nil end
	for _, t in ipairs(c:GetChildren()) do
		if t:IsA("Tool") and t.Name:lower():find("bomb") then return t end
	end
	return nil
end
local function waitHeld(secs)
	local t = os.clock()
	while os.clock() - t < secs do
		local tool = heldBomb()
		if tool then return tool end
		task.wait(0.05)
	end
	return nil
end
-- the last things the server pushed at us (not the per-second spam), logged when a bomb throw is rejected: the server's own answer
local recentIn = {}
local IN_SPAM = { ["89da40d8"] = true, ["bc6b0067"] = true, ["c61b57d9"] = true, ["60216f7b"] = true }
local function noteIncoming(name, a, b, c)
	local id = name:sub(1, 8)
	if IN_SPAM[id] then return end
	local function sh(v) local t = tostring(v); return #t > 40 and t:sub(1, 40) or t end
	recentIn[#recentIn + 1] = { at = os.clock(), text = ("%s(%s,%s,%s)"):format(id, sh(a), sh(b), sh(c)) }
	if #recentIn > 40 then table.remove(recentIn, 1) end
end
local function incomingSince(t0)
	local out = {}
	for _, e in ipairs(recentIn) do if e.at >= t0 then out[#out + 1] = e.text end end
	return #out > 0 and table.concat(out, " ", 1, math.min(#out, 8)) or "nothing"
end
-- what the game thinks you carry, for the log when equipping fails
local function bombReport()
	local _, readable = countItem("bomb")
	local parts = { ("count=%d team=%s inventory=%s"):format(bombCount(), tostring(lp.Team), readable and "read" or "NOT readable") }
	pcall(function()
		local d = playerData()
		local inv = d and rawget(d, "inventory")
		if type(inv) == "table" then
			for cat, list in pairs(inv) do
				if type(list) == "table" then
					for _, e in pairs(list) do
						if type(e) == "table" and type(rawget(e, "name")) == "string" and rawget(e, "name"):lower():find("bomb") then
							parts[#parts + 1] = ("%s:%s x%s"):format(tostring(cat), rawget(e, "name"), tostring(rawget(e, "count") or "1?"))
						end
					end
				end
			end
		end
	end)
	local tools = {}
	for _, holder in ipairs({ lp:FindFirstChild("Backpack"), char() }) do
		if holder then for _, t in ipairs(holder:GetChildren()) do if t:IsA("Tool") then tools[#tools + 1] = holder.Name .. "/" .. t.Name end end end
	end
	parts[#parts + 1] = "tools: " .. (#tools > 0 and table.concat(tools, ", ") or "none")
	return table.concat(parts, " | ")
end
-- the recorded farm fires the equip remote with ("Bomb") and the tool is in the hand 0.03 s later; that goes first now,
-- the other ways only when it did nothing
local function holdBomb()
	local h = hum()
	local tool = heldBomb()
	if tool then return tool end
	pcall(function() h:UnequipTools() end)
	local list = bombTools()
	if list[1] then
		pcall(function() h:EquipTool(list[1]) end)
		tool = waitHeld(0.5)
		if tool then return tool end
	end
	if remote("equip") then
		for attempt = 1, 2 do
			fire("equip", "Bomb")
			tool = waitHeld(1.2)
			if tool then return tool end
			flog(("equip remote: no bomb in hand (attempt %d)"):format(attempt))
		end
	end
	local ctrl = findInv()
	if ctrl then
		pcall(ctrl.equipTool, ctrl, "Bomb")
		tool = waitHeld(0.8)
		if tool then flog("bomb equipped through the inventory controller"); return tool end
	end
	local keys = { "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" }
	local vim = game:GetService("VirtualInputManager")
	for _, k in ipairs(keys) do
		check()
		pcall(function()
			vim:SendKeyEvent(true, Enum.KeyCode[k], false, game)
			task.wait(0.03)
			vim:SendKeyEvent(false, Enum.KeyCode[k], false, game)
		end)
		tool = waitHeld(0.3)
		if tool then flog("bomb equipped with hotbar key " .. k); return tool end
	end
	pcall(function() h:UnequipTools() end)
	flog("no bomb in hand: " .. bombReport())
	return nil
end
-- the throw only counts when the server answers it: the bomb leaves your inventory (a push arrives ~20 ms later in the recording).
-- No answer = rejected, so it is logged with the tool's state and thrown again (re-equipped, longer wait after equipping:
-- the recorded throw came 0.9 s after the tool was in the hand).
-- how far from `at` is the nearest part of a charge of yours lying in Objects.Throwables (nil: none seen). The bomb leaves from where the SERVER has
-- the body, so a charge 50+ st from the target means the server did not have you at the safe (16:19: it went off at the car roof, 71 st away, and
-- took 84 hp off the body it thought was standing there).
local function chargeDist(at)
	local th = path("Objects", "Throwables")
	if not th then return nil end
	local best, where
	for _, d in ipairs(th:GetDescendants()) do
		if d:IsA("BasePart") and d:GetFullName():find(lp.Name, 1, true) then
			local dd = (d.Position - at).Magnitude
			if not best or dd < best then best, where = dd, d.Position end
		end
	end
	return best, where
end
-- a REAL walk of a few studs with the pin released: the humanoid moves by its own physics (state Running, a real velocity), which the pinned
-- body never does. Used before a retry when the server refused a throw with nothing on screen (the club, 16:22: two silent refusals, the
-- third throw left from the spawn point 2968 st away).
function Farm.Wiggle()
	local h, r = hum(), hrp()
	if not (h and r and pin) then return end
	local base = pin
	local a = base.Position
	pin = nil
	restoreCollide()
	for _, off in ipairs({ -5, 5, 0 }) do
		local goal = a + base.RightVector * off
		pcall(function() h:MoveTo(goal) end)
		local t = os.clock()
		while os.clock() - t < 1.2 and (Vector3.new(r.Position.X, 0, r.Position.Z) - Vector3.new(goal.X, 0, goal.Z)).Magnitude > 1.2 do check(); task.wait(0.05) end
	end
	local rp = hrp()
	pin = CFrame.new(rp and rp.Position or a) * base.Rotation
	task.wait(0.4)
end
local function throwBomb(at, label)
	for attempt = 1, 5 do
		check()
		local mismatch = false
		throwHideUntil = attempt == 1 and os.clock() + 8 or 0 -- (only used when Farm.HideThrow > 0)
		-- came up from under the floor: the server has to see the body up here before it launches anything from it (the throws that worked after
		-- a hidden walk all had >= 1.5 s up; the ones with less went off at the car, 50+ st from the safe)
		if Farm.Hide and attempt == 1 then task.wait(1.0) end
		-- the club throws were refused 10 and 22 s after the bomb was bought and taken 41 s after it; the bank's, 47 s after, always went
		-- through. Until that is explained, nothing is thrown within 40 s of the purchase.
		if attempt == 1 and Farm.BoughtAt and os.clock() - Farm.BoughtAt < 40 then
			local need = 40 - (os.clock() - Farm.BoughtAt)
			flog(("%s: the bomb was bought %.0f s ago: waiting %.0f s before the first throw"):format(label, os.clock() - Farm.BoughtAt, need))
			say(("%s: waiting %.0f s for the bomb to be throwable"):format(label, need))
			local w = os.clock()
			while os.clock() - w < need do check(); task.wait(0.2) end
		end
		local tool = holdBomb()
		if not tool then error("could not get a bomb into your hand (send me the log)", 0) end
		-- face the target first: the body keeps looking along the last walked route step otherwise, and the bomb leaves the hand
		-- in the look direction (the recorded throw was made looking at the door)
		if pin then
			local pp = pin.Position
			local dirv = Vector3.new(at.X - pp.X, 0, at.Z - pp.Z)
			pin = CFrame.lookAt(pp, pp + (dirv.Magnitude > 3 and dirv.Unit or Vector3.new(0, 0, -1))) -- both recorded throws face -Z
			Farm.Face = pin.LookVector
		end
		standSolid()
		if attempt >= 2 then pcall(Farm.Wiggle) end
		task.wait(0.5 + attempt * 0.4)
		do
			-- the body and the pinned spot must agree before the throw: the club log read the body 520 st from the target (the bomb is
			-- thrown from where the SERVER has you) while the pin said 7 st
			local rr = hrp()
			if rr and pin then
				local off = (rr.Position - pin.Position).Magnitude
				if off > 6 then
					flog(("%s: body is %.0f st from the pinned spot before the throw, moving it back"):format(label, off))
					pcall(function() rr.CFrame = pin end)
					task.wait(0.6)
				end
			end
		end
		local c = char()
		local r = hrp()
		local c0 = bombCount()
		say(label .. ": throwing the bomb")
		-- the recorded throw is preceded by the aim-up: ~8 pitch values on the aim remote from -0.11 to -0.875 (about 0.65 s), the
		-- click comes ~0.2 s after the last one; the server never saw any of that from the earlier throws
		if remote("aim") then
			for _, v in ipairs({ -0.110, -0.492, -0.692, -0.784, -0.832, -0.855, -0.866 }) do
				fire("aim", v)
				task.wait(0.07)
			end
			task.wait(0.17)
		end
		flog(("%s: throw %d: tool in hand=%s dist to target=%.1f (pin %.1f) bombs=%d state=%s"):format(label, attempt, tostring(tool.Parent == c), r and (r.Position - at).Magnitude or -1, pin and (pin.Position - at).Magnitude or -1, c0, tostring(hum() and hum():GetState())))
		do
			-- facts for the next log: anchored / network-owned body, time since the purchase, state flags
			local own = "?"
			pcall(function() if isnetworkowner then own = tostring(isnetworkowner(r)) end end)
			flog(("%s: body anchored=%s networkOwner=%s platformStand=%s sit=%s since purchase=%s s"):format(label, tostring(r and r.Anchored), own, tostring(hum() and hum().PlatformStand), tostring(hum() and hum().Sit), Farm.BoughtAt and ("%.0f"):format(os.clock() - Farm.BoughtAt) or "?"))
		end
		fire("aim", -0.875)
		-- whatever text the game puts on screen in the next seconds (an error toast would say why the throw is refused)
		local toasts, tconn = {}, nil
		pcall(function()
			tconn = lp.PlayerGui.DescendantAdded:Connect(function(d)
				if d:IsA("TextLabel") then
					task.defer(function()
						local t = d.Text
						if t and #t > 2 and #toasts < 8 then toasts[#toasts + 1] = t:sub(1, 60) end
					end)
				end
			end)
		end)
		Farm.LastToasts = toasts
		task.delay(3, function() if tconn then pcall(function() tconn:Disconnect() end) end end)
		fire("bomb", tool, at)
		Farm.ThrowAt = os.clock()
		traceBlast(label)
		-- the recorded throw is followed by the aim-down values 0.06 s and 0.12 s later
		task.wait(0.06); fire("aim", -0.766)
		task.wait(0.06); fire("aim", -0.273)
		local t = os.clock()
		local gone = false
		local thr = path("Objects", "Throwables")
		local thBefore = thr and #thr:GetChildren() or 0
		while os.clock() - t < 1.6 do
			-- accepted = the server took the tool out of your hand (recorded: "unequipped" 20 ms after the throw) or a bomb left the stack
			-- or a new charge appeared in Objects.Throwables (the inventory count does not always move: a thrown bomb went unnoticed and every
			-- later throw was answered "You cannot throw more of this item")
			if bombCount() < c0 or (tool.Parent ~= c and heldBomb() == nil) then gone = true; break end
			if thr and #thr:GetChildren() > thBefore then flog(label .. ": a new charge appeared in Throwables: counting the throw as taken"); gone = true; break end
			task.wait(0.05)
		end
		if gone then
			flog(label .. ": bomb thrown (the server took it)")
			pcall(function() hum():UnequipTools() end)
			-- STAND STILL AND KEEP FACING THE TARGET until the bomb has left: the server launches it ~0.1 s after the call from where
			-- you look. Running off at once turned the body round, the bomb flew along the run, landed at the cover and took 86 hp
			-- (the recorded farms stand still for 0.3 s). The log line below says how long it was held.
			while os.clock() - (Farm.ThrowAt or 0) < 0.45 do check(); task.wait(0.02) end
			-- let the charge land, then see WHERE it landed
			task.wait(0.8)
			local cd, cpos = chargeDist(at)
			if cd and cd > 35 then
				mismatch = true
				flog(("%s: the charge landed %.0f st from the target (at %.0f,%.0f,%.0f): the server did not have the body at the safe. Not blowing it while it may be on top of you."):format(label, cd, cpos.X, cpos.Y, cpos.Z))
				-- stand up here on the surface long enough for the server to catch up, then blow it only if the body is far from it
				task.wait(3)
				local rr = hrp()
				if rr and (rr.Position - cpos).Magnitude > 40 then
					fire("detonate"); task.wait(0.3); fire("detonate")
					task.wait(2)
					flog(label .. ": the misplaced charge is blown, throwing again")
				else
					flog(label .. ": the body is close to the misplaced charge, leaving it for now")
				end
			else
				flog(label .. ": bomb thrown, run to the cover and blow it")
				Farm.BombAt = at
				return
			end
		end
		throwHideUntil = 0
		if not mismatch then flog(label .. ": the server did not take the throw: " .. bombReport()) end
		for _, tx in ipairs(Farm.LastToasts or {}) do
			if tx:lower():find("cannot throw more") then
				-- an earlier charge of yours is still lying out there (thrown by hand, or one that went unnoticed): blow it, then throw again
				flog(label .. ": 'cannot throw more of this item': detonating the charge that is still out, then throwing again")
				fire("detonate"); task.wait(0.3); fire("detonate")
				task.wait(2)
				break
			end
		end
		flog(("%s: target %.0f,%.0f,%.0f; server pushed meanwhile: %s"):format(label, at.X, at.Y, at.Z, incomingSince(Farm.ThrowAt or 0)))
		flog(("%s: on screen meanwhile: %s | my attrs: %s"):format(label, #(Farm.LastToasts or {}) > 0 and table.concat(Farm.LastToasts, " / ") or "nothing", (function()
			local a = {}
			pcall(function() for k, v in pairs(lp:GetAttributes()) do a[#a + 1] = k .. "=" .. tostring(v) end end)
			pcall(function() for k, v in pairs(char():GetAttributes()) do a[#a + 1] = "c." .. k .. "=" .. tostring(v) end end)
			return #a > 0 and table.concat(a, ",", 1, math.min(#a, 12)) or "none"
		end)()))
		pcall(function() hum():UnequipTools() end)
		-- a rejected throw with the right position and tool is most likely a cooldown / state check on the server: wait it out
		-- instead of hammering (the bank throw 80 s earlier was taken, the club's was not)
		local waitFor = attempt == 1 and 8 or 15
		if attempt < 5 and not mismatch then
			flog(("%s: waiting %d s before throw %d"):format(label, waitFor, attempt + 1))
			local w = os.clock()
			while os.clock() - w < waitFor do check(); task.wait(0.2) end
		end
	end
	error("the bomb throw was rejected 5 times (see the log)", 0)
end
-- the bombs are remote charges: after the throw they sit there until detonated (the game's inventory controller has
-- detonateBombs; the recorded farm's call for it was invisible to the spy). Waits `first` seconds for a blast on its own, then
-- detonates and waits for `opened()` again.
-- where did the charge land? (logged when a safe stays shut, to tell a misplaced bomb from a missed detonation)
local function bombProbe(at, label)
	pcall(function()
		local out = {}
		for _, p in ipairs(workspace:GetPartBoundsInRadius(at, 60)) do
			local n = p:GetFullName()
			if (n:lower():find("bomb") or n:lower():find("explo")) and #out < 6 then
				out[#out + 1] = ("%s @%.0f,%.0f,%.0f (%.1f st from target)"):format(n:sub(-40), p.Position.X, p.Position.Y, p.Position.Z, (p.Position - at).Magnitude)
			end
		end
		flog(label .. ": bomb parts near the target: " .. (#out > 0 and table.concat(out, " | ") or "none"))
	end)
end
-- blow the charge `delay` s after the throw (recorded: bank 1.05 s, club 0.24 s) and run at once to the recorded cover (~40 st): every run with the cover 59-90 st
-- away left the safe shut, the recorded ones (22-39 st) opened it; the blast comes ~2 s after the call
local function walkCover(cover, at, label, text, delay)
	local tThrow = os.clock()
	local sent = false
	local function blow()
		if sent then return end
		sent = true
		if remote("detonate") then fire("detonate", table.unpack(DETONATE_ARGS)) end
		flog(("%s: detonate sent %.2f s after the throw, %.0f st from the charge"):format(label, os.clock() - (Farm.ThrowAt or tThrow), pin and (pin.Position - at).Magnitude or -1))
	end
	local watcher = task.spawn(function()
		while not sent and alive() do
			local p = pin and pin.Position
			if os.clock() - (Farm.ThrowAt or tThrow) >= (delay or 1) then blow() end
			task.wait()
		end
	end)
	local ok, err = pcall(walk, cover - Vector3.new(0, 3, 0), text, 75, true) -- their run back to the cover: ~75 st/s, solid
	pcall(task.cancel, watcher)
	if not ok then error(err, 0) end
	blow()
end
local function detonate(opened, label)
	-- the recorded run: throw, Q ~0.1 s later (remote efc5458a, no arguments), opened ~2 s after that
	-- throwBomb already sent the detonate call; the blast comes ~2 s later, so wait for it and only then try again (a second
	-- call while the first is still counting down is what made explosions land on top of you)
	local t = os.clock()
	local lastTrace = 0
	while os.clock() - t < 6 do
		check()
		if opened() then return true end
		do
			-- something is killing you while you wait (the club run lost 66 hp with nobody near): leave instead of standing there
			local hh = hum()
			if hh and hh.Health < 45 then flog(("%s: hp %d while waiting for the blast: leaving"):format(label, hh.Health)); return false end
		end
		if os.clock() - lastTrace >= 1 then
			lastTrace = os.clock()
			local h, r = hum(), hrp()
			flog(("%s: waiting for the blast: hp %d, %.0f st from the charge, %.1f s after the throw"):format(label, h and h.Health or -1, (r and Farm.BombAt) and (r.Position - Farm.BombAt).Magnitude or -1, os.clock() - t))
		end
		task.wait(0.1)
	end
	local ctrl = findInv()
	for attempt = 1, 1 do
		check()
		-- the backup call can blow a bomb that is NOT where it should be (it did, at the cover: dead): get 110 st away from the
		-- charge first, then call
		local at, r = Farm.BombAt, hrp()
		if at and r then
			local off = Vector3.new(r.Position.X - at.X, 0, r.Position.Z - at.Z)
			local dir = off.Magnitude > 1 and off.Unit or Vector3.new(0, 0, 1)
			pcall(walk, at + dir * 110 + Vector3.new(0, 20, 0), label .. ": far away before the second call")
		end
		say(label .. ": detonating")
		local ok1, e1 = false, nil
		for _, c in ipairs(#invAll > 0 and invAll or { ctrl }) do
			if type(c) == "table" and type(c.detonateBombs) == "function" then
				ok1, e1 = pcall(c.detonateBombs, c)
				if ok1 then break end
			end
		end
		if remote("detonate") then fire("detonate", table.unpack(DETONATE_ARGS)) end
		flog(("%s: detonate attempt %d (controller %s%s)"):format(label, attempt, tostring(ok1), e1 and (": " .. tostring(e1)) or ""))
		t = os.clock()
		while os.clock() - t < 4 do check(); if opened() then return true end; task.wait(0.1) end
	end
	return opened()
end

-- KEYPAD: hold the keypad ("start"), the server answers with (keypad model, you, true) = "type the code"; then the code call, then
-- "cancel". Measured: answer ~1.1 s after arriving, code ~1.5 s later, safe open 0.5 s after the code, loot enabled ~5.7 s after that.
local grants, grantConns = {}, {}
local keypadEvents = {} -- what the server sent about a keypad (logged when no code is granted)
local keypadReport
local function watchGrants()
	for _, c in ipairs(grantConns) do c:Disconnect() end
	grantConns = {}
	local r = remote("interact")
	local home = r and r.Parent
	if not home then return end
	for _, d in ipairs(home:GetChildren()) do
		if d:IsA("RemoteEvent") then
			grantConns[#grantConns + 1] = d.OnClientEvent:Connect(function(a, b, c)
				pcall(noteIncoming, d.Name, a, b, c)
				if typeof(a) == "Instance" and a.Name == "SafeKeypad" and #keypadEvents < 20 then keypadEvents[#keypadEvents + 1] = ("%s(%s,%s)"):format(d.Name:sub(1, 8), tostring(b), tostring(c)) end
				if typeof(a) == "Instance" and a.Name == "SafeKeypad" and b == lp and c == true then grants[a] = os.clock()
				elseif (a == "inventory" and type(b) == "table") or (a == "money" and type(b) == "number") then live[a] = b; live.at = os.clock()
				elseif type(a) == "table" and type(rawget(a, "wantedLevel")) == "number" and rawget(a, "crimes") ~= nil then
					live.wanted, live.wantedAt = rawget(a, "wantedLevel"), os.clock()
					-- unix time the game will clear the wanted level at (0 when not wanted)
					local rt = rawget(a, "removeTime")
					live.removeAt = (type(rt) == "number" and rt > 0) and rt or nil
				elseif type(a) == "table" then
					-- the table of every player's wanted state ({ [name] = { crimes, wantedLevel } }, pushed about every second): the only
					-- source that is there right after a server hop; a player that is not listed is not wanted
					local mine, isWanted = rawget(a, lp.Name), false
					if type(mine) == "table" and type(rawget(mine, "wantedLevel")) == "number" then
						live.wanted, live.wantedAt = rawget(mine, "wantedLevel"), os.clock()
					else
						local n = 0
						for _, v in pairs(a) do
							n = n + 1
							if type(v) == "table" and type(rawget(v, "wantedLevel")) == "number" then isWanted = true; break end
							if n > 5 then break end
						end
						if isWanted then live.wanted, live.wantedAt = 0, os.clock() end
					end
				end
			end)
		end
	end
end
-- every attribute on the keypad, the safe and the store, plus who stands near the keypad (another robber blocks it)
keypadReport = function(pad, safe)
	local out = {}
	local function attrs(x, tag)
		if not x then return end
		local a = {}
		for k, v in pairs(x:GetAttributes()) do a[#a + 1] = k .. "=" .. tostring(v) end
		out[#out + 1] = tag .. "{" .. table.concat(a, ",") .. "}"
	end
	attrs(pad, "pad"); attrs(pad.Parent, "keypad"); attrs(safe, "safe"); attrs(safe:FindFirstChild("Door"), "door")
	attrs(path("Robberies", "JewelleryStore"), "store")
	attrs(path("Robberies", "JewelleryStore", "ElectricalBox"), "box")
	local alarms = path("Robberies", "JewelleryStore", "Alarms")
	if alarms then for _, a in ipairs(alarms:GetChildren()) do attrs(a, a.Name) end end
	local near = {}
	for _, pl in ipairs(game:GetService("Players"):GetPlayers()) do
		local r = pl ~= lp and pl.Character and pl.Character:FindFirstChild("HumanoidRootPart")
		if r and (r.Position - pad.Position).Magnitude < 25 then near[#near + 1] = pl.Name end
	end
	out[#out + 1] = "players near: " .. (#near > 0 and table.concat(near, ",") or "none")
	return table.concat(out, " ")
end
-- THE CODE: the recorded farm types it digit by digit on the code remote and the server answers with the grant when it is right;
-- the 4 digits change per server and the recording does not show where it read them. So every 4-digit number the client can
-- see near the jeweler is a candidate (texts, values, attributes, memory tables with a "code" key), all written to
-- feyzi_keypad_dump.txt, and tried nearest-first until one is granted.
local function codeCandidates(safe, model)
	local list, seen, dump = {}, {}, {}
	local origin = safe:GetPivot().Position
	local function add(code, where, pos, bonus)
		code = tostring(code)
		local c = code:match("^%s*(%d%d%d%d)%s*$") or code:match("[Cc]ode%D*(%d%d%d%d)")
		dump[#dump + 1] = where .. " = " .. code:sub(1, 80)
		if not c then return end
		local d = pos and (pos - origin).Magnitude or 500
		local score = d - (bonus or 0)
		if not seen[c] or score < seen[c].score then
			if not seen[c] then list[#list + 1] = c end
			seen[c] = { score = score, where = where }
		end
	end
	local function posOf(x)
		local b = x:FindFirstAncestorWhichIsA("BasePart") or (x:IsA("BasePart") and x)
		if b then return b.Position end
		local m = x:FindFirstAncestorWhichIsA("Model")
		if m then local ok, cf = pcall(m.GetPivot, m); if ok then return cf.Position end end
		return nil
	end
	local function scan(root, bonus)
		if not root then return end
		for _, x in ipairs(root:GetDescendants()) do
			local ok = pcall(function()
				if x:IsA("TextLabel") or x:IsA("TextBox") or x:IsA("TextButton") then
					if x.Text:find("%d%d%d%d") then
						local full = x:GetFullName():lower()
						add(x.Text, x:GetFullName(), posOf(x), bonus + ((full:find("sticky") or full:find("note") or full:find("code") or full:find("paper")) and 400 or 0))
					end
				elseif x:IsA("StringValue") or x:IsA("IntValue") or x:IsA("NumberValue") then
					add(x.Value, x:GetFullName(), posOf(x), bonus + 20)
				end
				for k, v in pairs(x:GetAttributes()) do
					local kl = k:lower()
					if (type(v) == "string" or type(v) == "number") and tostring(v):find("^%d%d%d%d$") and not (kl:find("money") or kl:find("max") or kl:find("value") or kl:find("health")) then
						add(v, x:GetFullName() .. "@" .. k, posOf(x), bonus + (kl:find("code") and 150 or 0))
					end
				end
			end)
			if not ok then end
		end
	end
	scan(model, 100)
	scan(safe, 80)
	scan(path("Robberies", "JewelleryStore"), 40)
	scan(path("Buildings", "Jeweler"), 20)
	-- memory: tables holding this keypad / safe next to a 4-digit value, or a "code" key
	if type(getgc) == "function" then
		pcall(function()
			for _, t in ipairs(getgc(true)) do
				if type(t) == "table" then
					local okc, c = pcall(rawget, t, "code")
					if not okc then c = nil end
					if c == nil then local okC, C = pcall(rawget, t, "Code"); if okC then c = C end end
					if (type(c) == "string" or type(c) == "number") and tostring(c):find("^%d%d%d%d$") then
						local tag = "gc table"
						for k, v in pairs(t) do if v == model or v == safe or (type(v) == "string" and (v == safe.Name or v == model.Name)) then tag = "gc table with " .. tostring(k); break end end
						add(c, tag, tag ~= "gc table" and origin or nil, tag ~= "gc table" and 200 or 0)
					end
				end
			end
		end)
	end
	if Farm.SeenCodes and Farm.SeenCodes[model] then add(Farm.SeenCodes[model], "typed by another script", origin, 1000) end
	table.sort(list, function(a, b) return seen[a].score < seen[b].score end)
	pcall(function()
		if writefile then
			local lines = { "keypad " .. model:GetFullName(), "candidates (best first):" }
			for _, c in ipairs(list) do lines[#lines + 1] = ("  %s  <- %s"):format(c, seen[c].where) end
			lines[#lines + 1] = "every number text / value seen:"
			for _, d in ipairs(dump) do lines[#lines + 1] = "  " .. d end
			writefile("feyzi_keypad_dump.txt", table.concat(lines, string.char(10)))
		end
	end)
	return list, seen
end
local function typeCode(model, code)
	for i = 1, #code do
		fire("code", model, code:sub(1, i))
		task.wait(0.11)
	end
end
local function useKeypadInner(pad, safe, label)
	check()
	local model = pad.Parent
	-- somebody else is typing on it: wait for them to finish or give up
	local busy = os.clock()
	while type(model:GetAttribute("Input")) == "string" and model:GetAttribute("Input") ~= "" and os.clock() - busy < 6 do
		say(label .. ": someone else is on the keypad, waiting"); check(); task.wait(0.2)
	end
	if not remote("code") then flog("code remote missing"); return false end
	-- the body just came up from under the floor: the server has to see it at the keypad before a code is read from it (the office code typed
	-- 0.0 s after the walk was ignored, the storage one 1+ s later worked)
	if Farm.Hide then local ts = os.clock(); while os.clock() - ts < 1.4 do check(); task.wait(0.05) end end
	pcall(watchGrants) -- re-arm: a grant that arrives while this is not hooked (script reloaded, remote learned late) is lost and the safe never opens
	keypadEvents = {}
	local tried = {}
	-- the sticky note of a far room (the office is one floor up) streams in late: scan again up to 3 times, trying only new numbers
	for round = 1, 3 do
		if round > 1 then
			say(label .. ": no code worked yet, looking for the sticky note again"); task.wait(1.3)
			if keypadHide then
				keypadHide, keypadHideOff = false, true
				tried = {}
				flog(label .. ": no code granted from under the floor, trying again above ground")
			end
		end
		local list, seen = codeCandidates(safe, model)
		flog(("%s: %d code candidate(s)%s"):format(label, #list, #list > 0 and (": " .. table.concat(list, " ", 1, math.min(#list, 8))) or " (see feyzi_keypad_dump.txt)"))
		for n, code in ipairs(list) do
			if n > 12 then break end
			if (tried[code] or 0) < 2 then
				tried[code] = (tried[code] or 0) + 1
				check()
				grants[model] = nil
				say(("%s: typing %s"):format(label, code))
				if (model:GetAttribute("Input") or "") ~= "" then fire("code", model, ""); task.wait(0.15) end
				typeCode(model, code)
				local t = os.clock()
				while not grants[model] and os.clock() - t < 1.4 do check(); task.wait(0.05) end
				if grants[model] then
					flog(("%s: code %s accepted (%s)"):format(label, code, seen[code].where))
					-- the recorded run: the game sends the code-done call ~1.5 s after the grant, the safe opens 0.5 s later
					t = os.clock()
					while not isOpen(safe) and os.clock() - t < 1.7 do check(); task.wait(0.1) end
					if not isOpen(safe) then fire("submit") end
					t = os.clock()
					while not isOpen(safe) and os.clock() - t < 3 do check(); task.wait(0.1) end
					if isOpen(safe) then flog(label .. ": opened"); return true end
					flog(label .. ": granted but still shut")
					return false
				end
			end
		end
	end
	flog(label .. ": no code worked. " .. keypadReport(pad, safe))
	flog(label .. ": server answers about the keypad: " .. (#keypadEvents > 0 and table.concat(keypadEvents, " ") or "none"))
	return false
end
local function useKeypad(pad, safe, label)
	keypadHide = false -- v1.9.29: typed from under the floor the server granted nothing (16:18, 8965 right, no grant); above ground it was granted at once
	local ok, r = pcall(useKeypadInner, pad, safe, label)
	keypadHide = false
	if not ok then error(r, 0) end
	return r
end

local JOBS = {}
-- recorded routes (root-part positions), 2026-12-06 -------------------------------------------------------------------------------
local V = Vector3.new
local JEWEL_BENCH = { "Buildings", "Jeweler", "Seating", "Upholstered Bench", "Seat" }
local JEWEL_CHAIR = { "Buildings", "Jeweler", "Office", "Chair", "Seat" }
local CLUB_CHAIR = { "Buildings", "ErwinsClub", "Parts", "Office", "Chair", "Chair", "Seat" }
local ROUTE = {
	jewelCar = V(-395.8, 5.0, 3671.5),
	toStorage = { { V(-391.3, 8.8, 3671.5) }, { V(-398.6, 5.4, 3655.2) }, { V(-397.0, 5.4, 3589.4) } },
	storageToOffice = {
		{ V(-398.0, 5.4, 3630.4) }, { V(-455.2, 5.5, 3630.3) }, { V(-453.7, 5.5, 3624.0), sit = JEWEL_BENCH }, { V(-450.1, 5.3, 3609.6), sit = JEWEL_BENCH },
		{ V(-449.1, 5.4, 3605.7) }, { V(-407.8, 5.5, 3600.8) }, { V(-407.3, 13.3, 3617.5) }, { V(-441.5, 13.3, 3617.0) }, { V(-442.4, 21.1, 3601.9) },
		{ V(-443.4, 21.2, 3571.8) }, { V(-395.6, 21.2, 3571.7) }, { V(-395.4, 21.1, 3557.2), sit = JEWEL_CHAIR }, { V(-399.3, 21.1, 3556.5) },
		{ V(-437.4, 21.2, 3554.0) },
	},
	officeToCar = {
		{ V(-395.6, 21.2, 3556.7), sit = JEWEL_CHAIR }, { V(-395.4, 21.2, 3565.2) }, { V(-395.4, 21.2, 3571.2) }, { V(-442.8, 21.2, 3571.7) },
		{ V(-442.4, 21.2, 3601.2) }, { V(-442.7, 13.3, 3617.0) }, { V(-408.4, 13.3, 3617.4) }, { V(-407.6, 5.8, 3601.3) }, { V(-448.5, 5.4, 3605.4) },
		{ V(-451.9, 5.4, 3617.0), sit = JEWEL_BENCH }, { V(-453.8, 5.5, 3624.4), sit = JEWEL_BENCH }, { V(-455.1, 5.5, 3629.5) }, { V(-453.3, 5.5, 3630.3) },
		{ V(-398.8, 5.4, 3630.5) }, { V(-398.6, 5.4, 3654.4) }, { V(-391.7, 9.1, 3670.5) },
	},
	storageToCar = { { V(-398.6, 5.4, 3655.2) }, { V(-391.7, 9.1, 3670.5) } },
	clubCar = V(-1785.7, 42.9, 3054.8),
	clubIn = {
		{ V(-1781.2, 45.2, 3054.8) }, { V(-1781.5, 45.2, 3037.0) }, { V(-1783.5, 45.2, 3035.1) }, { V(-1839.2, 45.2, 3019.0) }, { V(-1840.5, 21.4, 3018.8) },
		{ V(-1844.1, 6.5, 3012.7) }, { V(-1787.7, 11.1, 3011.8) }, { V(-1752.9, 11.0, 3014.4), sit = CLUB_CHAIR }, { V(-1744.3, 11.0, 3015.0) },
	},
	clubBomb = V(-1743.0, 2.0, 3011.5), -- the target of THEIR club throw (spy run, 45.04 s): ground level, 3.7 st in front of the thrower; 8.1 was rejected three runs in a row
	 clubCover = V(-1744.1, 11.1, 3050.0), clubLoot = V(-1744.1, 11.1, 3013.0),
	clubOut = {
		{ V(-1744.0, 11.0, 3015.1) }, { V(-1765.6, 11.1, 3013.4), sit = CLUB_CHAIR }, { V(-1787.0, 11.1, 3011.8) }, { V(-1844.3, 5.4, 3012.2) },
		{ V(-1840.5, 21.6, 3018.8) }, { V(-1839.4, 45.0, 3018.9) }, { V(-1782.4, 45.2, 3035.5) }, { V(-1781.2, 45.2, 3053.4) },
	},
	-- bank: the car lands on the roof, you walk down the side and in through the back corridor (recorded 2026-12-06, big run)
	bankCar = V(-1206.2, 57.3, 3122.2),
	-- straight from the roof to the bomb spot (the walk goes through walls); the recorded way round the outside is not needed
	-- THE OTHER SCRIPT'S BANK MOVEMENT, sampled every ~0.1 s from the clean 116 s run (07:16 spy, 0 teleports back): off the roof along
	-- the outside, down to the street, round the building and in down the corridor to the throw spot, facing -Z the whole way in
	bankIn = {
		{ V(-1209.8, 60.6, 3122.2) }, { V(-1209.8, 59.8, 3126.0) }, { V(-1208.7, 59.7, 3130.9) },
		{ V(-1207.2, 59.6, 3137.6) }, { V(-1205.4, 59.7, 3145.7) }, { V(-1203.4, 59.7, 3154.3) },
		{ V(-1201.7, 59.5, 3161.9) }, { V(-1200.2, 59.4, 3168.8) }, { V(-1198.9, 60.3, 3174.3) },
		{ V(-1198.3, 60.4, 3177.0) }, { V(-1197.9, 58.8, 3177.5) }, { V(-1196.4, 54.9, 3178.8) },
		{ V(-1193.8, 47.6, 3181.0) }, { V(-1191.5, 40.9, 3183.0) }, { V(-1188.7, 32.9, 3185.5) },
		{ V(-1186.9, 27.8, 3187.1) }, { V(-1184.9, 25.4, 3187.9) }, { V(-1181.3, 20.6, 3188.5) },
		{ V(-1176.4, 14.2, 3189.3) }, { V(-1171.4, 7.7, 3190.2) }, { V(-1169.3, 5.4, 3190.5) },
		{ V(-1169.2, 5.5, 3188.1) }, { V(-1168.8, 7.3, 3180.5) }, { V(-1168.7, 7.7, 3176.9) },
		{ V(-1168.8, 7.7, 3171.9) }, { V(-1168.9, 7.7, 3167.3) }, { V(-1169.0, 7.7, 3159.7) },
		{ V(-1169.2, 7.8, 3152.0) }, { V(-1169.4, 7.7, 3143.8) }, { V(-1169.6, 7.8, 3135.9) },
		{ V(-1169.7, 7.8, 3128.7) }, { V(-1169.9, 7.8, 3122.5) }, { V(-1169.9, 7.8, 3118.3) },
		{ V(-1170.0, 7.8, 3116.0) }, { V(-1173.0, 7.8, 3115.6) }, { V(-1179.1, 7.8, 3115.6) },
		{ V(-1187.4, 7.7, 3115.6) }, { V(-1194.5, 7.6, 3115.6) }, { V(-1199.0, 7.7, 3115.6) },
		{ V(-1199.8, 7.7, 3117.8) }, { V(-1199.7, 7.7, 3122.8) }, { V(-1199.6, 7.6, 3129.1) },
		{ V(-1199.5, 7.7, 3137.0) }, { V(-1199.3, 7.6, 3146.0) }, { V(-1199.2, 7.7, 3153.7) },
		{ V(-1199.1, 7.7, 3158.9) }, { V(-1199.0, 7.8, 3162.3) }, { V(-1201.5, 7.8, 3163.0) },
		{ V(-1206.9, 7.8, 3163.3) }, { V(-1214.3, 7.8, 3163.8) }, { V(-1222.6, 7.8, 3164.3) },
		{ V(-1230.5, 7.8, 3164.7) }, { V(-1237.5, 7.8, 3165.1) }, { V(-1241.7, 7.8, 3165.4) },
		{ V(-1243.3, 7.8, 3165.5) }, { V(-1243.3, 7.8, 3162.6) }, { V(-1243.2, 7.7, 3156.0) },
		{ V(-1243.1, 7.7, 3147.2) }, { V(-1243.1, 7.7, 3143.3) },
	},
	bankBomb = V(-1242.2, 2.5, 3143.0), bankCover = V(-1243.3, 7.8, 3165.5), -- their cover, 22.7 st behind the thrower (they detonate 1.05 s after the throw, you stand here, hp stayed 100)
	-- loot stops (each picks up everything within 10 st), the two punch spots, and what is looted after each door
	bankVaultLoot = { V(-1243.6, 7.8, 3136.8), V(-1244.0, 7.7, 3130.4), V(-1247.3, 7.7, 3125.0), V(-1250.0, 7.7, 3120.7) },
	bankDoor1 = V(-1237.2, 7.6, 3123.9), bankDoor1Loot = { V(-1235.6, 8.8, 3123.4), V(-1231.2, 7.9, 3124.0) },
	bankDoor1Back = V(-1241.3, 7.7, 3123.5),
	bankDoor2 = V(-1246.9, 7.6, 3114.2), bankDoor2Loot = { V(-1246.4, 9.0, 3111.2), V(-1246.5, 7.7, 3102.9), V(-1245.9, 7.7, 3099.4), V(-1235.0, 7.6, 3100.6) },
	-- their walk from the cover to the loot (16.05-17.04 s): down the corridor, then the two stops at the vault; they stand on the last
	-- one and pick up from there for ~6 s
	bankLootIn = {
		{ V(-1243.3, 7.8, 3161.4) }, { V(-1243.4, 7.7, 3154.1) }, { V(-1243.5, 7.6, 3145.9) }, { V(-1243.6, 7.9, 3137.7) },
		{ V(-1243.7, 7.7, 3132.7) }, { V(-1243.7, 7.7, 3130.9) }, { V(-1247.6, 7.7, 3124.5) }, { V(-1250.0, 7.6, 3120.7) },
	},
	-- their second and third loot stop and the corridor walk out (spy run, 22.76-24.5 s)
	bankLoot2 = { { V(-1243.8, 7.7, 3122.2) }, { V(-1237.4, 7.7, 3123.9) } },
	bankLoot3 = { { V(-1243.7, 7.7, 3122.3) }, { V(-1249.7, 7.7, 3120.8) } },
	bankLootOut = {
		{ V(-1248.8, 7.7, 3122.6) }, { V(-1245.0, 7.7, 3128.7) }, { V(-1243.7, 7.7, 3131.2) }, { V(-1243.7, 7.7, 3134.4) },
		{ V(-1243.6, 8.1, 3140.9) }, { V(-1243.5, 7.7, 3149.5) }, { V(-1243.4, 7.7, 3157.9) }, { V(-1243.3, 7.8, 3163.6) },
	},
	-- their way back: along the corridor, round the outside, up onto the roof and into the car
	bankOut = {
		{ V(-1241.6, 7.8, 3165.4) }, { V(-1236.7, 7.8, 3165.1) }, { V(-1229.5, 7.8, 3164.7) },
		{ V(-1220.9, 7.8, 3164.2) }, { V(-1212.7, 7.8, 3163.7) }, { V(-1205.4, 7.8, 3163.2) },
		{ V(-1200.7, 7.8, 3163.0) }, { V(-1199.1, 7.8, 3162.9) }, { V(-1199.1, 7.7, 3158.0) },
		{ V(-1199.2, 7.6, 3151.9) }, { V(-1199.3, 7.7, 3143.7) }, { V(-1199.5, 7.7, 3134.2) },
		{ V(-1199.6, 7.7, 3125.8) }, { V(-1199.8, 7.7, 3118.5) }, { V(-1199.8, 7.7, 3115.9) },
		{ V(-1193.8, 7.7, 3115.6) }, { V(-1185.9, 7.7, 3115.6) }, { V(-1177.6, 7.8, 3115.6) },
		{ V(-1171.9, 7.8, 3115.6) }, { V(-1170.0, 7.8, 3115.6) }, { V(-1170.0, 7.8, 3117.1) },
		{ V(-1169.9, 7.8, 3121.2) }, { V(-1169.8, 7.8, 3126.6) }, { V(-1169.6, 7.8, 3133.5) },
		{ V(-1169.4, 7.7, 3141.5) }, { V(-1169.3, 7.7, 3149.7) }, { V(-1169.1, 7.8, 3157.3) },
		{ V(-1168.9, 7.7, 3164.4) }, { V(-1168.8, 7.7, 3170.2) }, { V(-1168.7, 7.7, 3174.3) },
		{ V(-1168.7, 7.7, 3176.6) }, { V(-1169.0, 6.2, 3184.8) }, { V(-1169.3, 5.4, 3190.4) },
		{ V(-1173.6, 10.3, 3189.8) }, { V(-1178.4, 16.0, 3189.0) }, { V(-1183.1, 21.5, 3188.2) },
		{ V(-1186.0, 26.6, 3187.7) }, { V(-1187.5, 30.4, 3186.5) }, { V(-1189.6, 35.7, 3184.7) },
		{ V(-1192.5, 43.6, 3182.2) }, { V(-1195.0, 50.3, 3180.0) }, { V(-1197.1, 56.3, 3178.1) },
		{ V(-1198.2, 60.2, 3177.1) }, { V(-1199.0, 59.7, 3174.0) }, { V(-1200.1, 59.8, 3169.2) },
		{ V(-1201.7, 59.7, 3162.1) }, { V(-1203.4, 59.6, 3154.3) }, { V(-1205.4, 59.7, 3145.5) },
		{ V(-1207.2, 59.7, 3137.6) }, { V(-1208.8, 59.7, 3130.5) }, { V(-1209.9, 59.7, 3125.5) },
		{ V(-1210.5, 59.7, 3122.8) }, { V(-1203.3, 62.8, 3122.2) },
	},
}

local function robSafe(name, label)
	local safe = waitPath(6, "Robberies", "JewelleryStore", "Safes", name)
	if not safe then error(label .. " not loaded", 0) end
	if not isOpen(safe) then
		local pad = safe:FindFirstChild("Interact", true)
		if not pad then error(label .. ": keypad not found", 0) end
		if not useKeypad(pad, safe, label) then coolMark(name); error(label .. " did not open", 0) end
		coolMark(name)
	elseif not anyEnabled(safe) then
		error(label .. " is already robbed (cooldown)", 0)
	end
	if not waitLoot(safe, 10) then error(label .. ": the loot never appeared", 0) end
	lootAll(safe, label)
end

-- the jeweler: both safes in one visit, along the recorded route, then back to the car
JOBS.jeweler = { name = "Jeweler · safes", run = function()
	if not seated() then enterCar() end
	local box0 = path("Robberies", "JewelleryStore", "ElectricalBox")
	fly(ground(ROUTE.jewelCar, 6), "Jeweler")
	box0 = box0 or path("Robberies", "JewelleryStore", "ElectricalBox")
	if box0 then
		-- the measured farm turns the power off right as it lands; the keypads ignore you while it is on
		fire("box", box0)
		local t = os.clock()
		while box0:GetAttribute("Opened") ~= true and os.clock() - t < 1.5 do task.wait(0.1) end
		flog(("Jeweler: electrical box %s"):format(box0:GetAttribute("Opened") == true and "open (power off)" or "still SHUT after the box call"))
		if box0:GetAttribute("Opened") ~= true then
			-- maybe it has to be held like everything else: start / stop with whatever id it carries
			local part = box0:FindFirstChild("Interact", true) or box0:FindFirstChildWhichIsA("BasePart", true)
			if part and ID.box then interact(part, "box", "start"); task.wait(0.4); interact(part, "box", "stop") end
		end
	end
	leaveCar()
	route(ROUTE.toStorage, "Jeweler: to the storage safe")
	local errs = {}
	if Farm.PlanStorage ~= false and Farm.Storage then
		local ok, e = pcall(robSafe, "StorageSafe", "Storage safe")
		if not ok then if e == Stop or e == Dead then error(e, 0) end; errs[#errs + 1] = tostring(e); flog(tostring(e)) end
	end
	if Farm.PlanOffice ~= false and Farm.Office then
		route(ROUTE.storageToOffice, "Jeweler: to the office")
		local ok, e = pcall(robSafe, "OfficeSafe", "Office safe")
		if not ok then if e == Stop or e == Dead then error(e, 0) end; errs[#errs + 1] = tostring(e); flog(tostring(e)) end
		route(ROUTE.officeToCar, "Jeweler: back to the car")
	else
		route(ROUTE.storageToCar, "Jeweler: back to the car")
	end
	enterCar()
	if #errs > 0 then error(table.concat(errs, "; "), 0) end
end }
-- loot `folder` pile by pile: nearest enabled pile first, stand ON it (the pickup reaches 10 st), quick-loot, repeat.
-- Gives up on a pile after 2 tries so one stuck pile never holds the run; whole thing is time-boxed.
local lootNear
lootNear = lootSessionOf(function(folder, label, maxSecs)
	local t0, skip = os.clock(), {}
	local REACH = 9 -- the game allows 10 st; one stud of margin
	while os.clock() - t0 < (maxSecs or 40) do
		check()
		local r = hrp()
		local base = pin and pin.Position or (r and r.Position)
		if not base then error("no character", 0) end
		local list = {}
		for _, p in ipairs(piles(folder)) do
			if p:GetAttribute("Enabled") == true and (skip[p] or 0) < 2 then list[#list + 1] = p end
		end
		if #list == 0 then return true end
		-- the standing spot that has the MOST enabled piles within reach: every pile position and every midpoint of two piles is a
		-- candidate (the middle of a table of piles beats standing on one of them); ties go to the closer one
		local cands = {}
		for a = 1, #list do
			cands[#cands + 1] = list[a].Position
			for b = a + 1, #list do
				if (list[a].Position - list[b].Position).Magnitude <= REACH * 2 then cands[#cands + 1] = (list[a].Position + list[b].Position) / 2 end
			end
		end
		-- plus a grid over the piles' box: the best spot is often in the middle of a table, not on or between two piles
		do
			local x0, x1, z0, z1, ys = math.huge, -math.huge, math.huge, -math.huge, 0
			for _, p in ipairs(list) do
				x0, x1 = math.min(x0, p.Position.X), math.max(x1, p.Position.X)
				z0, z1 = math.min(z0, p.Position.Z), math.max(z1, p.Position.Z)
				ys = ys + p.Position.Y
			end
			ys = ys / #list
			if (x1 - x0) < 60 and (z1 - z0) < 60 then
				for gx = x0 - 3, x1 + 3, 2 do
					for gz = z0 - 3, z1 + 3, 2 do cands[#cands + 1] = Vector3.new(gx, ys, gz) end
				end
			end
		end
		local best, bn, bd = nil, -1, nil
		-- the body is under the floor while it collects: measure from where it will really be (root = pile height - 1.2 + 3 - depth)
		local eff = Vector3.new(0, -(((Farm.Hide and not lootHideOff) and Farm.HideLoot or 0) - 1.8), 0)
		for _, c in ipairs(cands) do
			local n = 0
			for _, p in ipairs(list) do if (p.Position - (c + eff)).Magnitude <= REACH then n = n + 1 end end
			local d = (c - base).Magnitude
			if n > bn or (n == bn and d < bd) then best, bn, bd = c, n, d end
		end
		-- feet: the floor under that point (the piles lie on tables / the floor, a little above it)
		local feetY = best.Y - 1.2
		if bd > 3 then
			walk(Vector3.new(best.X, feetY, best.Z), ("%s: stand in the middle of %d pile(s)"):format(label, bn))
		end
		say(("%s: looting %d at once"):format(label, bn))
		local near = {}
		for _, p in ipairs(list) do if (p.Position - (best + eff)).Magnitude <= REACH then near[#near + 1] = p end end
		local c1 = Loot.Count
		Loot.MaxRounds = 1
		if Loot.Run(true) then
			task.wait(0.1)
			while Loot.Busy do check(); task.wait(0.1) end
		else
			task.wait(0.25)
		end
		Loot.MaxRounds = nil
		task.wait(0.15)
		local took = Loot.Count - c1
		flog(("%s: that stand-point took %d of %d"):format(label, took, #near))
		for _, p in ipairs(near) do
			-- a spot that took nothing at all: those piles cannot be had from here (or at all), do not come back to them
			if p:GetAttribute("Enabled") == true then skip[p] = (skip[p] or 0) + (took == 0 and 2 or 1) end
		end
		if took == 0 then
			-- nothing from the best spot: what is left is behind a door the server keeps shut (door rooms gave 0 from under the floor in the
			-- last run). Stop the pass here and let the door route have the time instead of 12 s per dead stand-point.
			local n = {}
			for _, p in ipairs(near) do n[#n + 1] = ("%s@%.0f,%.0f,%.0f"):format(p:GetFullName():sub(-34), p.Position.X, p.Position.Y, p.Position.Z) end
			flog(label .. ": unreachable from here: " .. table.concat(n, " | ", 1, math.min(#n, 4)))
			return not anyEnabled(folder)
		end
	end
	return not anyEnabled(folder)
end)
-- the game punches with the F key: its own handler plays the swing and only then tells the server, and the server only damages things for a
-- real swing (found with punch_probe in v0.16.5; a bare "hit" remote call does nothing: 8 punches, Health 48 -> 48 in the 1.8.1 run)
local VIM = game:GetService("VirtualInputManager")
-- Which input lands a punch is not certain: the plain hit remote was what punched in the recorded runs (5-7 punches opened a door when the
-- player stood close enough), the F key / a click go through the game's own swing. Remote first; punchNext() moves on to the next
-- method when a batch of punches changed nothing (the callers decide that from the door / register state).
local swingFlip = false
local punchIdx = 2 -- F key first: it opened both bank doors in the last runs, the bare hit remote changed nothing in 8 punches
local METHOD_NAMES = { "hit remote", "F key", "mouse click", "mouse1click", "E key", "swing + hit remote" }
-- only methods that never move or click the real mouse: the hit remote, the F key, swing + hit remote ("mouse click", "mouse1click" and
-- "E key" stay in METHOD_NAMES for the index but are never selected: they made the real mouse click all the time)
local PUNCH_ORDER = { 1, 2, 6 }
local function punchNext()
	local nxt = PUNCH_ORDER[1]
	for i, m in ipairs(PUNCH_ORDER) do if m == punchIdx then nxt = PUNCH_ORDER[i % #PUNCH_ORDER + 1] end end
	punchIdx = nxt
	flog("punch method -> " .. METHOD_NAMES[punchIdx])
end
local function punchKey()
	local ok, err = pcall(function()
		if punchIdx == 1 then
			fire("hit")
		elseif punchIdx == 2 then
			VIM:SendKeyEvent(true, Enum.KeyCode.F, false, game); task.wait(0.06); VIM:SendKeyEvent(false, Enum.KeyCode.F, false, game)
		elseif punchIdx == 3 then
			local cam = workspace.CurrentCamera
			local v = cam and cam.ViewportSize or Vector2.new(1280, 720)
			VIM:SendMouseButtonEvent(v.X * 0.3, v.Y * 0.45, 0, true, game, 0); task.wait(0.06); VIM:SendMouseButtonEvent(v.X * 0.3, v.Y * 0.45, 0, false, game, 0)
		elseif punchIdx == 6 then
			-- what the game's own F handler does, from the recording: the punch swing animation (Action priority, two of them alternating),
			-- then ~0.02 s later the empty hit call. The F key itself produced NO hit call at the registers (0 seen in 12 presses) and a bare
			-- hit call is ignored, so the swing is played here and the call follows it.
			local hmn = hum()
			local an = hmn and hmn:FindFirstChildOfClass("Animator")
			if not an then error("no Animator") end
			swingFlip = not swingFlip
			local a = Instance.new("Animation")
			a.AnimationId = swingFlip and "rbxassetid://9170506446" or "rbxassetid://9170509170"
			local tr = an:LoadAnimation(a)
			tr.Priority = Enum.AnimationPriority.Action
			tr:Play()
			task.wait(0.03)
			fire("hit")
			task.delay(0.6, function() pcall(function() tr:Stop(); tr:Destroy(); a:Destroy() end) end)
		elseif punchIdx == 4 then
			if mouse1click then mouse1click() else error("no mouse1click") end
		else
			VIM:SendKeyEvent(true, Enum.KeyCode.E, false, game); task.wait(0.06); VIM:SendKeyEvent(false, Enum.KeyCode.E, false, game)
		end
	end)
	if not ok then flog(("punch via %s failed: %s"):format(METHOD_NAMES[punchIdx], tostring(err))); punchNext() end
end
-- the point of `door` (a model or part) closest to `from`
local function nearestOn(door, from)
	local best, bd
	local list = door:IsA("BasePart") and { door } or {}
	for _, d in ipairs(door:GetDescendants()) do
		-- the register model also holds "<name> Shop" (ItemStore = Fuel Station, the E prompt): an interaction zone, not the register body
		if d:IsA("BasePart") and d:GetAttribute("ItemStore") == nil then list[#list + 1] = d end
	end
	for _, p in ipairs(list) do
		local rel = p.CFrame:PointToObjectSpace(from)
		local h = p.Size / 2
		local c = Vector3.new(math.clamp(rel.X, -h.X, h.X), math.clamp(rel.Y, -h.Y, h.Y), math.clamp(rel.Z, -h.Z, h.Z))
		local w = p.CFrame:PointToWorldSpace(c)
		local d = (w - from).Magnitude
		if not bd or d < bd then best, bd = w, d end
	end
	return best, bd
end
-- punch the bank's "Destroyable Door" nearest to `spot` until it reports Opened (measured: 5-7 punches ~0.5 s apart)
local function punchDoor(bank, spot, label)
	local door, dd
	for _, d in ipairs(bank:GetDescendants()) do
		if d.Name == "Destroyable Door" then
			local pt = nearestOn(d, spot)
			if pt then
				local dist = (pt - spot).Magnitude
				if not dd or dist < dd then door, dd = d, dist end
			end
		end
	end
	if door and door:GetAttribute("Opened") == true then return true end
	-- stand 1.5 st from the door's NEAREST SURFACE (the last runs stood 3.5 st from its centre: out of reach of the punch)
	local stand, face = spot, nil
	if door then
		local pt = nearestOn(door, spot)
		if pt then
			local flat = Vector3.new(spot.X - pt.X, 0, spot.Z - pt.Z)
			if flat.Magnitude < 0.1 then flat = Vector3.new(0, 0, 1) end
			stand = Vector3.new(pt.X, spot.Y, pt.Z) + flat.Unit * 1.5
			face = pt
		end
	end
	pcall(function() local h = hum(); if h then h:UnequipTools() end end)
	walk(stand - Vector3.new(0, 3, 0), label .. ": to the door", 75, true)
	if not door then flog(label .. ": door not found, punching anyway") end
	do
		local mp = hrp()
		local gap
		if door then local _, g = nearestOn(door, mp and mp.Position or stand); gap = g end
		flog(("%s: standing %.1f st from the door's surface (door %s)"):format(label, gap or -1, door and door:GetFullName() or "?"))
	end
	say(label .. ": breaking the door")
	local fails = 0
	for n = 1, 24 do
		check()
		if face and pin then
			local look = Vector3.new(face.X - pin.Position.X, 0, face.Z - pin.Position.Z)
			if look.Magnitude > 0.1 then pin = CFrame.lookAt(pin.Position, pin.Position + look.Unit); Farm.Face = pin.LookVector end
		end
		punchKey()
		task.wait(0.5)
		if door and door:GetAttribute("Opened") == true then flog(("%s: door open after %d punches (%s)"):format(label, n, METHOD_NAMES[punchIdx])); return true end
		fails = fails + 1
		if fails >= 8 then fails = 0; punchNext() end -- 8 punches changed nothing: try the next input method
	end
	flog(label .. ": door still shut after 24 punches")
	return door == nil
end

JOBS.bank = { name = "Bank · vault", run = function()
	if not seated() then enterCar() end
	fly(ground(ROUTE.bankCar, 6), "Bank")
	local bank = waitPath(6, "Robberies", "BankRobbery")
	if not bank then error("bank not loaded", 0) end
	do
		-- the plan was made from far away, where the vault is not loaded yet (it said "not loaded" and the run threw a bomb at a bank that was
		-- on cooldown). Now it is loaded: the vault's Enabled flag and the two indicator lights (green on = can be robbed, red on = locked)
		local t0 = os.clock()
		while not bank:FindFirstChild("VaultDoor") and os.clock() - t0 < 3 do task.wait(0.2) end
		local g = bank:FindFirstChild("LightGreen")
		local gl = g and g:FindFirstChildWhichIsA("Light")
		local rd = bank:FindFirstChild("LightRed")
		local rl = rd and rd:FindFirstChildWhichIsA("Light")
		local vd = bank:FindFirstChild("VaultDoor")
		flog(("Bank: arrived, vault Enabled=%s Opened=%s, green light %s, red light %s"):format(tostring(vd and vd:GetAttribute("Enabled")), tostring(vd and vd:GetAttribute("Opened")),
			gl and tostring(gl.Enabled) or "none", rl and tostring(rl.Enabled) or "none"))
		local locked = (rl and rl.Enabled and not (gl and gl.Enabled)) or (vd and vd:GetAttribute("Enabled") == false)
		if locked then
			flog("Bank: locked / already robbed on this server: skipping it, no bomb thrown")
			return
		end
	end
	leaveCar()
	route(ROUTE.bankIn, "Bank: to the vault (their route)", 75, true)
	local vaultDoor = bank:FindFirstChild("VaultDoor")
	local errMsg
	if not (vaultDoor and vaultDoor:GetAttribute("Opened") == true) then
		throwBomb(ROUTE.bankBomb, "Bank")
		walkCover(ROUTE.bankCover, ROUTE.bankBomb, "Bank", "Bank: out of the blast", 1.3) -- recorded: 1.05 s; 0.77 s did nothing (first call dead, the second one 8 s later blew)
		detonate(function()
			vaultDoor = vaultDoor or bank:FindFirstChild("VaultDoor")
			return vaultDoor ~= nil and vaultDoor:GetAttribute("Opened") == true
		end, "Bank")
		local t = os.clock()
		while not (vaultDoor and vaultDoor:GetAttribute("Opened") == true) and os.clock() - t < 8 do
			check(); task.wait(0.1)
			vaultDoor = vaultDoor or bank:FindFirstChild("VaultDoor")
		end
		if not (vaultDoor and vaultDoor:GetAttribute("Opened") == true) and not waitLoot(bank, 6) then bombProbe(ROUTE.bankBomb, "Bank"); errMsg = "the vault did not open (cooldown?)" end
	end
	if not errMsg then
		waitLoot(bank, 8)
		-- their loot: down the corridor and stand on the last stop (they pick up from there for ~6 s), then back out. The whole thing
		-- (blast -> in the car) took them 17 s; the police arrive while you stand in the bank, so it is time-boxed the same way
		local tBlast = os.clock()
		route(ROUTE.bankLootIn, "Bank: to the loot (their route)", 75, true)
		lootHere(bank, "Bank", 5.7) -- they stood here 5.7 s (17.04-22.76 s of the spy run); only piles within 10 st: starting all 23 at once got 3
		-- the rest lies behind the two "Destroyable Door"s (the earlier recorded big run punched them): F-key punches, then loot stops in each room.
		-- time-boxed: the police come while you stand in the bank
		local function lootStops(list, label)
			local misses = 0
			for _, p in ipairs(list) do
				if os.clock() - tBlast > 60 or not anyEnabled(bank) then return end
				walk(p - Vector3.new(0, 3, 0), label .. ": loot stop", 75, true)
				local got = lootHere(bank, label, 2.6)
				flog(("%s: that stop picked up %d"):format(label, got or 0))
				if (got or 0) == 0 then
					misses = misses + 1
					if misses >= 2 then flog(label .. ": nothing more to take here, moving on"); return end
				end
			end
		end
		-- UNDER THE FLOOR: stand beneath the piles (the pickup only checks the distance, not walls), room by room, so the two doors never have to be
		-- broken. What it cannot reach is left to the door route below.
		if anyEnabled(bank) and os.clock() - tBlast < 40 then
			flog("Bank: collecting the rest from under the floor")
			local okU, eU = pcall(lootNear, bank, "Bank", 30)
			if not okU then
				if eU == Stop or eU == Dead then error(eU, 0) end
				flog("Bank: under-floor pass failed: " .. tostring(eU))
			end
			flog(("Bank: piles left after the under-floor pass: %s"):format(tostring(anyEnabled(bank))))
		end
		if anyEnabled(bank) and os.clock() - tBlast < 55 then
			local open1 = punchDoor(bank, ROUTE.bankDoor1, "Bank door 1")
			if open1 then lootStops(ROUTE.bankDoor1Loot, "Bank door 1") end
			if anyEnabled(bank) and os.clock() - tBlast < 70 then
				walk(ROUTE.bankDoor1Back - Vector3.new(0, 3, 0), "Bank: back to the vault", 75, true)
				local open2 = punchDoor(bank, ROUTE.bankDoor2, "Bank door 2")
				if open2 then lootStops(ROUTE.bankDoor2Loot, "Bank door 2") end
			end
		end
		route(ROUTE.bankLootOut, "Bank: out of the vault (their route)", 75, true)
	end
	route(ROUTE.bankOut, "Bank: back to the car (their route)", 75, true)
	enterCar()
	if errMsg then error(errMsg, 0) end
end }
JOBS.club = { name = "Club · safe", run = function()
	if not seated() then enterCar() end
	fly(ground(ROUTE.clubCar, 6), "Club")
	local club = waitPath(6, "Robberies", "Club Robbery", "Club")
	if not club then error("club not loaded", 0) end
	do
		-- the plan was made from far away where the club is not loaded ("Club: not loaded" counted as ready: a bomb was bought, thrown and
		-- blown at a safe somebody else had already robbed). It is loaded now: look before anything is thrown.
		local a = {}
		for k, v in pairs(club:GetAttributes()) do if type(v) ~= "string" or #v < 40 then a[#a + 1] = k .. "=" .. tostring(v) end end
		table.sort(a)
		flog("Club: arrived, safe " .. table.concat(a, ","))
		if robbedState("Robberies", "Club Robbery", "Club") == true or club:GetAttribute("Destroyed") == true or club:GetAttribute("Opened") == true then
			flog("Club: already robbed on this server: skipping it, no bomb thrown")
			return
		end
	end
	leaveCar()
	local errMsg
	route(ROUTE.clubIn, "Club: to the safe")
	if not anyEnabled(club) then
		throwBomb(ROUTE.clubBomb, "Club")
		walkCover(ROUTE.clubCover, ROUTE.clubBomb, "Club", "Club: out of the blast", 0.3) -- recorded: 0.24 s
		detonate(function() return club:GetAttribute("Opened") == true or anyEnabled(club) end, "Club")
		if not waitLoot(club, 8) then bombProbe(ROUTE.clubBomb, "Club"); errMsg = "the club safe did not open (cooldown?)" end
	end
	if not errMsg then
		walk(ROUTE.clubLoot - Vector3.new(0, 3, 0), "Club: to the loot")
		lootAll(club, "Club")
	end
	route(ROUTE.clubOut, "Club: back to the car")
	enterCar()
	if errMsg then error(errMsg, 0) end
end }

-- CASH REGISTERS (everything tagged "Cash Register": gas stations, shops). Read from the game: each one carries Health / MaxHealth (48),
-- HitTimeout, MoneyDropAmount and TimedOut (true while it is on its ~9 min cooldown). Robbing = punching it (the same "hit" call as the bank
-- doors) until it breaks, then picking up the money it drops. NOT measured with a spy yet: the punch count and the drop pickup are untested.
local function registerPos(r)
	if r:IsA("Model") then return r:GetPivot().Position end
	if r:IsA("BasePart") then return r.Position end
	local p = r:FindFirstChildWhichIsA("BasePart", true)
	return p and p.Position
end
local function registerKey(r)
	local p = registerPos(r)
	return "reg:" .. (p and ("%d,%d,%d"):format(p.X, p.Y, p.Z) or r:GetFullName())
end
-- an open, flat spot 28-46 st from `pos` with the sky above it, at the register's height: where the car is put down
local function carSpot(pos)
	for _, rad in ipairs({ 28, 36, 46 }) do
		for i = 0, 15 do
			local a = i / 16 * math.pi * 2
			local p = pos + Vector3.new(math.cos(a) * rad, 0, math.sin(a) * rad)
			local hit = workspace:Raycast(p + Vector3.new(0, 40, 0), Vector3.new(0, -80, 0), rayParams())
			if hit and math.abs(hit.Position.Y - pos.Y) < 4 and hit.Normal.Y > 0.95 then
				local up = workspace:Raycast(hit.Position + Vector3.new(0, 2, 0), Vector3.new(0, 40, 0), rayParams())
				if not up then return hit.Position end
			end
		end
	end
	flog("Register: no open ground near it, landing at the register")
	return ground(pos, 6)
end
local function registerList()
	local out = {}
	local me = (pin and pin.Position) or (hrp() and hrp().Position)
	local cands, seenR = {}, {}
	local function addAll(tag)
		for _, r in ipairs(CS:GetTagged(tag)) do if not seenR[r] then seenR[r] = true; cands[#cands + 1] = r end end
	end
	addAll("Cash Register")
	-- ATMs: nothing is known about them yet (no recording), so anything carrying a tag with "atm" in its name is tried like a register
	local okT, tags = pcall(function() return CS:GetAllTags() end)
	if okT and type(tags) == "table" then
		for _, tg in ipairs(tags) do if type(tg) == "string" and tg:lower():find("atm", 1, true) then addAll(tg) end end
	end
	for _, r in ipairs(cands) do
		local p = registerPos(r)
		if p and p.Y > -3 and r:GetAttribute("TimedOut") ~= true and (r:GetAttribute("Health") or 1) > 0 and not coolActive(registerKey(r)) then
			out[#out + 1] = { inst = r, pos = p, d = me and (p - me).Magnitude or 0 }
		end
	end
	table.sort(out, function(a, b) return a.d < b.d end)
	return out
end
local function lootDrops(secs)
	local t = os.clock()
	while os.clock() - t < secs do
		check()
		if Loot.Run(true) then
			task.wait(0.1)
			while Loot.Busy do check(); task.wait(0.1) end
		else
			task.wait(0.3)
		end
	end
end
-- standing spots on the FLOOR around a register (it sits on a counter: the generic spot finder found nothing and put the character INSIDE
-- it, 0.3 st away, where no punch can land). Same idea as the old working farm: rings of 2.4-6 st, a ray down from above the counter, keep
-- points whose floor is at the level we came in on, nearest first, at most 3 from clearly different directions. Returns FEET positions.
local function registerSpots(pos, floorY, reg)
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local ex = {}
	if char() then ex[#ex + 1] = char() end
	if workspace:FindFirstChild("Vehicles") then ex[#ex + 1] = workspace.Vehicles end
	-- the invisible shop zone inside the register model must not count as "the register" or block the line of sight
	if reg then for _, d in ipairs(reg:GetDescendants()) do if d:IsA("BasePart") and d:GetAttribute("ItemStore") ~= nil then ex[#ex + 1] = d end end end
	rp.FilterDescendantsInstances = ex
	local cand = {}
	local los, nolos = 0, 0
	-- THE RECORDED PUNCH STOOD EXACTLY IN LINE WITH THE REGISTER (0.1 st sideways, 2.4 st out): the punch is probably only taken from in front of
	-- it. Ring spots at any angle (what every run so far used) are mostly diagonal or at its back. So the four axis spots of its body come
	-- first: front, back, left, right, 2.4 st out, floor level, with a clear line to it.
	local axisOut, axisNames = {}, {}
	if reg then
		local body = reg:FindFirstChild("Body", true)
		if not (body and body:IsA("BasePart")) then
			for _, d in ipairs(reg:GetDescendants()) do if d:IsA("BasePart") and d:GetAttribute("ItemStore") == nil then body = d; break end end
		end
		if body then
			local lk, rt = body.CFrame.LookVector, body.CFrame.RightVector
			local axes = {
				{ "front", Vector3.new(lk.X, 0, lk.Z) }, { "back", Vector3.new(-lk.X, 0, -lk.Z) },
				{ "right", Vector3.new(rt.X, 0, rt.Z) }, { "left", Vector3.new(-rt.X, 0, -rt.Z) },
			}
			for _, ax in ipairs(axes) do
				if ax[2].Magnitude > 0.3 then
					local d = ax[2].Unit
					for _, rad in ipairs({ 2.4, 2.8, 2.0 }) do
						local x, z = pos.X + d.X * rad, pos.Z + d.Z * rad
						local res = workspace:Raycast(Vector3.new(x, pos.Y + 3, z), Vector3.new(0, -14, 0), rp)
						if res and res.Normal.Y > 0.7 and math.abs(res.Position.Y - floorY) < 2.2 then
							local hp = res.Position + Vector3.new(0, 3, 0)
							local dir = pos - hp
							local hit2 = workspace:Raycast(hp, dir.Unit * (dir.Magnitude + 1.5), rp)
							if hit2 and hit2.Instance:IsDescendantOf(reg) then
								axisOut[#axisOut + 1] = res.Position; axisNames[#axisNames + 1] = ax[1] .. " " .. rad
								break
							end
						end
					end
				end
			end
		end
		flog(("Register: in-line spots with a clear line: %s"):format(#axisNames > 0 and table.concat(axisNames, ", ") or "none"))
	end
	for _, r in ipairs({ 2.2, 2.6, 3.0, 3.6, 4.5 }) do
		for k = 0, 15 do
			local a = k * math.pi / 8
			local x, z = pos.X + math.cos(a) * r, pos.Z + math.sin(a) * r
			local res = workspace:Raycast(Vector3.new(x, pos.Y + 3, z), Vector3.new(0, -14, 0), rp)
			if res and res.Normal.Y > 0.7 and math.abs(res.Position.Y - floorY) < 2.2 then
				local ok = true
				if reg then
					-- the recorded punch was thrown from the FLOOR at 2.4 st with a clear line to the register (root part ~0.5 st under its centre).
					-- A spot with the counter between you and it (the customer side) or inside it hits nothing: only spots that SEE it count.
					local hp = res.Position + Vector3.new(0, 3, 0)
					local dir = pos - hp
					local hit2 = workspace:Raycast(hp, dir.Unit * (dir.Magnitude + 1.5), rp)
					ok = hit2 ~= nil and hit2.Instance:IsDescendantOf(reg)
					if ok then los = los + 1 else nolos = nolos + 1 end
				end
				if ok then cand[#cand + 1] = { p = res.Position, r = r, a = a } end
			end
		end
	end
	table.sort(cand, function(u, v) if u.r ~= v.r then return u.r < v.r end return u.a < v.a end)
	if reg then flog(("Register: %d floor spot(s) with a clear line to it, %d blocked"):format(los, nolos)) end
	local out, used = {}, {}
	for _, c in ipairs(cand) do
		local ok = true
		for _, a2 in ipairs(used) do
			if math.abs((c.a - a2 + math.pi) % (2 * math.pi) - math.pi) < 1.2 then ok = false; break end
		end
		if ok then out[#out + 1] = c.p; used[#used + 1] = c.a end
		if #out >= 2 then break end
	end
	local all = {}
	for _, v in ipairs(axisOut) do all[#all + 1] = v end
	for _, v in ipairs(out) do all[#all + 1] = v end
	return all
end
local function robRegister(entry)
	local r, pos = entry.inst, entry.pos
	if not seated() then enterCar() end
	-- the car lands on open ground well away from the building (landing next to / on it threw the car about and it fell under the map)
	local carAt = carSpot(pos)
	fly(carAt, "Register")
	leaveCar()
	local part = r:IsA("BasePart") and r or r:FindFirstChildWhichIsA("BasePart", true)
	pcall(function() local h = hum(); if h then h:UnequipTools() end end) -- empty hands, like the old working version
	flog(("Register: attrs %s"):format((function()
		local t = {}
		for k, v in pairs(r:GetAttributes()) do t[#t + 1] = k .. "=" .. tostring(v) end
		table.sort(t)
		return table.concat(t, ",")
	end)()))
	local h0 = r:GetAttribute("Health")
	local landed = false
	punchIdx = 6 -- swing animation + hit call first (see punchKey)
	local camWas
	-- up to three floor spots on different sides: the game needs a clear swing at it
	local spots = registerSpots(pos, carAt.Y, r)
	flog(("Register: %d floor spot(s) around it (floor y %.1f, register y %.1f)"):format(#spots, carAt.Y, pos.Y))
	if #spots == 0 then spots = { part and standNear(part, 3.2, r) or (pos - Vector3.new(0, 3, 0)) } end
	-- THE DOORS WERE PUNCHED FROM 1.5 st OF THEIR SURFACE; the register is on a counter, so stand ON the counter top that close to its
	-- nearest surface (the floor spots are 4-7 st from it in 3D and every method changed nothing from there). Counter spots first.
	local targets = {}
	do
		local bottom = 1e9
		for _, d in ipairs(r:GetDescendants()) do
			if d:IsA("BasePart") and d:GetAttribute("ItemStore") == nil then bottom = math.min(bottom, d.Position.Y - d.Size.Y / 2) end
		end
		if bottom > 1e8 then bottom = pos.Y - 1 end
		for _, f in ipairs(spots) do targets[#targets + 1] = { feet = f, face = pos, tag = "floor" } end
		for fi, f in ipairs(spots) do
			local pt = fi <= 2 and nearestOn(r, Vector3.new(f.X, pos.Y, f.Z)) or nil
			if pt then
				local flat = Vector3.new(f.X - pt.X, 0, f.Z - pt.Z)
				if flat.Magnitude < 0.1 then flat = Vector3.new(0, 0, 1) end
				-- the punch comes from the torso, so the ROOT PART sits at the register's own height (feet below the counter top, the body is pinned there)
					targets[#targets + 1] = { feet = Vector3.new(pt.X, bottom + 1.0 - 3, pt.Z) + flat.Unit * 1.5, face = pt, tag = "counter" }
			end
		end
	end
	for i, tg in ipairs(targets) do
		check()
		walk(tg.feet, ("Register: to the register (%s spot %d)"):format(tg.tag, i), 75, true)
		task.wait(0.3)
		local mp = hrp()
		if pin then
			local look = Vector3.new(tg.face.X - pin.Position.X, 0, tg.face.Z - pin.Position.Z)
			if look.Magnitude > 0.1 then pin = CFrame.lookAt(pin.Position, pin.Position + look.Unit); Farm.Face = pin.LookVector end
		end
		flog(("Register: side %d, %.1f st from it (flat %.1f), Health=%s"):format(i, mp and (mp.Position - pos).Magnitude or -1, mp and Vector3.new(mp.Position.X - pos.X, 0, mp.Position.Z - pos.Z).Magnitude or -1, tostring(r:GetAttribute("Health"))))
		pcall(function()
			local cam = workspace.CurrentCamera
			if cam and mp then
				camWas = camWas or cam.CameraType
				cam.CameraType = Enum.CameraType.Scriptable
				-- behind and above the body, not at its head (the body stands inside the counter: the camera was inside the mesh)
				local lk = Vector3.new(tg.face.X - mp.Position.X, 0, tg.face.Z - mp.Position.Z)
				lk = lk.Magnitude > 0.1 and lk.Unit or Vector3.new(0, 0, 1)
				cam.CFrame = CFrame.lookAt(mp.Position - lk * 7 + Vector3.new(0, 3.5, 0), tg.face)
			end
		end)
		do
			local _, sg = nearestOn(r, mp and mp.Position or tg.feet)
			flog(("Register: %s spot, %.1f st from its surface"):format(tg.tag, sg or -1))
		end
		local hits0 = Farm.HitCount or 0
		for n = 1, 8 do -- 8 hits of 6 break the 48 hp register; the recorded punches came every 0.63 s
			check()
			punchKey()
			task.wait(0.63)
			if (r:GetAttribute("Health") or h0 or 0) < (h0 or 1e9) or r:GetAttribute("TimedOut") == true then landed = true; break end
		end
		flog(("Register: side %d -> Health %s (was %s), landed=%s, method %s, game hit calls seen: %d"):format(i, tostring(r:GetAttribute("Health")), tostring(h0), tostring(landed), METHOD_NAMES[punchIdx], (Farm.HitCount or 0) - hits0))
		if landed then break end
		punchNext()
	end
	local broke = false
	if landed then
		say("Register: breaking it")
		local t0 = os.clock()
		while os.clock() - t0 < 20 and r:GetAttribute("TimedOut") ~= true and (r:GetAttribute("Health") or 1) > 0 do
			check()
			punchKey()
			task.wait(0.62)
		end
		broke = r:GetAttribute("TimedOut") == true or (r:GetAttribute("Health") or 1) <= 0
		flog(("Register: %s after %.1f s (Health=%s)"):format(broke and "broken" or "NOT broken", os.clock() - t0, tostring(r:GetAttribute("Health"))))
	else
		flog("Register: the punches do not hurt it (closed?), moving on")
	end
	pcall(function() if camWas and workspace.CurrentCamera then workspace.CurrentCamera.CameraType = Enum.CameraType.Custom end end)
	coolMark(registerKey(r)) -- tried once: not again this server for 10 min whatever happened
	task.wait(0.6)
	lootDrops(broke and 5 or 1)
	enterCar()
end
JOBS.registers = { name = "Cash registers", run = function()
	local done, t0 = 0, os.clock()
	local errs = {}
	while done < 15 and os.clock() - t0 < 420 do
		check()
		local list = registerList()
		if #list == 0 then break end
		local ok, err = pcall(robRegister, list[1])
		if not ok then
			if err == Stop or err == Dead then error(err, 0) end
			flog("register failed: " .. tostring(err))
			coolMark(registerKey(list[1].inst))
			errs[#errs + 1] = tostring(err)
			if not seated() then
				local ok2, e2 = pcall(enterCar)
				if not ok2 then
					if e2 == Stop or e2 == Dead then error(e2, 0) end
					error("stuck: " .. tostring(e2), 0)
				end
			end
		end
		done = done + 1
	end
	flog(("registers: %d tried"):format(done))
	if done == 0 then return "skip" end
end }

local function nearestDealer()
	local root = path("Spawned", "Dealer")
	local h = hrp()
	if not (root and h) then return nil end
	local best, bd
	for _, d in ipairs(root:GetDescendants()) do
		-- one dealer entry sits ~20 studs UNDER the map (the car was flown down there and got stuck): never a target
		if d:IsA("BasePart") and d:GetAttribute("ItemStore") == "Dealer" and d.Position.Y > -3 then
			local dd = (d.Position - h.Position).Magnitude
			if not bd or dd < bd then best, bd = d, dd end
		end
	end
	return best
end
-- SHOP DISCOVERY -------------------------------------------------------------------------------------------------------------
-- 1) open the dealer and press the game's own Bomb / Buy buttons (their real click handlers): the game sends the true buy call,
--    the learner above records its remote + arguments.
-- 2) if the shop UI is something else: read the game's code for remote names that sit next to shop words, and try each one at the
--    dealer, keeping the one after which a bomb really shows up in the inventory.
local function shown(g)
	local cur = g
	while cur and cur:IsA("GuiObject") do
		if not cur.Visible then return false end
		cur = cur.Parent
	end
	return not (cur and cur:IsA("ScreenGui") and not cur.Enabled)
end
local function textOf(b)
	local t = (b:IsA("TextButton") and b.Text) or ""
	for _, d in ipairs(b:GetDescendants()) do
		if d:IsA("TextLabel") or d:IsA("TextButton") then t = t .. " " .. d.Text end
	end
	return t:lower()
end
local function buttons(words)
	local pg = lp:FindFirstChildOfClass("PlayerGui")
	local out = {}
	if not pg then return out end
	for _, b in ipairs(pg:GetDescendants()) do
		if b:IsA("GuiButton") and shown(b) then
			local t = textOf(b)
			for _, w in ipairs(words) do
				if t:find(w, 1, true) then out[#out + 1] = b; break end
			end
		end
	end
	return out
end
local function click(b)
	local done = false
	if getconnections then
		for _, ev in ipairs({ b.MouseButton1Down, b.MouseButton1Click, b.Activated, b.MouseButton1Up }) do
			local ok, list = pcall(getconnections, ev)
			if ok and list then
				for _, c in ipairs(list) do pcall(function() c:Fire() end); done = true end
			end
		end
	end
	if not done then
		pcall(function()
			local vim = game:GetService("VirtualInputManager")
			local p = b.AbsolutePosition + b.AbsoluteSize / 2 + game:GetService("GuiService"):GetGuiInset()
			vim:SendMouseButtonEvent(p.X, p.Y, 0, true, game, 0)
			task.wait(0.05)
			vim:SendMouseButtonEvent(p.X, p.Y, 0, false, game, 0)
		end)
	end
end
local function closeShop()
	for _, b in ipairs(buttons({ "close", "schließen", "×", "x" })) do
		if textOf(b):gsub("%s", "") == "x" or textOf(b):find("close", 1, true) or textOf(b):find("schlie", 1, true) or textOf(b):find("×", 1, true) then click(b) end
	end
end
-- open the dealer's shop: through the interact remote when the dealer id is known, else hold E like a player
local function openShop(d)
	if not ID.dealer then scanIds() end
	if ID.dealer then
		interact(d, "dealer", "start")
		task.wait(0.3)
		interact(d, "dealer", "stop")
	else
		pcall(function()
			local vim = game:GetService("VirtualInputManager")
			vim:SendKeyEvent(true, Enum.KeyCode.E, false, game)
			task.wait(1.2)
			vim:SendKeyEvent(false, Enum.KeyCode.E, false, game)
		end)
	end
	task.wait(0.6)
end
local function shopCandidates()
	local out, seen = {}, {}
	if type(getgc) ~= "function" or not (debug and type(debug.getconstants) == "function") then return out end
	pcall(function()
		local gc = getgc(false)
		for i = 1, #gc do
			local f = gc[i]
			if type(f) == "function" then
				local ok, cs = pcall(debug.getconstants, f)
				if ok and type(cs) == "table" then
					local guids, shop = {}, false
					for _, c in pairs(cs) do
						if type(c) == "string" then
							if #c == 36 and c:match("^%x+%-%x+%-%x+%-%x+%-%x+$") then guids[#guids + 1] = c
							else
								local l = c:lower()
								if l == "dealer" or l:find("purchase") or l:find("buyitem") or l == "buy" or l:find("itemstore") or l:find("shop") then shop = true end
							end
						end
					end
					if shop then
						for _, g in ipairs(guids) do
							if not seen[g] and g ~= R.interact and g ~= R.bomb and g ~= R.box and g ~= R.submit then
								seen[g] = true
								out[#out + 1] = g
							end
						end
					end
				end
			end
			if i % 4000 == 0 then task.wait() end
		end
	end)
	return out
end
-- a buy worked when a bomb shows up or the money goes down
local function waitBought(bombs0, cash0, secs)
	local t = os.clock()
	while os.clock() - t < secs do
		if bombCount() > bombs0 then return true end
		local m = money()
		if cash0 and m and m < cash0 then return true end
		task.wait(0.1)
	end
	return false
end
-- returns true once the buy call is known (and one bomb was bought finding it)
local function discoverBuy(d)
	say("Dealer: finding the shop call")
	local before = bombCount()
	Farm.Shopping = true
	local ok = pcall(function()
		openShop(d)
		for _ = 1, 2 do
			if remote("buy") then break end
			local items = buttons({ "bomb", "bombe" })
			flog(("shop ui: %d bomb button(s)"):format(#items))
			for _, b in ipairs(items) do click(b); task.wait(0.25) end
			task.wait(0.3)
			for _, b in ipairs(buttons({ "buy", "kaufen", "purchase" })) do click(b); task.wait(0.25) end
			task.wait(0.8)
		end
	end)
	Farm.Shopping = false
	if ok and remote("buy") then flog("shop call learned from the game's own button: " .. R.buy); return true end
	-- fallback: try what the code suggests, keep what really buys. Only remotes in the same folder as the interact remote: the game
	-- keeps a second folder of look-alike remotes, and firing those is pointless at best.
	local home = remote("interact") and remote("interact").Parent
	local cands = shopCandidates()
	local list = {}
	for _, g in ipairs(cands) do
		local r = home and home:FindFirstChild(g)
		if r and r:IsA("RemoteEvent") then list[#list + 1] = r end
	end
	flog(("shop ui gave nothing; %d candidate(s) from the code, %d in %s"):format(#cands, #list, home and home.Name or "?"))
	flog(("before: bombs %d, money %s"):format(bombCount(), tostring(money())))
	for _, r in ipairs(list) do
		check()
		local b0, c0 = bombCount(), money()
		selfFire = true
		pcall(r.FireServer, r, "Bomb", "Dealer")
		selfFire = false
		if waitBought(b0, c0, 1.5) then
			flog(("bought with %s (bombs %d, money %s)"):format(r.Name, bombCount(), tostring(money())))
			BUY_ARGS = { "Bomb", "Dealer" }
			learn("buy", r.Name)
			return true
		end
	end
	-- nothing measurable (no money / inventory data): a single candidate is the shop call
	if #list == 1 and money() == nil then
		flog("cannot measure the buy, taking the only candidate " .. list[1].Name)
		BUY_ARGS = { "Bomb", "Dealer" }
		learn("buy", list[1].Name)
		return true
	end
	return false
end

JOBS.buy = { name = "Dealer · bombs", run = function(need)
	local d = nearestDealer()
	if not d then error("no dealer is loaded near you", 0) end
	fly(ground(d.Position + d.CFrame.LookVector * 10), "Dealer")
	leaveCar()
	walk(ground(d.Position + d.CFrame.LookVector * 4, 6), "Dealer: walking up")
	local start = bombCount()
	if not remote("buy") and not discoverBuy(d) then
		closeShop()
		error("could not find the shop call (send me the Logs tab)", 0)
	end
	if not ID.dealer then openShop(d) end
	if ID.dealer then interact(d, "dealer", "stop"); task.wait(0.4) end
	local bought, misses = 0, 0
	while bought < need and misses < 2 do
		check()
		say(("Dealer: buying bombs (%d/%d)"):format(bought, need))
		local c0, m0 = bombCount(), money()
		fire("buy", table.unpack(BUY_ARGS))
		local t, got = os.clock(), false
		while os.clock() - t < 2 do
			local m = money()
			if bombCount() > c0 or (m0 and m and m < m0) then got = true; break end
			task.wait(0.1)
		end
		if got then bought = bought + 1; misses = 0; Farm.BoughtAt = os.clock(); task.wait(0.3) else misses = misses + 1 end
	end
	if ID.dealer then interact(d, "dealer", "cancel") end
	closeShop()
	flog(("bombs %d -> %d"):format(start, bombCount()))
	if bought < need then notify(("Dealer: only got %d of %d bombs (money?)"):format(bought, need), "warn") end
	enterCar()
end }

-- SELL: the recorded farm drives up to a dealer and stays in the car; the gold is sold within ~1 s of being next to it, and it
-- tops bombs up from the seat with the buy call. Two dealer stops were recorded; any other dealer gets a spot in front of it.
local DEALER_STOPS = {
	{ near = V(-1404.4, 3.4, 3184.9), land = V(-1404.6, 3.4, 3150.6), slide = V(-1404.4, 3.4, 3184.9) },
	{ near = V(-996.8, 2.6, 2847.4), land = V(-996.8, 2.6, 2847.4) },
	{ near = V(-1414.8, 5.6, 3376.1), land = V(-1414.8, 5.6, 3376.1) }, -- sold + bought here in a clean 116 s run (07:16 spy)
	{ near = V(-665.0, 3.2, 3238.5), land = V(-665.0, 3.2, 3238.5) }, -- the same run sold here after the jeweler
	{ near = V(-517.5, 3.2, 3818.1), land = V(-517.5, 3.2, 3818.1) }, -- the jeweler's nearest; sold from here 1 s after landing
}
local function slideCar(to)
	local m = car()
	if not m then return end
	local from = m:GetPivot().Position
	local rot = levelYaw(m:GetPivot())
	for i = 1, 3 do
		holdCar = CFrame.new(from:Lerp(to, i / 3)) * rot
		task.wait(0.1)
	end
	task.wait(0.1)
	holdCar = nil
	for _, p in ipairs(partsOf(m)) do p.AssemblyLinearVelocity = ZERO; p.AssemblyAngularVelocity = ZERO end
end
JOBS.sell = { name = "Dealer · sell gold", run = function(bombsWanted)
	local gold = goldCount() + countItem("jewelry")
	local needBombs = math.max(0, (bombsWanted or 0) - bombCount())
	if gold < 1 and needBombs < 1 then flog("sell: no gold or jewelry on you, nothing to buy"); return "skip" end
	if not seated() then enterCar() end
	-- only the recorded stops are known to sell (the buy-only dealer at -1503,3667 sold nothing): nearest stop to the car
	local stop, sd
	do
		local m0 = car()
		local from = m0 and m0:GetPivot().Position or (hrp() and hrp().Position)
		for _, st in ipairs(DEALER_STOPS) do
			local dd = from and (st.near - from).Magnitude or 0
			if not sd or dd < sd then stop, sd = st, dd end
		end
	end
	fly(ground(stop.land, 6), "Dealer")
	task.wait(0.3)
	if stop.slide then slideCar(ground(stop.slide, 6) + Vector3.new(0, 1, 0)) end
	local cash0 = money()
	if gold > 0 then
		say(("Dealer: selling %d gold / jewelry"):format(gold))
		task.wait(0.6) -- the recorded farm sells ~1 s after landing
		local function left() return goldCount() + countItem("jewelry") end
		for _ = 1, 3 do
			check()
			if countItem("gold") > 0 then fire("sell", "Gold", "Dealer") end
			task.wait(0.05)
			if countItem("jewelry") > 0 then fire("sell", "Jewelry", "Dealer") end
			local t = os.clock()
			while left() > 0 and os.clock() - t < 1.5 do check(); task.wait(0.1) end
			if left() == 0 then break end
		end
		flog(("sell: gold+jewelry %d -> %d, money %s -> %s"):format(gold, left(), tostring(cash0), tostring(money())))
		if left() > 0 then notify(("Dealer: %d item(s) did not sell (send me feyzi_farm_log.txt)"):format(left()), "warn") end
	end
	-- one buy at a time, and only the next one after the server answered (bomb count up or money down); a bomb is 1125
	local b0, bought, misses, cashSeen = bombCount(), 0, 0, false
	while bought < needBombs and misses < 3 do
		check()
		say(("Dealer: buying bombs (%d/%d)"):format(bought, needBombs))
		local c0, m0 = bombCount(), money()
		fire("buy", table.unpack(BUY_ARGS))
		local t, got = os.clock(), false
		while os.clock() - t < 2 do
			local m = money()
			if bombCount() > c0 or (m0 and m and m < m0) then got = true; if m0 and m and m < m0 then cashSeen = true end; break end
			task.wait(0.1)
		end
		if got then bought = bought + 1; misses = 0; Farm.BoughtAt = os.clock(); task.wait(0.3) else misses = misses + 1; task.wait(1.2) end
	end
	if needBombs > 0 then flog(("sell stop: bought %d of %d (count %d -> %d, money %s)"):format(bought, needBombs, b0, bombCount(), tostring(money()))) end
	if bought == 0 and needBombs > 0 and not cashSeen then
		-- the buy from the seat did nothing: get out and buy at the counter (finds the shop call by itself)
		flog("buy from the car did not add bombs, buying on foot")
		if not seated() then enterCar() end
		local ok, e = pcall(JOBS.buy.run, needBombs - (bombCount() - b0))
		if not ok then if e == Stop or e == Dead then error(e, 0) end; flog("on-foot buy: " .. tostring(e)) end
		if not seated() then enterCar() end
		return
	end
	if stop and stop.slide then slideCar(ground(stop.land, 6) + Vector3.new(0, 1, 0)) end
end }

-- the recorded park: land on the street, stand up (Sit = false), the car is moved down to ~-20 within 0.1 s, then you sit in it
-- again and the weld pulls you under the map with it; after that the car just stays there (zero velocity every frame).
-- Doing it in this order is what puts YOU under the map instead of leaving you on the street over a car that is below.
local function park()
	if Farm.Tween then
		-- no car: the body waits out the wanted level far under the map (pinned there until Stop)
		local spot = ground(P.park, 20)
		fly(spot, "Park")
		parkHold = true
		say("under the map: wait out the wanted level, press Stop when you want out")
		flog("park: body tweened to the park spot and held 60 st under it")
		O.Path({}, nil)
		return
	end
	if not seated() then enterCar() end
	local spot = ground(P.park, 20)
	fly(spot, "Park")
	local m, h = car(), hum()
	local st = seat()
	if not (m and h and st) then error("park: no car / seat", 0) end
	local rot = levelYaw(m:GetPivot())
	local under = CFrame.new(Vector3.new(spot.X, P.parkDepth, spot.Z)) * rot
	-- the recorded park sits back down within ~0.1 s of the car going under: the SERVER still has the car at the street for a moment, so
	-- the seat call passes its distance check. Waiting 0.15 s and then trying every 0.3 s (the old loop) missed that window ("could not sit
	-- back in the car under the map", wanted 4.6, standing in the street). So: stand up, car down, then seat calls every 0.05 s at once.
	for round = 1, 3 do
		say(round == 1 and "going under the map" or ("going under the map (try %d)"):format(round))
		h.Sit = false
		task.wait(0.05)
		holdCar = under
		for k = 1, 30 do
			check()
			pcall(function() st:Sit(h) end)
			if k <= 3 then interact(st, "seat", "start") end
			task.wait(0.05)
			if seated() then break end
		end
		interact(st, "seat", "stop")
		if seated() then break end
		flog(("park: try %d, could not sit back in the car under the map"):format(round))
		holdCar = CFrame.new(Vector3.new(spot.X, spot.Y + 2, spot.Z)) * rot -- back up on the street, then again
		task.wait(1)
	end
	if not seated() then
		-- last resort: sit in it on the street and hover high over the city instead of standing in the open at 4 stars
		for _ = 1, 10 do
			local r = hrp()
			if seated() or not r then break end
			holdCar = CFrame.new(r.Position - Vector3.new(0, 2.5, 0)) * rot
			task.wait(0.1)
			pcall(function() st:Sit(h) end)
			interact(st, "seat", "start")
			task.wait(0.1)
			interact(st, "seat", "stop")
		end
		if not seated() then holdCar = nil; error("could not sit back in the car under the map", 0) end
		holdCar = CFrame.new(Vector3.new(spot.X, spot.Y + 700, spot.Z)) * rot
		flog("park: under the map did not work three times, hovering 700 st up instead")
		say("hovering high up: wait out the wanted level, press Stop when you want out")
		O.Path({}, nil)
		return
	end
	holdCar = under
	say("under the map: wait out the wanted level, press Stop when you want out")
	O.Path({}, nil)
end

-- one full run -----------------------------------------------------------------------------------------------------------------
-- true = opened / robbed (cooldown), false = closed and ready, nil = not loaded (unknown)
local bankReady
robbedState = function(...)
	local x = path(...)
	if not x then return nil end
	if x:GetAttribute("Opened") == true or x:GetAttribute("Robbed") == true or x:GetAttribute("Destroyed") == true or x:GetAttribute("RobberyDisabled") == true then return true end
	local v = x:FindFirstChild("Opened")
	if v and v:IsA("BoolValue") and v.Value then return true end
	-- an open vault / safe whose loot is gone or still lying there also counts as robbed
	for _, d in ipairs(x:GetDescendants()) do
		if d:GetAttribute("Opened") == true or d:GetAttribute("Destroyed") == true then return true end
	end
	return false
end
-- what the game itself says about each robbery, in the log before every run (the jeweler store carries RobberyDisabled=true while it
-- is on cooldown, the club shows Destroyed=true after a blast, the bank vault Opened / Enabled)
local function attrLine(...)
	local x = path(...)
	if not x then return table.concat({ ... }, ".") .. ": not loaded" end
	local a = {}
	for k, v in pairs(x:GetAttributes()) do a[#a + 1] = k .. "=" .. tostring(v) end
	table.sort(a)
	return x.Name .. "{" .. table.concat(a, ",") .. "}"
end
-- the wanted pill the game shows top right ("star 4 | 3m 32s"): the level, or 0 when there is none
local function wantedFromHud()
	local lvl = 0
	pcall(function()
		for _, d in ipairs(lp.PlayerGui:GetDescendants()) do
			if d:IsA("TextLabel") and d.Visible and d.Text ~= "" then
				local t = d.Text
				local star = t:find("\u{2605}") ~= nil
				if star or t:match("^%s*%d+m %d+s%s*$") or t:match("^%s*%d+s%s*$") then
					local n = tonumber(t:match("(%d+)")) or 1
					lvl = math.max(lvl, star and n or 1)
				end
			end
		end
	end)
	return lvl
end
local function storeDisabled()
	local st = path("Robberies", "JewelleryStore")
	return st ~= nil and st:GetAttribute("RobberyDisabled") == true
end
-- the bank's vault door carries Enabled: true while it can be blown, false from the moment the robbery closes (~40 s after the
-- blast) until the cooldown is over; Opened alone goes back to false at that moment, so it cannot tell "robbed" from "ready"
bankReady = function()
	local v = path("Robberies", "BankRobbery", "VaultDoor")
	if not v then return nil end
	local root = path("Robberies", "BankRobbery")
	if root and (root:GetAttribute("RobberyDisabled") == true or root:GetAttribute("Destroyed") == true) then return false end
	if v:GetAttribute("Opened") == true then return false end
	if v:GetAttribute("Enabled") == false then return false end
	return true
end
-- how many of the enabled robberies are open right now (same tests as the plan in runOnce)
local function robbable()
	local n = 0
	if storeDisabled() == false then
		if Farm.Storage and robbedState("Robberies", "JewelleryStore", "Safes", "StorageSafe") ~= true and not coolActive("StorageSafe") then n = n + 1 end
		if Farm.Office and robbedState("Robberies", "JewelleryStore", "Safes", "OfficeSafe") ~= true and not coolActive("OfficeSafe") then n = n + 1 end
	end
	if Farm.Bank and bankReady() ~= false and not coolActive("bank") then n = n + 1 end
	if Farm.Club and robbedState("Robberies", "Club Robbery", "Club") ~= true and not coolActive("club") then n = n + 1 end
	if Farm.Registers and #registerList() > 0 then n = n + 1 end
	return n
end
-- the car under the map (parked) comes back up onto the street before the next job
local function surfaceCar()
	local m0 = car()
	if m0 and m0:GetPivot().Position.Y < -2 then
		local p0 = m0:GetPivot().Position
		local up = ground(Vector3.new(p0.X, 100, p0.Z), 0) + Vector3.new(0, 4, 0)
		flog(("surfacing from under the map at (%.0f,%.0f,%.0f) to y=%.0f"):format(p0.X, p0.Y, p0.Z, up.Y))
		startLoops()
		noclip = true
		holdCar = CFrame.new(up) * levelYaw(m0:GetPivot())
		task.wait(0.4)
		holdCar = nil
		for _, pt in ipairs(partsOf(m0)) do pt.AssemblyLinearVelocity = ZERO; pt.AssemblyAngularVelocity = ZERO end
		task.wait(0.3)
	end
end
local function runOnce()
	local plan = {}
	local bombsNeeded = (Farm.Bank and 1 or 0) + (Farm.Club and 1 or 0)
	local have = bombCount()
	flog("bombs: " .. bombReport())
	if bombsNeeded > have and Farm.BuyBombs then plan[#plan + 1] = { job = JOBS.sell, arg = bombsNeeded, first = true } end
	-- skip what is already robbed (on cooldown) instead of flying there for nothing; when it is not loaded we cannot tell, so it is tried
	flog("state: " .. attrLine("Robberies", "BankRobbery") .. " " .. attrLine("Robberies", "BankRobbery", "VaultDoor") .. " " .. attrLine("Robberies", "JewelleryStore") .. " " .. attrLine("Robberies", "JewelleryStore", "Safes", "StorageSafe") .. " " .. attrLine("Robberies", "Club Robbery") .. " " .. attrLine("Robberies", "Club Robbery", "Club"))
	local storeOff = storeDisabled()
	local wantStorage = Farm.Storage and not storeOff and robbedState("Robberies", "JewelleryStore", "Safes", "StorageSafe") ~= true and not coolActive("StorageSafe")
	local wantOffice = Farm.Office and not storeOff and robbedState("Robberies", "JewelleryStore", "Safes", "OfficeSafe") ~= true and not coolActive("OfficeSafe")
	local skipped = {}
	if Farm.Storage and not wantStorage then skipped[#skipped + 1] = "storage safe" end
	if Farm.Office and not wantOffice then skipped[#skipped + 1] = "office safe" end
	if wantStorage or wantOffice then plan[#plan + 1] = { job = JOBS.jeweler, storage = wantStorage, office = wantOffice } end
	if Farm.Bank then
		if bankReady() == false or coolActive("bank") then skipped[#skipped + 1] = "bank" else plan[#plan + 1] = { job = JOBS.bank } end
	end
	if Farm.Club then
		if robbedState("Robberies", "Club Robbery", "Club") == true or coolActive("club") then skipped[#skipped + 1] = "club" else plan[#plan + 1] = { job = JOBS.club } end
	end
	if #skipped > 0 then
		flog("already robbed, skipped: " .. table.concat(skipped, ", "))
		notify("Already robbed (cooldown), skipping: " .. table.concat(skipped, ", "), "info")
	end
	-- a dealer stop after every robbery (sells the gold you picked up, tops the bombs up for what is still to come)
	if Farm.Sell then
		local out = {}
		for _, p in ipairs(plan) do
			out[#out + 1] = p
			if p.job == JOBS.jeweler or p.job == JOBS.bank or p.job == JOBS.club then out[#out + 1] = { job = JOBS.sell } end
		end
		plan = out
		for i, p in ipairs(plan) do
			if p.job == JOBS.sell then
				local later = 0
				for j = i + 1, #plan do if plan[j].job == JOBS.bank or plan[j].job == JOBS.club then later = later + 1 end end
				p.arg = later
			end
		end
	end
	if Farm.Registers and #registerList() > 0 then plan[#plan + 1] = { job = JOBS.registers } end -- after the main three, before hiding
	local robJobs = 0
	for _, p in ipairs(plan) do if p.job == JOBS.jeweler or p.job == JOBS.bank or p.job == JOBS.club or p.job == JOBS.registers then robJobs = robJobs + 1 end end
	Farm.LastRobJobs = robJobs
	local names = {}
	for i, p in ipairs(plan) do names[i] = p.job.name end
	local doPark = Farm.Park and robJobs > 0 -- park under the map after robbing: the wanted level is waited out there, hop comes after
	if doPark then names[#names + 1] = "Park under the map" end
	O.SetSteps(names)
	O.Begin()
	flog(("run: %d step(s), bombs %d/%d"):format(#plan, have, bombsNeeded))
	for i, p in ipairs(plan) do
		check()
		O.Step(i)
		do -- never start a flight / robbery on a low body (16:19: 16 hp into the next landing = dead)
			local hh = hum()
			if hh and hh.Health < 60 and (p.job == JOBS.bank or p.job == JOBS.club or p.job == JOBS.jeweler) then
				local t0, h0 = os.clock(), hh.Health
				flog(("hp %.0f: waiting to heal before %s"):format(h0, p.job.name))
				while os.clock() - t0 < 90 and hh.Health < 85 do
					check(); say(("hp %.0f: healing before the next robbery"):format(hh.Health)); task.wait(1)
					if os.clock() - t0 > 20 and hh.Health <= h0 then break end -- not regenerating: go on
				end
			end
		end
		if (p.job == JOBS.bank or p.job == JOBS.club) and bombCount() < 1 then
			O.Mark(i, "skip")
			notify(p.job.name .. ": skipped, no bomb", "warn")
		else
			Farm.PlanStorage, Farm.PlanOffice = p.storage, p.office
			local ok, err = pcall(p.job.run, p.arg)
			if p.job == JOBS.bank and (ok or tostring(err):find("did not open")) then coolMark("bank") end
			if p.job == JOBS.club and (ok or tostring(err):find("did not open")) then coolMark("club") end
			if ok then
				O.Mark(i, err == "skip" and "skip" or "done")
			elseif err == Stop or err == Dead then
				error(err, 0)
			else
				O.Mark(i, "fail")
				flog(p.job.name .. " failed: " .. tostring(err))
				notify(p.job.name .. ": " .. tostring(err), "warn")
				-- whatever happened on foot, get back in the car before the next job
				if not seated() then
					local ok2, e2 = pcall(enterCar)
					if not ok2 then
						if e2 == Stop or e2 == Dead then error(e2, 0) end
						error("stuck: " .. tostring(e2), 0)
					end
				end
			end
		end
	end
	if doPark then
		O.Step(#plan + 1)
		local ok, err = pcall(park)
		if not ok then
			if err == Stop or err == Dead then error(err, 0) end
			O.Mark(#plan + 1, "fail")
			flog("Park failed: " .. tostring(err))
			notify("Park: " .. tostring(err), "warn")
		else
			O.Mark(#plan + 1, "done")
		end
	end
end

-- SERVER HOP: nothing left to rob here (everything robbed / on cooldown) and no wanted level -> another public server, with the
-- loader queued so the script comes back by itself (and starts the farm as soon as your car is out and you sit in it)
local function hopServer()
	say("nothing left to rob: changing server")
	local TS = game:GetService("TeleportService")
	local queue = queue_on_teleport or (syn and syn.queue_on_teleport)
	if queue then
		pcall(queue, 'getgenv().ScrdsxLocal = nil; getgenv().FeyziAutoFarm = true; loadstring(game:HttpGet("https://raw.githubusercontent.com/scrdsx/ScrdsxScript/main/loader.lua"))()')
	else
		notify("your executor has no queue_on_teleport: run the script again after the hop", "warn")
	end
	local pick
	pcall(function()
		local raw = game:HttpGet(("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100"):format(game.PlaceId))
		local data = Http:JSONDecode(raw)
		local ok = {}
		for _, sv in ipairs(data.data or {}) do
			if sv.id ~= game.JobId and type(sv.playing) == "number" and type(sv.maxPlayers) == "number" and sv.playing >= 1 and sv.playing < sv.maxPlayers - 1 then ok[#ok + 1] = sv end
		end
		if #ok > 0 then pick = ok[math.random(1, #ok)] end
	end)
	flog(pick and ("hop to server %s (%d/%d players)"):format(pick.id, pick.playing, pick.maxPlayers) or "no server list: plain teleport")
	Farm.Hopping = true
	local ok, err = pcall(function()
		if pick then TS:TeleportToPlaceInstance(game.PlaceId, pick.id, lp) else TS:Teleport(game.PlaceId, lp) end
	end)
	if not ok then flog("hop failed: " .. tostring(err)); Farm.Hopping = false; return false end
	task.wait(30) -- the teleport takes this script with it; if we are still here it did not go
	Farm.Hopping = false
	return false
end

local lastStart = 0
function Farm.Start()
	if Farm.Running or os.clock() - lastStart < 2 then return end
	lastStart = os.clock()
	local h = hum()
	if not h then notify("no character", "warn"); return end
	if not car() and not Farm.Tween then
		if Farm.SpawnCall and not Farm.Spawning then
			Farm.Spawning = true
			notify("Autofarm: taking the car out first", "info")
			task.spawn(function()
				local ok = ensureCar(12)
				Farm.Spawning = false
				if ok and not Farm.Running then Farm.Start() end
			end)
			return
		end
		notify("your car is not out and its spawn call is not learned yet: take the car out by hand ONCE (it is learned from that), then switch Autofarm on", "warn")
		return false
	end
	-- not sitting in it? the farm walks to it and gets in by itself (every job starts with that)
	Loot.EnsureHook()
	Loot.Tap = Farm.Tap
	Loot.Seed(remote("interact"), { money = ID.money, item = ID.item })
	if not remote("interact") then notify("the interact remote changed: pick up one money pile by hand so I learn it", "warn"); return end
	Farm.Running, stopFlag = true, false
	changed()
	task.spawn(function() -- the car vanishing (destroyed by a blast, despawned) leaves a line with where it was and what happened to you
		local lastPos, had = nil, car() ~= nil
		while alive() do
			local m = car()
			if m then
				local ok, pv = pcall(m.GetPivot, m)
				if ok then lastPos = pv.Position end
			end
			if had and not m then
				local h = hum()
				flog(("THE CAR IS GONE (last at %s) hp=%s seated=%s job=%s"):format(lastPos and ("(%.0f,%.0f,%.0f)"):format(lastPos.X, lastPos.Y, lastPos.Z) or "?", h and ("%.0f"):format(h.Health) or "?", tostring(h and h.SeatPart ~= nil), tostring(Farm.Info)))
			end
			had = m ~= nil
			task.wait(0.4)
		end
	end)
	task.spawn(function()
		findData()
		surfaceCar() -- started while the car is still parked under the map
		lootHideOff, zeroHidden, keypadHideOff = false, 0, false
		flog(("start: bombs %d, money %s"):format(bombCount(), tostring(money())))
		local deaths, passes = 0, 0
		repeat
			passes = passes + 1
			runChar = char()
			local retry = false
			surfaceCar()
			local ok, err = pcall(runOnce)
			if not ok and err == Dead then
				-- died (blast, other players): drop every hold, wait for the respawn, then run again from the new body
				deaths = deaths + 1
				local wasPrison = inPrison()
				if wasPrison then deaths = deaths - 1 end
				flog(wasPrison and "arrested: waiting in prison until you are out" or ("died during the run (%d)"):format(deaths))
				notify("Autofarm: you died, waiting for the respawn", "warn")
				holdCar, pin, noclip, sinkCar, walking, parkHold, keypadHide, lootSession = nil, nil, false, false, false, false, false, false
				runChar = nil
				pcall(function() Loot.Busy = false end)
				if deaths >= 3 then notify("Autofarm: died 3 times, stopping", "warn"); break end
				local t = os.clock()
				repeat task.wait(0.25) until not alive() or os.clock() - t > (wasPrison and 240 or 30) or (char() and hum() and hum().Health > 0 and hrp() and not inPrison())
				if not alive() then break end
				task.wait(2)
				retry = true
			elseif not ok and err ~= Stop then
				flog("run stopped: " .. tostring(err))
				notify("Autofarm: " .. tostring(err), "warn")
				break
			end
			if not retry then
				if not ok then break end
				notify("Autofarm: run finished", "success")
				if Farm.Hop then
					-- stay somewhere safe (parked under the map after a robbery) until the wanted level is gone; then a robbery that
					-- is open again is done first (and the car goes back to the safe place), and only when nothing is open: server hop
					local tWait, hopNow = os.clock(), false
					while alive() do
						-- the game does not repeat a wanted level that has not changed (the per-player table only comes now and then), so the last reading
						-- STANDS until a newer one says otherwise or the clear-at time of our own wanted push has passed. 25 s of silence used to count as
						-- "not wanted": it hopped at wanted 3.0 and the next server arrested us. Silence only counts when no reading ever came.
						do -- a death while parked used to leave no trace at all
							local hh = hum()
							if hh then
								traceHp(hh)
								if hh.Health <= 0 then flog(("died while waiting: hp 0, state %s"):format(tostring(hh:GetState()))) end
							end
						end
						local w = live.wanted
						local known = w ~= nil
						if known and w >= 0.5 and live.removeAt and os.time() > live.removeAt + 8 then w = 0 end -- the game's own clear time is over
						local silentOk = not known and live.at ~= nil and os.clock() - live.at < 15 and os.clock() - tWait >= 25
						if silentOk then w, known = 0, true end
						-- no wanted data pushed (fresh server): read the game's own wanted pill (top right: star + level + time left). No pill = not wanted.
						if not known and os.clock() - tWait >= 12 then
							w, known = wantedFromHud(), true
							flog(("wanted level read from the screen: %s"):format(tostring(w)))
						end
						if not known and os.clock() - tWait < 900 then
							say("no wanted level data yet: not hopping blind")
						elseif known and w >= 0.5 then
							say(("wanted %.1f: waiting somewhere safe, then the next robbery / server hop"):format(w))
							pcall(O.Wanted, true, w, live.removeAt)
						elseif passes < 3 and robbable() > 0 then -- a robbery that keeps failing (a code that never works) must not loop forever
							flog(("%d robbery(ies) open again, wanted %.1f: going for it"):format(robbable(), w or 0))
							retry = true
							break
						else
							hopNow = true
							break
						end
						task.wait(2)
					end
					pcall(O.Wanted, false)
					if hopNow and alive() then
						flog(("run done (%d robbery job(s)), wanted=%s removeAt=%s, nothing open: server hop"):format(Farm.LastRobJobs or 0, tostring(live.wanted), tostring(live.removeAt)))
						hopServer()
					end
					if not retry then break end
				end
				if Farm.Repeat and not retry then
					say(("waiting %d min for the next run"):format(Farm.RepeatWait))
					if not sleep(Farm.RepeatWait * 60) then break end
					if not seated() and not Farm.Tween then notify("not in the car any more, stopping", "warn"); break end
				end
			end
		until not ((Farm.Repeat or retry) and alive())
		-- a parked car stays held under the map until Stop
		while alive() and (holdCar or parkHold) do task.wait(0.25) end
		Farm.Running = false
		pin, noclip = nil, false
		if not stopFlag then holdCar = nil end
		parkHold = false
		runChar = nil
		stopLoops()
		O.End()
		say(stopFlag and "stopped" or "idle")
	end)
end

function Farm.Stop()
	if not Farm.Running then return end
	stopFlag = true
	say("stopping")
	local h = hum()
	-- out of the map? put the car back on the street it was parked over before letting go
	holdCar = nil
	local m = car()
	if m and m:GetPivot().Position.Y < 0 then
		local p = m:GetPivot().Position
		pcall(function() m:PivotTo(CFrame.new(ground(Vector3.new(p.X, 60, p.Z), 10) + Vector3.new(0, 4, 0)) * levelYaw(m:GetPivot())) end)
	end
	if h and not h.SeatPart and pin then pcall(function() hrp().CFrame = pin end) end
end

-- gets a stuck / under-the-map car back onto the street right where it is (also works with the farm stopped)
function Farm.Rescue()
	local m = car()
	if not m then notify("no car found", "warn"); return end
	Farm.Running, stopFlag = false, true
	holdCar, pin, noclip, sinkCar, walking, parkHold, keypadHide, lootSession = nil, nil, false, false, false, false, false, false
	pcall(stopLoops)
	local p = m:GetPivot().Position
	local up = ground(Vector3.new(p.X, 150, p.Z), 0) + Vector3.new(0, 5, 0)
	pcall(function() m:PivotTo(CFrame.new(up) * levelYaw(m:GetPivot())) end)
	for _, pt in ipairs(partsOf(m)) do pcall(function() pt.AssemblyLinearVelocity = ZERO; pt.AssemblyAngularVelocity = ZERO end) end
	local h = hum()
	if h and not h.SeatPart then
		local st = seat()
		if st then pcall(function() hrp().CFrame = st.CFrame + Vector3.new(0, 3, 0) end); task.wait(0.15); pcall(function() st:Sit(h) end) end
	end
	notify(("car put back on the street at y %.0f"):format(up.Y), "success")
	changed()
end
function Farm.Relearn()
	task.spawn(function()
		say("reading ids from the game")
		local n = scanIds()
		say(("read %d id(s)"):format(n))
	end)
end

function Farm.Known()
	local function mark(k) return remote(k) and "✓" or "✕" end
	return ("interact %s  bomb %s  box %s  code %s  buy %s"):format(mark("interact"), mark("bomb"), mark("box"), mark("submit"), remote("buy") and "✓" or "auto")
end

function Farm.Init()
	load()
	local env = getgenv and getgenv() or _G
	if env.FeyziAutoFarm then
		env.FeyziAutoFarm = nil
		task.spawn(function()
			notify(Farm.SpawnCall and "Autofarm: after the server hop: taking the car out and starting" or "Autofarm: after the server hop: take your car out, the farm starts by itself", "info")
			local t = os.clock()
			task.wait(5) -- the new server is still loading the character and the world
			while os.clock() - t < 300 and not Farm.Running do
				if hum() then
					if not car() and Farm.SpawnCall then ensureCar(12) end
					if car() then task.wait(2); if not Farm.Running then Farm.Start() end; return end
				end
				task.wait(1)
			end
		end)
	end
	pcall(watchGrants)
	pcall(watchCarSpawn)
	Loot.Tap = Farm.Tap
	Loot.EnsureHook()
	watchSafes()
end

function Farm.Destroy()
	stopFlag = true
	Farm.Running = false
	watchOn = false
	if Loot.Tap == Farm.Tap then Loot.Tap = nil end
	stopLoops()
	for _, c in ipairs(grantConns) do c:Disconnect() end
	grantConns = {}
	if spawnConn then pcall(function() spawnConn:Disconnect() end); spawnConn = nil end
	O.Destroy()
	pcall(Sahur.Destroy)
	Farm.Notify, Farm.Changed = nil, nil
end

return Farm
