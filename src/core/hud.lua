-- HUD style (v8 "Carbon"): one look for every on-screen tag and pill outside the menu (route pill, robbery tags, loot tags,
-- ESP radar / hover card). Flat graphite, squared 6 px corners, a faint cool hairline, off-white text. No gradients.
local Theme = __import("ui/theme")

local Hud = {
	BG = Color3.fromRGB(14, 16, 20),
	BG_T = 0.12,
	TEXT = Color3.fromRGB(236, 239, 244),
	SUB = Color3.fromRGB(150, 156, 168),
	OFF = Color3.fromRGB(54, 58, 68),
	EDGE = Color3.fromRGB(190, 198, 212),
	FONT = Enum.Font.BuilderSansMedium,
	BOLD = Enum.Font.BuilderSansBold,
}

function Hud.Accent() return Theme.T.accent end

-- makes a frame a HUD card: squared corners (6 px unless a radius is given), a faint hairline. Returns the UIStroke (tint it for state).
-- noGradient is kept for old callers; there is no gradient any more.
function Hud.Glass(f, radius, _noGradient)
	f.BackgroundColor3 = Hud.BG
	f.BackgroundTransparency = Hud.BG_T
	f.BorderSizePixel = 0
	local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, math.min(radius or 6, 8)); c.Parent = f
	local st = Instance.new("UIStroke"); st.Color = Hud.EDGE; st.Transparency = 0.86; st.Thickness = 1; st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border; st.Parent = f
	return st
end

return Hud
