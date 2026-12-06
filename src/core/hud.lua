-- HUD style (Feyzi 1.1): one look for every on-screen tag and pill outside the menu (route pill, robbery tags, loot tags,
-- ESP radar / hover card). Translucent dark blue-grey plates, rounded corners, a faint white hairline, soft white text, no accent.
local Theme = __import("ui/theme")

local Hud = {
	BG = Color3.fromRGB(15, 18, 25),
	BG_T = 0.16,
	TEXT = Color3.fromRGB(236, 239, 244),
	SUB = Color3.fromRGB(150, 156, 168),
	OFF = Color3.fromRGB(46, 50, 60),
	EDGE = Color3.fromRGB(255, 255, 255),
	FONT = Enum.Font.BuilderSansMedium,
	BOLD = Enum.Font.BuilderSansBold,
}

function Hud.Accent() return Theme.T.accent end

-- makes a frame a HUD card: rounded corners (8 px unless a radius is given, at most 10), a faint hairline. Returns the UIStroke (tint it for state).
-- noGradient is kept for old callers; there is no gradient any more.
function Hud.Glass(f, radius, _noGradient)
	f.BackgroundColor3 = Hud.BG
	f.BackgroundTransparency = Hud.BG_T
	f.BorderSizePixel = 0
	local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, math.min(radius or 8, 10)); c.Parent = f
	local st = Instance.new("UIStroke"); st.Color = Hud.EDGE; st.Transparency = 0.9; st.Thickness = 1; st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border; st.Parent = f
	return st
end

return Hud
