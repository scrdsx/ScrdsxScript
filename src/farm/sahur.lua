-- A little wooden-log character that walks along with the route while the farm tweens the (hidden) body: client-side only, built from
-- plain parts (no asset id, so nothing can fail to load). Shown while the farm walks, fades out shortly after it stops.
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local lp = Players.LocalPlayer

local S = { Enabled = true }

local WOOD = Color3.fromRGB(150, 98, 52)
local DARK = Color3.fromRGB(34, 22, 14)
local WHITE = Color3.fromRGB(245, 245, 240)

local model, parts, conn
local rootCF = CFrame.new()
local shown, hideAt = false, nil
local fade = 1 -- 1 = invisible, 0 = solid
local lastGround, groundAt = nil, 0

local function part(name, shape, size, color, mat)
	local p = Instance.new("Part")
	p.Name = name; p.Shape = shape; p.Size = size; p.Color = color; p.Material = mat or Enum.Material.Wood
	p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false; p.CastShadow = false; p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
	p.Transparency = 1
	p.Parent = model
	return p
end

local function build()
	if model then return end
	model = Instance.new("Model")
	model.Name = tostring(math.random(1e6, 9e6))
	parts = {
		body = part("b", Enum.PartType.Cylinder, Vector3.new(4.6, 2.2, 2.2), WOOD),
		eyeL = part("el", Enum.PartType.Cylinder, Vector3.new(0.12, 0.8, 0.8), WHITE, Enum.Material.SmoothPlastic),
		eyeR = part("er", Enum.PartType.Cylinder, Vector3.new(0.12, 0.8, 0.8), WHITE, Enum.Material.SmoothPlastic),
		pupL = part("pl", Enum.PartType.Cylinder, Vector3.new(0.12, 0.34, 0.34), DARK, Enum.Material.SmoothPlastic),
		pupR = part("pr", Enum.PartType.Cylinder, Vector3.new(0.12, 0.34, 0.34), DARK, Enum.Material.SmoothPlastic),
		mouth = part("m", Enum.PartType.Block, Vector3.new(1.1, 0.3, 0.1), DARK, Enum.Material.SmoothPlastic),
		armL = part("al", Enum.PartType.Block, Vector3.new(0.4, 2.0, 0.4), WOOD),
		armR = part("ar", Enum.PartType.Block, Vector3.new(0.4, 2.0, 0.4), WOOD),
		legL = part("ll", Enum.PartType.Block, Vector3.new(0.5, 1.9, 0.5), WOOD),
		legR = part("lr", Enum.PartType.Block, Vector3.new(0.5, 1.9, 0.5), WOOD),
		bat = part("bt", Enum.PartType.Cylinder, Vector3.new(3.4, 0.5, 0.5), Color3.fromRGB(190, 140, 80)),
	}
	-- the only things that get a different transparency target than the shared fade
	model.Parent = workspace.Terrain
end

local function setFade(a)
	fade = a
	if not parts then return end
	for _, p in pairs(parts) do p.Transparency = a end
end

local function groundY(pos)
	if os.clock() - groundAt < 0.15 and lastGround then return lastGround end
	groundAt = os.clock()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model, lp.Character }
	local hit = workspace:Raycast(pos + Vector3.new(0, 40, 0), Vector3.new(0, -120, 0), params)
	lastGround = hit and hit.Position.Y or pos.Y
	return lastGround
end

local function pose(t)
	local swing = math.sin(t * 7) * 0.7
	local bob = math.abs(math.sin(t * 7)) * 0.25
	local r = rootCF * CFrame.new(0, bob, 0)
	parts.body.CFrame = r * CFrame.new(0, 4.0, 0) * CFrame.Angles(0, 0, math.pi / 2)
	local fz = -1.12 -- the face is on the front (-Z)
	local face = CFrame.Angles(0, math.pi / 2, 0)
	parts.eyeL.CFrame = r * CFrame.new(-0.5, 4.9, fz) * face
	parts.eyeR.CFrame = r * CFrame.new(0.5, 4.9, fz) * face
	parts.pupL.CFrame = r * CFrame.new(-0.5, 4.9, fz - 0.08) * face
	parts.pupR.CFrame = r * CFrame.new(0.5, 4.9, fz - 0.08) * face
	parts.mouth.CFrame = r * CFrame.new(0, 4.0, fz)
	local shL = r * CFrame.new(-1.3, 5.0, 0) * CFrame.Angles(-swing, 0, 0)
	local shR = r * CFrame.new(1.3, 5.0, 0) * CFrame.Angles(swing * 0.5 - 0.9, 0, 0) -- the bat arm is held forward
	parts.armL.CFrame = shL * CFrame.new(0, -1, 0)
	parts.armR.CFrame = shR * CFrame.new(0, -1, 0)
	parts.bat.CFrame = shR * CFrame.new(0, -1.9, -0.5) * CFrame.Angles(math.rad(25), 0, math.pi / 2)
	parts.legL.CFrame = r * CFrame.new(-0.5, 1.9, 0) * CFrame.Angles(swing, 0, 0) * CFrame.new(0, -0.95, 0)
	parts.legR.CFrame = r * CFrame.new(0.5, 1.9, 0) * CFrame.Angles(-swing, 0, 0) * CFrame.new(0, -0.95, 0)
end

local function ensureLoop()
	if conn then return end
	conn = RunService.Heartbeat:Connect(function()
		if not parts then return end
		-- fade towards the wanted state (0.25 s in, 0.5 s out)
		local goal = (shown and S.Enabled) and 0 or 1
		if hideAt and os.clock() > hideAt then shown, hideAt = false, nil end
		if fade ~= goal then
			local step = goal < fade and 0.1 or 0.05
			setFade(goal < fade and math.max(goal, fade - step) or math.min(goal, fade + step))
		end
		pose(os.clock())
		if fade >= 1 and not shown then
			conn:Disconnect(); conn = nil
		end
	end)
end

-- feet position of the route point and the direction the body goes in
function S.Move(feet, dir)
	if not S.Enabled then return end
	build()
	local gy = groundY(feet)
	local pos = Vector3.new(feet.X, math.max(gy, feet.Y - 6), feet.Z)
	local look = dir and Vector3.new(dir.X, 0, dir.Z)
	if look and look.Magnitude > 0.05 then rootCF = CFrame.lookAt(pos, pos + look.Unit) else rootCF = CFrame.new(pos) * (rootCF - rootCF.Position) end
	shown, hideAt = true, nil
	ensureLoop()
end

-- fades out `after` seconds from now unless Move is called again
function S.Hide(after) hideAt = os.clock() + (after or 0.7) end

function S.Destroy()
	if conn then conn:Disconnect(); conn = nil end
	if model then pcall(function() model:Destroy() end) end
	model, parts, shown, hideAt, fade = nil, nil, false, nil, 1
end

return S
