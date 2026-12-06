-- UI theme: the colour tokens every part of the window is drawn with, and the maths that turns two picked colours (accent, background)
-- into a whole palette. ui/window.lua applies a palette (every bound colour is recomputed).
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local function pickFont(n, fb) local ok, f = pcall(function() return Enum.Font[n] end); return (ok and f) or fb end
local T = {
	-- Feyzi: near-black violet-tinted surfaces, soft white text, a pink -> orange gradient accent (gradA -> gradB)
	bg = Color3.fromRGB(10, 10, 14),
	side = Color3.fromRGB(13, 13, 18),
	panel = Color3.fromRGB(16, 16, 22),
	elem = Color3.fromRGB(25, 25, 33),
	hover = Color3.fromRGB(32, 32, 42),
	stroke = Color3.fromRGB(33, 33, 44),
	text = Color3.fromRGB(244, 242, 247),
	sub = Color3.fromRGB(162, 159, 174),
	dim = Color3.fromRGB(106, 103, 120),
	accent = Color3.fromRGB(255, 92, 128),
	accentDim = Color3.fromRGB(42, 22, 31),
	off = Color3.fromRGB(58, 57, 72),
	chip = Color3.fromRGB(255, 190, 204),
	gradA = Color3.fromRGB(255, 77, 128),
	gradB = Color3.fromRGB(255, 154, 84),
	strokeOn = Color3.fromRGB(112, 44, 66),
	font = pickFont("BuilderSansMedium", Enum.Font.Gotham),
	bold = pickFont("BuilderSansBold", Enum.Font.GothamBold),
	semi = pickFont("BuilderSansBold", Enum.Font.GothamBold),
	title = pickFont("MontserratBold", pickFont("BuilderSansExtraBold", Enum.Font.GothamBold)),
	black = pickFont("MontserratBlack", pickFont("BuilderSansExtraBold", Enum.Font.GothamBlack)),
	mono = pickFont("RobotoMono", Enum.Font.Code),
}

local Theme = { T = T }
local PALETTE_KEYS = { "accent", "accentDim", "chip", "gradA", "gradB", "strokeOn", "bg", "side", "panel", "elem", "hover", "stroke", "off", "dim" }
local function lift(c, d) return Color3.fromRGB(math.clamp(c.R * 255 + d, 0, 255), math.clamp(c.G * 255 + d, 0, 255), math.clamp(c.B * 255 + d, 0, 255)) end
local DEFAULT_P = {}
for _, k in ipairs(PALETTE_KEYS) do DEFAULT_P[k] = T[k] end
local curP = {}
for k, v in pairs(DEFAULT_P) do curP[k] = v end

-- every colour of the theme derived from two picked colours
function Theme.Palette(accent, bg)
	if not accent and not bg then return DEFAULT_P end
	accent, bg = accent or DEFAULT_P.accent, bg or DEFAULT_P.bg
	return {
		accent = accent, accentDim = bg:Lerp(accent, .15), chip = accent:Lerp(WHITE, .55), gradA = accent,
		gradB = (function() local h, s_, v = accent:ToHSV(); return Color3.fromHSV((h + .07) % 1, math.max(s_ * .9, .2), math.min(v * 1.05, 1)) end)(),
		strokeOn = bg:Lerp(accent, .38),
		bg = bg, side = lift(bg, 3), panel = lift(bg, 7), elem = lift(bg, 15), hover = lift(bg, 22), stroke = lift(bg, 20), off = lift(bg, 43), dim = lift(bg, 85),
	}
end

local function ckey(c) return math.floor(c.R * 255 + .5) .. "," .. math.floor(c.G * 255 + .5) .. "," .. math.floor(c.B * 255 + .5) end

-- recolour everything under root whose colour is a key of map (key -> new Color3); used for the HUD pieces outside the window
function Theme.Remap(root, map)
	local function fix(c) return map[ckey(c)] end
	local function visit(o)
		pcall(function()
			if o:IsA("GuiObject") then
				local n = fix(o.BackgroundColor3); if n then o.BackgroundColor3 = n end
				if o:IsA("ImageLabel") or o:IsA("ImageButton") then local ic = fix(o.ImageColor3); if ic then o.ImageColor3 = ic end end
				if o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox") then local t = fix(o.TextColor3); if t then o.TextColor3 = t end end
			elseif o:IsA("UIStroke") then
				local n = fix(o.Color); if n then o.Color = n end
			end
		end)
	end
	visit(root)
	for _, o in ipairs(root:GetDescendants()) do visit(o) end
end

function Theme.PaletteMap(old, new_)
	local map = {}
	for _, k in ipairs(PALETTE_KEYS) do
		if old[k] and new_[k] and ckey(old[k]) ~= ckey(new_[k]) then map[ckey(old[k])] = new_[k] end
	end
	return map
end

Theme.KEYS, Theme.cur = PALETTE_KEYS, curP
return Theme
