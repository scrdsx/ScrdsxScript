-- atm_probe.lua : finds ATMs and records how a REAL ATM robbery works, so the autofarm can copy it.
-- Run it, walk to an ATM, rob it BY HAND the way you normally do (hold E / punch / whatever it takes), pick up the money, press End.
-- Writes workspace/atm_report.txt (and the clipboard): every tag in the game, everything named like an ATM, every remote you fire,
-- every attribute change near you, your animations at each remote call.
local Players = game:GetService("Players")
local CS = game:GetService("CollectionService")
local UIS = game:GetService("UserInputService")
local lp = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G
if env.AtmProbe then pcall(env.AtmProbe.Finish) end
local T0, out, active, conns = os.clock(), {}, true, {}
local function log(s) out[#out + 1] = ("[+%6.2f] %s"):format(os.clock() - T0, s) end
local function full(i) local ok, r = pcall(game.GetFullName, i); return ok and r or tostring(i) end
local function v3(v) return ("(%.1f,%.1f,%.1f)"):format(v.X, v.Y, v.Z) end
local function posOf(i) if i:IsA("Model") then return i:GetPivot().Position elseif i:IsA("BasePart") then return i.Position end end
local function attrs(i) local t = {} for k, v in pairs(i:GetAttributes()) do t[#t + 1] = k .. "=" .. tostring(v) end table.sort(t) return table.concat(t, ", ") end
local function desc(v)
	if typeof(v) == "Instance" then return full(v) end
	if typeof(v) == "Vector3" then return v3(v) end
	return typeof(v) .. ":" .. tostring(v)
end

-- 1) every tag
local tags = {}
pcall(function() for _, t in ipairs(CS:GetAllTags()) do tags[#tags + 1] = ("%s x%d"):format(t, #CS:GetTagged(t)) end end)
table.sort(tags)
log("TAGS: " .. table.concat(tags, " | "))
-- 2) everything that looks like an ATM / bank machine / vending machine
local found, n = {}, 0
for _, d in ipairs(workspace:GetDescendants()) do
	local nm = d.Name:lower()
	if (nm:find("atm", 1, true) or nm:find("cash machine", 1, true) or nm:find("vending", 1, true)) and (d:IsA("Model") or d:IsA("BasePart")) then
		n = n + 1
		if n <= 25 then
			local ch = {}
			for _, c in ipairs(d:GetChildren()) do ch[#ch + 1] = c.Name .. ":" .. c.ClassName end
			local tg = {}
			pcall(function() for _, t in ipairs(CS:GetTags(d)) do tg[#tg + 1] = t end end)
			local p = posOf(d)
			log(("OBJ %s [%s] at %s tags={%s} attrs={%s} children={%s}"):format(full(d), d.ClassName, p and v3(p) or "?", table.concat(tg, ","), attrs(d), table.concat(ch, ", "):sub(1, 400)))
			found[#found + 1] = d
		end
	end
end
log(("%d ATM-like objects found"):format(n))

-- 3) remotes you fire, with your animations at that moment
pcall(function()
	local old
	old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local m = getnamecallmethod()
		if active and (m == "FireServer" or m == "InvokeServer") and typeof(self) == "Instance" then
			local a, parts = { ... }, {}
			for i = 1, math.min(#a, 6) do parts[#parts + 1] = desc(a[i]) end
			local tr = {}
			pcall(function()
				local hum = lp.Character:FindFirstChildOfClass("Humanoid")
				for _, t in ipairs(hum:FindFirstChildOfClass("Animator"):GetPlayingAnimationTracks()) do tr[#tr + 1] = t.Name end
			end)
			local r = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
			log(("REMOTE %s(%s) me=%s anims={%s}"):format(self.Name, table.concat(parts, ", "), r and v3(r.Position) or "?", table.concat(tr, ",")))
		end
		setnamecallmethod(m)
		return old(self, ...)
	end))
end)

-- 4) attribute changes of ATM-like things near you and of every robbery thing within 40 st
local watched = {}
local function watch(i)
	if watched[i] then return end
	watched[i] = true
	i.AttributeChanged:Connect(function(k) if active then log(("ATTR %s.%s = %s"):format(full(i), k, tostring(i:GetAttribute(k)))) end end)
end
task.spawn(function()
	while active do
		local r = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
		if r then
			for _, d in ipairs(found) do
				local p = d.Parent and posOf(d)
				if p and (p - r.Position).Magnitude < 40 then watch(d) end
			end
			for _, d in ipairs(CS:GetTagged("Money Collect Interactable")) do
				if (d.Position - r.Position).Magnitude < 25 then watch(d) end
			end
			local drops = workspace:FindFirstChild("Drops")
			if drops and not watched[drops] then
				watched[drops] = true
				drops.ChildAdded:Connect(function(c) if active then log("DROP added " .. c.Name .. " at " .. (c:IsA("BasePart") and v3(c.Position) or "?")) end end)
			end
		end
		task.wait(1)
	end
end)

local function finish()
	if not active then return end
	active = false
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	local txt = table.concat(out, "\n")
	pcall(function() setclipboard(txt) end)
	pcall(function() writefile("atm_report.txt", txt) end)
	print("[atm] " .. #out .. " lines -> workspace/atm_report.txt (+ clipboard)")
end
table.insert(conns, UIS.InputBegan:Connect(function(i)
	if i.KeyCode == Enum.KeyCode.End or i.KeyCode == Enum.KeyCode.RightControl or i.KeyCode == Enum.KeyCode.Equals then finish() end
end))
env.AtmProbe = { Finish = finish }
pcall(function() writefile("atm_report.txt", table.concat(out, "\n")) end)
print("[atm] recording. Rob an ATM by hand, then press End / Right Ctrl / = ")
