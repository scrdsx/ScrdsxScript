-- Robbery autofarm: jeweler (storage safe + office safe), bank, club, then parks the car under the map.
-- How it moves (copied from what a working farm was measured doing, see tools/probes/script_watch.lua):
--   * only the CAR travels, with you seated in it. Each leg: straight up, then one jump down onto the target spot, then a short rest on
--     the ground. Long trips are cut into several legs. Bare-character teleports are what got the old farm pulled back.
--   * on foot it slides your character in a straight line (walls off) at a set speed, then pins you in place while it works.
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
local Log = __import("core/log")
local Util = __import("client/utility")

local Farm = {
	Running = false, Info = "idle",
	Bank = true, Club = true, Storage = true, Office = true,
	BuyBombs = true, Park = true, Repeat = false, RepeatWait = 10,
	Lift = 600, MaxHop = 2500, HopDelay = 0.5, Rest = 1.5, FootSpeed = 30,
	Notify = nil, Changed = nil,
}

-- measured 2026-12-06 (KOx folder); overwritten by whatever the game is seen firing
local R = {
	interact = "cf383dd6-44a2-45fa-9c3c-a98d7bfc3d0b", -- (part, kindId, "start" | "stop" | "cancel")
	bomb = "e35f3474-9e22-4fe4-9f0a-48a303241bf1",     -- (bombTool, Vector3 target)
	box = "1424579e-9d30-4e7c-80c6-a92b4fcecf53",      -- (JewelleryStore.ElectricalBox model): power off, no range check
	submit = "7e0ce8e3-ae34-4748-a2cb-8d1f31e62413",   -- (): keypad code entered, the safe you are at opens
	buy = nil,                                         -- ("Bomb", "Dealer"): learned from one buy by hand
	equip = nil,                                       -- ("Bomb"): learned from one equip by hand
}
local ID = { money = "Ljv", item = "OZp", keypad = "aeR", chair = "K7W", seat = "BLJ", dealer = nil }

-- where things are (world positions from the recordings); the live parts are used whenever they are loaded
local P = {
	bankCar = Vector3.new(-1206, 76, 3122), bankBomb = Vector3.new(-1242, 3, 3143),
	clubCar = Vector3.new(-1786, 68, 3055), clubBomb = Vector3.new(-1743, 2, 3012),
	jewelCar = Vector3.new(-396, 28, 3672), officeStand = Vector3.new(-438, 21, 3554),
	park = Vector3.new(-1211, 52, 3553), parkDepth = -24,
}

-- what the buy call is sent with: ("Bomb", "Dealer") in the old protocol; replaced by the exact arguments the game is seen sending
local BUY_ARGS = { "Bomb", "Dealer" }
local SAVE = "feyzi_farm.json"
local function save()
	pcall(function()
		if writefile then writefile(SAVE, Http:JSONEncode({ remotes = R, ids = ID, buyArgs = BUY_ARGS })) end
	end)
end
local function load()
	pcall(function()
		if not (isfile and isfile(SAVE)) then return end
		local d = Http:JSONDecode(readfile(SAVE))
		for k, v in pairs(d.remotes or {}) do if type(v) == "string" then R[k] = v end end
		for k, v in pairs(d.ids or {}) do if type(v) == "string" then ID[k] = v end end
		if type(d.buyArgs) == "table" and #d.buyArgs > 0 then BUY_ARGS = d.buyArgs end
	end)
end

-- every farm line also goes to feyzi_farm_log.txt in the workspace folder, so a run can be read back after it went wrong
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
		if d.Name == name and d:IsA("RemoteEvent") then rcache[key] = d; return d end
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
function Farm.Tap(r, ...)
	if selfFire or Loot.Busy then return end -- our own calls and the quick loot's teach nothing
	local n = select("#", ...)
	local a, b, c = ...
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
local function check() if not alive() then error(Stop, 0) end end

local function char() return lp.Character end
local function hum() local c = char(); return c and c:FindFirstChildOfClass("Humanoid") end
local function hrp() local c = char(); return c and c:FindFirstChild("HumanoidRootPart") end
local function car()
	local v = workspace:FindFirstChild("Vehicles")
	return v and v:FindFirstChild(lp.Name)
end
local function seat() local c = car(); return c and c:FindFirstChild("DriveSeat", true) end
local function seated()
	local h, s = hum(), seat()
	return h and s and h.SeatPart == s
end

-- per-frame holders: the car (while flying / parked) and the character (while working on foot) ---------------------------------
local holdCar, pin -- CFrames, or nil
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
		if pin then
			local h = hrp()
			if h then h.CFrame = pin; h.AssemblyLinearVelocity = ZERO end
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
	holdCar, pin, noclip = nil, nil, false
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
-- fly the car (you in it) to `dest` (a point on the ground); the route is drawn while it goes
local function fly(dest, label)
	check()
	local m = car()
	if not (m and seated()) then error("not in your car", 0) end
	startLoops()
	noclip = true
	local rot = levelYaw(m:GetPivot())
	local from = m:GetPivot().Position
	local flat = Vector3.new(dest.X - from.X, 0, dest.Z - from.Z)
	local legs = math.max(1, math.ceil(flat.Magnitude / Farm.MaxHop))
	-- plan: per leg, up to the lift height, then one jump down onto the leg's end on the ground
	local pts, stops = { from }, {}
	local cur = from
	for i = 1, legs do
		local stop = i == legs and dest or ground(from + flat * (i / legs), 400)
		local top = math.max(cur.Y, stop.Y) + Farm.Lift
		pts[#pts + 1] = Vector3.new(cur.X, top, cur.Z)
		pts[#pts + 1] = stop
		stops[#stops + 1] = stop
		cur = stop
	end
	O.Path(pts, dest)
	O.Tracer(nil)
	say(("%s: flying %d st in %d leg(s)"):format(label, math.floor(flat.Magnitude), legs))
	flog(("fly %s: (%.0f,%.0f,%.0f) -> (%.0f,%.0f,%.0f), %d leg(s)"):format(label, from.X, from.Y, from.Z, dest.X, dest.Y, dest.Z, legs))
	cur = from
	for i = 1, legs do
		local stop = stops[i]
		local top = math.max(cur.Y, stop.Y) + Farm.Lift
		holdCar = CFrame.new(Vector3.new(cur.X, top, cur.Z)) * rot
		if not sleep(Farm.HopDelay) then error(Stop, 0) end
		holdCar = CFrame.new(stop + Vector3.new(0, 3, 0)) * rot
		if not sleep(i < legs and math.max(Farm.Rest, Farm.HopDelay) or Farm.HopDelay) then error(Stop, 0) end
		cur = stop
	end
	holdCar = nil
	for _, p in ipairs(partsOf(m)) do p.AssemblyLinearVelocity = ZERO; p.AssemblyAngularVelocity = ZERO end
	O.Clear()
end

-- on foot ----------------------------------------------------------------------------------------------------------------------
local function leaveCar()
	local h = hum()
	if not h then error("no character", 0) end
	if not h.SeatPart then return end
	h.Sit = false
	h.Jump = true
	local t = os.clock()
	while h.SeatPart and os.clock() - t < 2 do task.wait(0.05) end
	if h.SeatPart then pcall(function() h:ChangeState(Enum.HumanoidStateType.Jumping) end); task.wait(0.3) end
	if h.SeatPart then error("could not get out of the car", 0) end
	local r = hrp()
	pin = r and r.CFrame or nil
end
-- slide to `to` (feet position) in a straight line through walls, then stay pinned there
local function walk(to, label)
	check()
	startLoops()
	noclip = true
	local r = hrp()
	if not r then error("no character", 0) end
	local goal = to + Vector3.new(0, 3, 0)
	local from = pin and pin.Position or r.Position
	local dist = (goal - from).Magnitude
	O.Tracer(goal)
	if label then say(label) end
	local t0, dur = os.clock(), dist / math.max(Farm.FootSpeed, 1)
	local face = Vector3.new(goal.X - from.X, 0, goal.Z - from.Z)
	local rot = face.Magnitude > 0.1 and CFrame.lookAt(Vector3.zero, face.Unit) or (pin and pin.Rotation or CFrame.identity)
	while true do
		check()
		local a = dur > 0 and math.min((os.clock() - t0) / dur, 1) or 1
		pin = CFrame.new(from:Lerp(goal, a)) * rot
		if a >= 1 then break end
		task.wait()
	end
	O.Tracer(nil)
end
local function enterCar()
	check()
	local s = seat()
	if not s then error("your car is gone", 0) end
	walk(s.Position + s.CFrame.RightVector * -4, "back to the car")
	pin = nil
	interact(s, "seat", "start")
	task.wait(0.25)
	interact(s, "seat", "stop")
	local t = os.clock()
	while not seated() and os.clock() - t < 2.5 do task.wait(0.05) end
	if not seated() then
		pcall(function() s:Sit(hum()) end) -- fallback; only works where the game lets the client seat itself
		task.wait(0.4)
	end
	if not seated() then error("could not get back in the car (sit in it and press Start again)", 0) end
	noclip = false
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
local function lootAll(folder, label)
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
		if bd > 6 then walk(standNear(best, 4, folder), label .. ": to the loot") end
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
end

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
local function bombsIn(t, depth, seen)
	if depth > 5 or seen[t] then return 0 end
	seen[t] = true
	local n = 0
	for k, v in pairs(t) do
		if type(k) == "string" and k:lower() == "bomb" and type(v) == "number" then
			n = n + v
		elseif type(v) == "table" then
			local nm = rawget(v, "name") or rawget(v, "id") or rawget(v, "item") or rawget(v, "itemName")
			if type(nm) == "string" and nm:lower() == "bomb" then
				n = n + (tonumber(rawget(v, "count") or rawget(v, "amount") or rawget(v, "quantity") or rawget(v, "stack")) or 1)
			else
				n = n + bombsIn(v, depth + 1, seen)
			end
		end
	end
	return n
end
local ownData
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
	local d = playerData()
	return d and rawget(d, "money") or nil
end
local function bombCount()
	local n = 0
	pcall(function()
		local d = playerData()
		if not d then return end
		for k, v in pairs(d) do
			if type(k) == "string" and k:lower() == "bomb" and type(v) == "number" then n = math.max(n, v)
			elseif type(v) == "table" then n = math.max(n, bombsIn(v, 1, {})) end
		end
	end)
	pcall(function()
		local pd = require(lp.PlayerScripts.Code.producer).producer:getState().playerData
		n = math.max(n, bombsIn(pd, 1, {}))
	end)
	local tools = 0
	for _, t in ipairs(bombTools()) do
		local c = t:GetAttribute("Amount") or t:GetAttribute("Quantity") or t:GetAttribute("Count") or 1
		tools = tools + (tonumber(c) or 1)
	end
	return math.max(n, tools)
end
local function holdBomb()
	local h = hum()
	local c = char()
	local inHand = c and c:FindFirstChildWhichIsA("Tool")
	if inHand and inHand.Name:lower():find("bomb") then return inHand end
	local list = bombTools()
	if list[1] then
		pcall(function() h:EquipTool(list[1]) end)
		task.wait(0.15)
		return list[1]
	end
	if fire("equip", "Bomb") then
		local t = os.clock()
		while os.clock() - t < 1.5 do
			local tool = c and c:FindFirstChild("Bomb")
			if tool then return tool end
			task.wait(0.05)
		end
	end
	return nil
end
local function throwBomb(at, label)
	local tool = holdBomb()
	if not tool then error("no bomb in hand (equip one by hand once so I learn the equip call)", 0) end
	say(label .. ": bomb thrown, waiting for the blast")
	fire("bomb", tool, at)
	task.wait(0.2)
	pcall(function() hum():UnequipTools() end)
end

-- the stand-off spot for a bomb: `gap` studs from the target, toward where we came from
local function standOff(at, from, gap)
	local d = Vector3.new(from.X - at.X, 0, from.Z - at.Z)
	if d.Magnitude < 1 then d = Vector3.new(1, 0, 0) end
	return at + d.Unit * gap
end

-- the game itself never sends a keypad "start": its keypad screen is client-side, then it sends the code call and a "cancel".
-- Do exactly that first; only if the safe stays shut, try once more with the hold in front of it.
local function useKeypad(pad, safe, label)
	walk(standNear(pad, 3, safe), label .. ": to the keypad")
	say(label .. ": entering the code")
	fire("submit")
	task.wait(0.1)
	interact(pad, "keypad", "cancel")
	local t = os.clock()
	while not isOpen(safe) and os.clock() - t < 3 do check(); task.wait(0.1) end
	if isOpen(safe) then flog(label .. ": opened (code call)"); return end
	flog(label .. ": still shut after the code call, trying with the keypad hold")
	interact(pad, "keypad", "start")
	task.wait(0.6)
	fire("submit")
	task.wait(0.2)
	interact(pad, "keypad", "cancel")
	t = os.clock()
	while not isOpen(safe) and os.clock() - t < 5 do check(); task.wait(0.1) end
	flog(label .. (isOpen(safe) and ": opened (with hold)" or ": did not open"))
end

local JOBS = {}
JOBS.storage = { name = "Jeweler · storage safe", run = function()
	local box0 = path("Robberies", "JewelleryStore", "ElectricalBox")
	if box0 then fire("box", box0) end -- works from anywhere, so the power is off before landing
	fly(ground(P.jewelCar), "Jeweler")
	leaveCar()
	local safe = waitPath(6, "Robberies", "JewelleryStore", "Safes", "StorageSafe")
	if not safe then error("storage safe not loaded", 0) end
	if not isOpen(safe) then
		local box = path("Robberies", "JewelleryStore", "ElectricalBox")
		if box then fire("box", box) end
		local pad = safe:FindFirstChild("Interact", true)
		if not pad then error("storage keypad not found", 0) end
		useKeypad(pad, safe, "Storage safe")
	end
	if not waitLoot(safe, 9) then error("the storage safe did not open (cooldown?)", 0) end
	lootAll(safe, "Storage safe")
end }
JOBS.office = { name = "Jeweler · office safe", run = function()
	if not seated() and not pin then error("lost the car", 0) end
	if seated() then
		fly(ground(P.jewelCar), "Jeweler")
		leaveCar()
	end
	local safe = waitPath(6, "Robberies", "JewelleryStore", "Safes", "OfficeSafe")
	if not safe then error("office safe not loaded", 0) end
	if not isOpen(safe) then
		local chair = path("Buildings", "Jeweler", "Office", "Chair", "Seat")
		if chair then
			walk(standNear(chair, 2.5, chair.Parent), "Office: to the computer")
			say("Office: reading the code")
			interact(chair, "chair", "start")
			task.wait(0.25)
			interact(chair, "chair", "cancel")
			local h = hum()
			if h and h.SeatPart then h.Sit = false; h.Jump = true; task.wait(0.3) end
			if not sleep(1.5) then error(Stop, 0) end
		end
		local pad = safe:FindFirstChild("Interact", true)
		if not pad then error("office keypad not found", 0) end
		useKeypad(pad, safe, "Office safe")
	end
	if not waitLoot(safe, 9) then error("the office safe did not open (cooldown?)", 0) end
	lootAll(safe, "Office safe")
end }
JOBS.bank = { name = "Bank · vault", run = function()
	if not seated() then enterCar() end
	fly(ground(P.bankCar), "Bank")
	leaveCar()
	local vault = waitPath(6, "Robberies", "BankRobbery")
	if not vault then error("bank not loaded", 0) end
	if not anyEnabled(vault) then
		local spot = standOff(P.bankBomb, P.bankCar, 22)
		walk(ground(spot, 6), "Bank: to the vault door")
		throwBomb(P.bankBomb, "Bank")
		walk(ground(standOff(P.bankBomb, P.bankCar, 34), 6), "Bank: out of the blast")
	end
	if not waitLoot(vault, 14) then error("the vault did not open (cooldown?)", 0) end
	lootAll(vault, "Bank")
end }
JOBS.club = { name = "Club · safe", run = function()
	if not seated() then enterCar() end
	fly(ground(P.clubCar), "Club")
	leaveCar()
	local club = waitPath(6, "Robberies", "Club Robbery", "Club")
	if not club then error("club not loaded", 0) end
	if not anyEnabled(club) then
		local chair = path("Buildings", "ErwinsClub", "Parts", "Office", "Chair", "Chair", "Seat")
		if chair then
			walk(standNear(chair, 2.5, chair.Parent), "Club: to the office")
			say("Club: alarm off")
			interact(chair, "chair", "start")
			task.wait(0.25)
			interact(chair, "chair", "cancel")
			local h = hum()
			if h and h.SeatPart then h.Sit = false; h.Jump = true; task.wait(0.3) end
		end
		walk(ground(standOff(P.clubBomb, P.clubCar, 18), 6), "Club: to the safe")
		throwBomb(P.clubBomb, "Club")
		walk(ground(standOff(P.clubBomb, P.clubCar, 30), 6), "Club: out of the blast")
	end
	if not waitLoot(club, 14) then error("the club safe did not open (cooldown?)", 0) end
	lootAll(club, "Club")
end }

local function nearestDealer()
	local root = path("Spawned", "Dealer")
	local h = hrp()
	if not (root and h) then return nil end
	local best, bd
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("BasePart") and d:GetAttribute("ItemStore") == "Dealer" then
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
	local tries = 0
	while bombCount() - start < need and tries < need + 3 do
		check()
		tries = tries + 1
		say(("Dealer: buying bombs (%d/%d)"):format(bombCount() - start, need))
		fire("buy", table.unpack(BUY_ARGS))
		task.wait(0.5)
	end
	if ID.dealer then interact(d, "dealer", "cancel") end
	closeShop()
	flog(("bombs %d -> %d"):format(start, bombCount()))
	if bombCount() - start < need then notify(("Dealer: only got %d of %d bombs (money?)"):format(bombCount() - start, need), "warn") end
	enterCar()
end }

local function park()
	if not seated() then enterCar() end
	local spot = ground(P.park, 20)
	fly(spot, "Park")
	say("parked under the map: wait out the wanted level, press Stop when you want out")
	local m = car()
	holdCar = CFrame.new(Vector3.new(spot.X, P.parkDepth, spot.Z)) * levelYaw(m:GetPivot())
	O.Path({}, nil)
end

-- one full run -----------------------------------------------------------------------------------------------------------------
local function runOnce()
	local plan = {}
	local bombsNeeded = (Farm.Bank and 1 or 0) + (Farm.Club and 1 or 0)
	local have = bombCount()
	if bombsNeeded > have and Farm.BuyBombs then plan[#plan + 1] = { job = JOBS.buy, arg = bombsNeeded - have } end
	if Farm.Storage then plan[#plan + 1] = { job = JOBS.storage } end
	if Farm.Office then plan[#plan + 1] = { job = JOBS.office } end
	if Farm.Bank then plan[#plan + 1] = { job = JOBS.bank } end
	if Farm.Club then plan[#plan + 1] = { job = JOBS.club } end
	local names = {}
	for i, p in ipairs(plan) do names[i] = p.job.name end
	if Farm.Park then names[#names + 1] = "Park under the map" end
	O.SetSteps(names)
	O.Begin()
	flog(("run: %d step(s), bombs %d/%d"):format(#plan, have, bombsNeeded))
	for i, p in ipairs(plan) do
		check()
		O.Step(i)
		if (p.job == JOBS.bank or p.job == JOBS.club) and bombCount() < 1 and not remote("equip") then
			O.Mark(i, "skip")
			notify(p.job.name .. ": skipped, no bomb", "warn")
		else
			local ok, err = pcall(p.job.run, p.arg)
			if ok then
				O.Mark(i, "done")
			elseif err == Stop then
				error(Stop, 0)
			else
				O.Mark(i, "fail")
				flog(p.job.name .. " failed: " .. tostring(err))
				notify(p.job.name .. ": " .. tostring(err), "warn")
				-- whatever happened on foot, get back in the car before the next job
				if not seated() then
					local ok2, e2 = pcall(enterCar)
					if not ok2 then
						if e2 == Stop then error(Stop, 0) end
						error("stuck: " .. tostring(e2), 0)
					end
				end
			end
		end
	end
	if Farm.Park then
		O.Step(#plan + 1)
		local ok, err = pcall(park)
		if not ok then
			if err == Stop then error(Stop, 0) end
			O.Mark(#plan + 1, "fail")
			notify("Park: " .. tostring(err), "warn")
		else
			O.Mark(#plan + 1, "done")
		end
	end
end

function Farm.Start()
	if Farm.Running then return end
	local h = hum()
	if not h then notify("no character", "warn"); return end
	if not car() then notify("spawn your car first and sit in it", "warn"); return end
	if not seated() then notify("sit in your car first", "warn"); return end
	Loot.EnsureHook()
	Loot.Tap = Farm.Tap
	Loot.Seed(remote("interact"), { money = ID.money, item = ID.item })
	if not remote("interact") then notify("the interact remote changed: pick up one money pile by hand so I learn it", "warn"); return end
	Farm.Running, stopFlag = true, false
	changed()
	task.spawn(function()
		findData()
		flog(("start: bombs %d, money %s"):format(bombCount(), tostring(money())))
		repeat
			local ok, err = pcall(runOnce)
			if not ok and err ~= Stop then
				flog("run stopped: " .. tostring(err))
				notify("Autofarm: " .. tostring(err), "warn")
				break
			end
			if not ok then break end
			notify("Autofarm: run finished", "success")
			if Farm.Repeat then
				say(("waiting %d min for the next run"):format(Farm.RepeatWait))
				if not sleep(Farm.RepeatWait * 60) then break end
				if not seated() then notify("not in the car any more, stopping", "warn"); break end
			end
		until not (Farm.Repeat and alive())
		-- a parked car stays held under the map until Stop
		while alive() and holdCar do task.wait(0.25) end
		Farm.Running = false
		pin, noclip = nil, false
		if not stopFlag then holdCar = nil end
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
	O.Destroy()
	Farm.Notify, Farm.Changed = nil, nil
end

return Farm
