-- WeaveTrainer: the minigame window.
-- A pseudo-3D lane seen from behind your character, the coach cue, Auto
-- Shot / melee / mana bars, a top-down position bar with the perfect
-- "ghost", a cast bar, ground targeting for throws, an ability grid,
-- wasted-time tracking and results.

local ADDON, ns = ...
local Engine = ns.Engine

local UI = {}
ns.UI = UI

local max, min, floor, sin = math.max, math.min, math.floor, math.sin

local FRAME_W, FRAME_H = 600, 566
local VIEW_W, VIEW_H = 576, 250
local BAR_W, TIMELINE_SECS = 340, 6
local ICON = 34

-- Camera: CAM_BACK yards behind you, CAM_H yards up. Depth z is measured from the camera.
local CAM_BACK, CAM_H, FOCAL = 6, 1.6, 600
local HORIZON = floor(VIEW_H * 0.74)
local Z_MIN = CAM_H * FOCAL / HORIZON + 0.05 -- the depth where the ground meets the bottom edge
local LANE = 2.6
local RB_W, RB_H = 110, 25 -- Appel's readout size
local DUMMY_X = 0.7

local function project(z, x, h)
	local s = FOCAL / z
	return VIEW_W / 2 + x * s, HORIZON - (CAM_H - h) * s, s
end

local ZONE_INFO = {
	MELEE = { "MELEE", 0.35, 1.0, 0.35 },
	DEAD  = { "DEAD ZONE", 1.0, 0.25, 0.25 },
	WEAVE = { "SHOOTING SPOT", 1.0, 0.82, 0.2 },
	RANGE = { "RANGE", 0.55, 0.75, 1.0 },
	FAR   = { "TOO FAR", 0.6, 0.6, 0.6 },
}

-- Cue text, colour, and the action whose key is shown with it.
local CUES = {
	IN      = { "GO IN", 0.3, 1.0, 0.3, "fwd" },
	HIT     = { "SWING...", 1.0, 0.85, 0.1 },
	ATTACK  = { "ATTACK", 1.0, 0.85, 0.1, "startattack" },
	FINISH  = { "MELEE GCD FIRST", 1.0, 0.85, 0.1 },
	OUT     = { "GO OUT", 1.0, 0.5, 0.1, "back" },
	BACK    = { "STEP BACK", 1.0, 0.5, 0.1, "back" },
	STOP    = { "STOP", 1.0, 1.0, 1.0 },
	AUTO    = { "AUTO SHOT", 0.45, 0.75, 1.0, "autoshot" },
	SHOOT   = { "STAND STILL", 0.45, 0.75, 1.0 },
	WAIT    = { "WAIT", 0.7, 0.7, 0.7 },
	CLOSER  = { "MOVE CLOSER", 0.3, 1.0, 0.3, "fwd" },
	STAYOUT = { "STAY OUT", 1.0, 0.3, 0.3 },
	FAR     = { "TOO FAR", 1.0, 0.25, 0.25, "fwd" },
}

-- The ability grid: 3 rows of 6. Row 1 is always there; rows 2-3 in the full rotation.
local GRID = {
	{ "raptor", "autoshot", "kick", "mongoose", "wingclip", "immolation" },
	{ "serpent", "arcane", "multi", "aimed", "rapidfire", "mark" },
	{ "manapot", "rune", "frenzy", "sapper", "ezthro", "dynamite" },
}

UI.DURATIONS = { 30, 60, 120, 180, 300, 0 } -- 0 = free mode (endless)
local MODES = { "weave", "rotation" }
local ENCOUNTERS = { "dummy", "boss", "moving" }
local MODE_LABEL = { weave = "Weaving", rotation = "Rotation" }
local ENC_LABEL = { dummy = "Dummy", boss = "Boss", moving = "Drifting" }

------------------------------------------------------------------------
-- helpers

local function tex(parent, layer, sub, r, g, b, a)
	local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
	t:SetColorTexture(r or 1, g or 1, b or 1, a or 1)
	return t
end
UI.tex = tex

local function text(parent, template, size, flags)
	local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
	if size then
		local font = fs:GetFont()
		fs:SetFont(font, size, flags or "OUTLINE")
	end
	return fs
end
UI.text = text

local function button(parent, label, w, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, 22)
	b:SetText(label)
	b:SetScript("OnClick", onClick)
	return b
end
UI.button = button

local function makeBar(parent, w, h, r, g, b)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetSize(w, h)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetStatusBarColor(r, g, b)
	bar:SetMinMaxValues(0, 1)
	bar.bg = tex(bar, "BACKGROUND", 0, 0, 0, 0, 0.6)
	bar.bg:SetAllPoints()
	bar.label = text(bar, "GameFontHighlightSmall")
	bar.label:SetPoint("LEFT", 6, 0)
	bar.right = text(bar, "GameFontHighlightSmall")
	bar.right:SetPoint("RIGHT", -6, 0)
	return bar
end

local function setProp(frame, propagate)
	-- Keyboard propagation can't be changed in combat; the trainer pauses in combat anyway.
	if not InCombatLockdown() and frame.SetPropagateKeyboardInput then
		frame:SetPropagateKeyboardInput(propagate)
	end
end

-- The key that does `action`: a macro that does it if there is one with a key, else the built-in.
local function keyLabel(action)
	if action == "fwd" or action == "back" or action == "start" then
		return ns.Keybinds.Pretty(ns.Keybinds.First(action))
	end
	return ns.Macros.KeyFor(action)
end
UI.KeyLabel = keyLabel

local function abilityName(id)
	local a = ns.Data.abilities[id]
	if id == "autoshot" then return "Auto Shot" end
	return a and a.name or id
end

------------------------------------------------------------------------
-- window

function UI:Create()
	if self.frame then return end
	local db = ns.db

	local f = CreateFrame("Frame", "WeaveTrainerFrame", UIParent)
	self.frame = f
	f:SetSize(FRAME_W, FRAME_H)
	f:SetFrameStrata("HIGH")
	f:SetClampedToScreen(true)
	f:SetScale(db.scale or 1)
	if db.pos then
		f:SetPoint(db.pos[1], UIParent, db.pos[4] or db.pos[1], db.pos[2], db.pos[3])
	else
		f:SetPoint("CENTER")
	end
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(frame)
		frame:StopMovingOrSizing()
		UI:SavePosition()
	end)
	f:Hide()

	local bg = tex(f, "BACKGROUND", 0, 0.05, 0.05, 0.07, 0.94)
	bg:SetAllPoints()
	for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
		{ "TOPLEFT", "BOTTOMLEFT", "w" }, { "TOPRIGHT", "BOTTOMRIGHT", "w" } }) do
		local line = tex(f, "BORDER", 0, 0.45, 0.38, 0.2, 1)
		line:SetPoint(e[1]); line:SetPoint(e[2])
		if e[3] == "h" then line:SetHeight(1) else line:SetWidth(1) end
	end

	local title = text(f, "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -8)
	title:SetText("Weave Trainer  |cff999999- hunter melee weaving|r")

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)

	self:CreateView(f)
	self:CreateHud(f)
	self:CreateResults()
	self:CreateTargeting()
	self:CreateResizeGrip(f)

	f:EnableKeyboard(true)
	f:SetScript("OnKeyDown", function(_, key) UI:OnKey(key, true) end)
	f:SetScript("OnKeyUp", function(_, key) UI:OnKey(key, false) end)
	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", function(_, delta) UI:OnWheel(delta) end)
	f:SetScript("OnShow", function() UI:OnShow() end)
	f:SetScript("OnHide", function() UI:OnHide() end)
	f:SetScript("OnUpdate", function(_, elapsed) UI:OnUpdate(elapsed) end)

	self:NewEngine()
	self:BuildKeymap()
end

------------------------------------------------------------------------
-- size: the whole window scales, so the layout keeps its proportions

local MIN_SCALE, MAX_SCALE = 0.5, 2.0

function UI:SavePosition()
	local f = self.frame
	local left, top = f:GetLeft(), f:GetTop()
	if not left or not top then return end
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
	ns.db.pos = { "TOPLEFT", left, top, "BOTTOMLEFT" }
	ns.db.scale = f:GetScale()
end

function UI:SetWindowScale(scale)
	local f = self.frame
	scale = max(MIN_SCALE, min(MAX_SCALE, scale))
	local left, top = f:GetLeft(), f:GetTop()
	local old = f:GetScale()
	f:SetScale(scale)
	if left and top then
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / scale, top * old / scale)
	end
	self:SavePosition()
end

function UI:CreateResizeGrip(f)
	local grip = CreateFrame("Button", nil, f)
	self.grip = grip
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -2, 2)
	grip:SetFrameLevel(f:GetFrameLevel() + 30)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:RegisterForClicks("LeftButtonUp")
	grip:SetScript("OnMouseDown", function(self, b) if b == "LeftButton" then self.sizing = true end end)
	grip:SetScript("OnMouseUp", function(self) self.sizing = false; UI:SavePosition() end)
	grip:SetScript("OnDoubleClick", function() UI:SetWindowScale(1) end)
	grip:SetScript("OnUpdate", function(self)
		if not self.sizing then return end
		if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
			self.sizing = false
			UI:SavePosition()
			return
		end
		local es = f:GetEffectiveScale()
		local left, top = f:GetLeft() * es, f:GetTop() * es
		local cx, cy = GetCursorPosition()
		local wantEff = (((cx - left) / FRAME_W) + ((top - cy) / FRAME_H)) / 2
		UI:SetWindowScale(wantEff / (es / f:GetScale()))
	end)
	grip:SetScript("OnEnter", function(self)
		if GameTooltip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText("Drag to resize\nDouble-click: reset size")
			GameTooltip:Show()
		end
	end)
	grip:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

------------------------------------------------------------------------
-- engine

-- The settings for a drill: saved settings, then overrides (a challenge,
-- the tutorial), then the latency.
function UI:DrillSettings(overrides)
	local s = {}
	for k, v in pairs(ns.db.settings) do s[k] = v end
	for k, v in pairs(overrides or {}) do s[k] = v end
	if ns.db.usePing and GetNetStats then
		local _, _, home, world = GetNetStats()
		local ms = max(home or 0, world or 0)
		if ms > 0 then s.latency = ms end
	end
	return s
end

function UI:NewEngine(overrides)
	local settings = self:DrillSettings(overrides)
	local seed = floor((GetTime and GetTime() or 1) * 1000) % 100000 + 1
	local eng = Engine.New(settings, seed)
	eng.onEvent = function(ev, ...) UI:OnEngineEvent(ev, ...) end
	self.eng = eng
	self.drillSettings, self.seed = settings, seed
	self.ghost, self.ghostIdx = nil, 1
	self:CancelTargeting()
	if self.windupTex then self:LayoutBars() end
	if self.results then self.results:Hide() end
	if self.frame then self:RefreshButtons() end
end

-- Start the drill, and work out the perfect ghost for it first.
function UI:StartDrill()
	local eng = self.eng
	-- The ghost is needed for the replay too, so it's always worked out.
	local ok, rec = pcall(Engine.RunGhost, self.drillSettings, self.seed)
	if ok then self.ghost, self.ghostIdx = rec, 1 end
	eng:Start()
	ns.Extras.Cue(nil)
end

function UI:BuildKeymap()
	local KB = ns.Keybinds
	self.keymap, self.heldByBase = {}, {}
	for _, a in ipairs(KB.AllActions()) do
		local action = a.id
		for _, k in pairs(KB.Keys(action)) do
			self.keymap[k] = action
			if KB.HELD[action] then
				local base = KB.BaseKey(k)
				self.heldByBase[base] = self.heldByBase[base] or {}
				self.heldByBase[base][action] = true
			end
		end
	end
	if self.frame then self:RefreshButtons() end
end

------------------------------------------------------------------------
-- the pseudo-3D view

function UI:CreateView(f)
	local view = CreateFrame("Frame", nil, f)
	self.view = view
	view:SetSize(VIEW_W, VIEW_H)
	view:SetPoint("TOP", 0, -28)
	if view.SetClipsChildren then view:SetClipsChildren(true) end

	local sky = tex(view, "BACKGROUND", 0, 0.09, 0.11, 0.17, 1)
	sky:SetPoint("TOPLEFT"); sky:SetPoint("BOTTOMRIGHT", view, "TOPRIGHT", 0, -(VIEW_H - HORIZON))
	local ground = tex(view, "BACKGROUND", 0, 0.15, 0.13, 0.09, 1)
	ground:SetPoint("BOTTOMLEFT"); ground:SetPoint("TOPRIGHT", view, "BOTTOMRIGHT", 0, HORIZON)
	local horizon = tex(view, "BACKGROUND", 1, 0.3, 0.3, 0.35, 1)
	horizon:SetHeight(1)
	horizon:SetPoint("LEFT", view, "BOTTOMLEFT", 0, HORIZON)
	horizon:SetPoint("RIGHT", view, "BOTTOMRIGHT", 0, HORIZON)

	self.bands = {
		melee = tex(view, "ARTWORK", 0, 0.2, 0.8, 0.2, 0.30),
		dead  = tex(view, "ARTWORK", 0, 0.9, 0.15, 0.15, 0.35),
		spot  = tex(view, "ARTWORK", 0, 1.0, 0.8, 0.1, 0.35),
		range = tex(view, "ARTWORK", 0, 0.3, 0.5, 0.9, 0.16),
	}
	self.marks = {}
	for _, yd in ipairs({ "melee", "min", 15, 20, 25, 30, 35 }) do
		local line = tex(view, "ARTWORK", 1, 1, 1, 1, 0.25)
		line:SetHeight(1)
		self.marks[#self.marks + 1] = { yd = yd, line = line, label = text(view, "GameFontDisableSmall") }
	end

	local d = {}
	self.dummy = d
	d.shadow = tex(view, "ARTWORK", 2, 0, 0, 0, 0.45)
	d.base = tex(view, "ARTWORK", 3, 0.25, 0.17, 0.08, 1)
	d.post = tex(view, "ARTWORK", 3, 0.42, 0.28, 0.13, 1)
	d.arms = tex(view, "ARTWORK", 4, 0.42, 0.28, 0.13, 1)
	d.body = tex(view, "ARTWORK", 5, 0.78, 0.66, 0.38, 1)
	d.belt = tex(view, "ARTWORK", 6, 0.35, 0.22, 0.1, 1)
	d.head = tex(view, "ARTWORK", 5, 0.82, 0.71, 0.42, 1)
	d.parts = { "body", "head" }
	d.flash, d.shake = 0, 0

	-- Ground targeting circle (drawn on the lane).
	self.reticle = tex(view, "ARTWORK", 7, 0.3, 1, 0.3, 0.45)
	self.reticle:Hide()

	-- A DressUpModel (a PlayerModel that can also take weapons out and swap
	-- items), falling back to a plain PlayerModel.
	local okModel, model = pcall(CreateFrame, "DressUpModel", nil, view)
	if not okModel or not model then model = CreateFrame("PlayerModel", nil, view) end
	self.model = model
	if model.SetScript then
		pcall(model.SetScript, model, "OnModelLoaded", function(self)
			-- A (re)loaded model has its weapons put away and its animation reset:
			-- take them out again (without swapping items again, which reloads it).
			if UI.modelHeld and UI.modelHeld ~= "none" and self.SetSheathed then pcall(self.SetSheathed, self, false) end
			UI.modelAnim = nil
		end)
	end
	model:SetSize(190, 240)
	model:SetPoint("BOTTOM", view, "BOTTOM", -170, -18)
	model:SetFrameLevel(view:GetFrameLevel() + 2)
	self.modelAnim, self.modelFacing = nil, nil

	local fx = CreateFrame("Frame", nil, view)
	self.fx = fx
	fx:SetAllPoints()
	fx:SetFrameLevel(view:GetFrameLevel() + 5)

	self.arrows = {}
	for i = 1, 3 do
		local a
		if fx.CreateLine then
			a = fx:CreateLine(nil, "OVERLAY")
			a:SetThickness(2)
			a:SetColorTexture(1, 0.95, 0.75, 1)
		else
			a = tex(fx, "OVERLAY", 0, 1, 0.95, 0.75, 1)
			a:SetSize(6, 6)
		end
		a:Hide()
		a.t = -1
		self.arrows[i] = a
	end
	self.slashes = {}
	for i = 1, 3 do
		local sl = tex(fx, "OVERLAY", 1, 1, 0.6, 0.2, 0.9)
		sl:Hide()
		sl.t = -1
		self.slashes[i] = sl
	end
	self.boom = tex(fx, "OVERLAY", 2, 1, 0.55, 0.1, 0.8)
	self.boom:Hide()
	self.boom.t = -1

	self.floats = {}
	for i = 1, 12 do
		local fs = text(fx, "GameFontNormalLarge", 16)
		fs:Hide()
		fs.t = -1
		self.floats[i] = fs
	end
	self.floatIdx = 0

	self.cue = text(fx, "GameFontNormalHuge", 28, "THICKOUTLINE")
	self.cue:SetPoint("TOP", 0, -8)
	self.cueSub = text(fx, "GameFontHighlight", 13)
	self.cueSub:SetPoint("TOP", self.cue, "BOTTOM", 0, -2)
	self.cueSub:SetWidth(VIEW_W - 40)

	self.feedback = text(fx, "GameFontNormalLarge", 16)
	self.feedback:SetPoint("TOP", self.cueSub, "BOTTOM", 0, -4)
	self.feedback.t = -1

	self.warnText = text(fx, "GameFontNormalHuge", 18, "OUTLINE")
	self.warnText:SetTextColor(1, 0.5, 0.1)
	self.warnText:SetPoint("CENTER", 0, 20)
	self.warnText.t = -1

	self.err = text(fx, "GameFontNormalLarge", 15)
	self.err:SetTextColor(1, 0.25, 0.25)
	self.err:SetPoint("CENTER", 0, -10)
	self.err.t = -1

	self.distText = text(fx, "GameFontNormalLarge", 15)
	self.distText:SetPoint("BOTTOMRIGHT", -10, 8)
	self.stateText = text(fx, "GameFontHighlightSmall")
	self.stateText:SetPoint("BOTTOMRIGHT", self.distText, "TOPRIGHT", 0, 4)
	self.stateText:SetJustifyH("RIGHT")
	self.timeText = text(fx, "GameFontHighlight", 15)
	self.timeText:SetPoint("TOPRIGHT", -10, -8)
	self.streakText = text(fx, "GameFontNormal", 13)
	self.streakText:SetPoint("TOPLEFT", 10, -8)

	-- Cast bar (Multi-Shot, Aimed Shot, thrown explosives).
	local cb = makeBar(fx, 220, 14, 1, 0.75, 0.1)
	self.castBar = cb
	cb:SetPoint("BOTTOM", 40, 66)
	cb.queue = tex(cb, "ARTWORK", 3, 1, 1, 1, 0.25) -- spell queue window (last 0.4 s)
	cb.queue:SetPoint("TOPRIGHT"); cb.queue:SetPoint("BOTTOMRIGHT")
	cb:Hide()
	cb.flash = 0

	-- Range readout, after Appel Swings Forever: one box showing the band
	-- you're in, its colour carrying the distance. In the dead zone its text
	-- and fill give way to the dead-zone meter: a row of blocks on a dark
	-- background, empty where Auto Shot stops reaching and filling as you
	-- close in to melee.
	local rbox = CreateFrame("Frame", nil, fx)
	self.rangeBox = rbox
	rbox:SetSize(RB_W, RB_H)
	rbox:SetPoint("BOTTOM", fx, "BOTTOM", 40, 30)
	rbox.bg = tex(rbox, "BACKGROUND", 0, 0.2, 0.2, 0.2, 0.9)
	rbox.bg:SetAllPoints()
	rbox.edge = {}
	for i, e in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
		{ "TOPLEFT", "BOTTOMLEFT", "w" }, { "TOPRIGHT", "BOTTOMRIGHT", "w" } }) do
		local l = tex(rbox, "BORDER", 0, 0, 0, 0, 1)
		l:SetPoint(e[1]); l:SetPoint(e[2])
		if e[3] == "h" then l:SetHeight(1) else l:SetWidth(1) end
	end
	rbox.text = text(rbox, "GameFontHighlight", 12)
	rbox.text:SetPoint("CENTER")
	rbox.blocks, rbox.lits = {}, {}
	for i = 1, 40 do
		local b = tex(rbox, "ARTWORK", 0, 1, 1, 1, 1)
		local l = tex(rbox, "ARTWORK", 1, 1, 1, 1, 1)
		b:Hide(); l:Hide()
		rbox.blocks[i], rbox.lits[i] = b, l
	end
	rbox.p = 0
	self.lightText = text(fx, "GameFontHighlightSmall")
	self.lightText:SetPoint("BOTTOM", rbox, "TOP", 0, 3)
end

local function placeBand(view, t, zFar, zNear, halfW)
	if zFar <= Z_MIN + 0.05 or zNear >= zFar then t:Hide(); return end
	zNear = max(zNear, Z_MIN)
	local xn1, yn = project(zNear, -halfW, 0)
	local xn2 = project(zNear, halfW, 0)
	local xf1, yf = project(zFar, -halfW, 0)
	if yf - yn < 1 then yf = yn + 1 end
	t:ClearAllPoints()
	t:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", xn1, yn)
	t:SetPoint("TOPRIGHT", view, "BOTTOMLEFT", xn2, yf)
	if t.SetVertexOffset then
		local inset = xf1 - xn1
		t:SetVertexOffset(1, inset, 0)
		t:SetVertexOffset(3, -inset, 0)
	end
	t:Show()
end

local function placeRect(view, t, z, x1, x2, h1, h2, dx)
	local ax, ay = project(z, x1, h1)
	local bx, by = project(z, x2, h2)
	dx = dx or 0
	t:ClearAllPoints()
	t:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", ax + dx, ay)
	t:SetPoint("TOPRIGHT", view, "BOTTOMLEFT", max(bx, ax + 1) + dx, max(by, ay + 1))
end

function UI:DrawScene()
	local eng, s, view = self.eng, self.eng.s, self.view
	local D = eng.dist + CAM_BACK
	local function z(yd) return D - yd end
	local spot = eng:Spot()

	local colors = ns.db.worldColors
	if colors then
		placeBand(view, self.bands.melee, z(0), z(s.meleeRange), LANE)
		placeBand(view, self.bands.dead, z(s.meleeRange), z(s.minRange), LANE)
		placeBand(view, self.bands.spot, z(s.minRange), z(spot + 0.5), LANE)
		placeBand(view, self.bands.range, z(spot + 0.5), z(s.maxRange), LANE)
	else
		for _, b in pairs(self.bands) do b:Hide() end
	end

	for _, m in ipairs(self.marks) do
		local yd = (m.yd == "min" and s.minRange) or (m.yd == "melee" and s.meleeRange) or m.yd
		local zz = z(yd)
		if colors and zz > Z_MIN then
			local x1, y = project(zz, -LANE, 0)
			local x2 = project(zz, LANE, 0)
			m.line:ClearAllPoints()
			m.line:SetPoint("LEFT", view, "BOTTOMLEFT", x1, y)
			m.line:SetPoint("RIGHT", view, "BOTTOMLEFT", x2, y)
			m.line:Show()
			m.label:SetText(("%gyd"):format(floor(yd * 100 + 0.5) / 100))
			m.label:ClearAllPoints()
			m.label:SetPoint("RIGHT", view, "BOTTOMLEFT", x1 - 4, y)
			m.label:Show()
		else
			m.line:Hide(); m.label:Hide()
		end
	end

	local d = self.dummy
	local dx = 0
	if d.shake > 0 then dx = sin(d.shake * 60) * d.shake * 14 end
	local X = DUMMY_X
	local big = s.targetSize == "large" and 1.35 or 1
	placeRect(view, d.shadow, D, X - 0.7 * big, X + 0.7 * big, -0.05, 0.03)
	placeRect(view, d.base, D, X - 0.45 * big, X + 0.45 * big, 0, 0.12)
	placeRect(view, d.post, D, X - 0.09 * big, X + 0.09 * big, 0.1, 1.0 * big, dx * 0.4)
	placeRect(view, d.body, D, X - 0.38 * big, X + 0.38 * big, 0.85 * big, 1.7 * big, dx)
	placeRect(view, d.belt, D, X - 0.39 * big, X + 0.39 * big, 1.05 * big, 1.13 * big, dx)
	placeRect(view, d.arms, D, X - 0.85 * big, X + 0.85 * big, 1.42 * big, 1.54 * big, dx)
	placeRect(view, d.head, D, X - 0.22 * big, X + 0.22 * big, 1.74 * big, 2.15 * big, dx)
	local fl = d.flash
	for _, k in ipairs(d.parts) do
		if fl > 0 then d[k]:SetVertexColor(1, 1 - fl * 0.5, 1 - fl * 0.7) else d[k]:SetVertexColor(1, 1, 1) end
	end
	self.dummyChestX, self.dummyChestY = project(D, X, 1.3)
	self.dummyHeadX, self.dummyHeadY = project(D, X, 2.3 * big)

	-- Targeting circle: a patch of ground `radius` yards around the aimed point.
	local tg = self.targeting
	if tg and tg.point then
		local r = tg.radius
		placeBand(view, self.reticle, z(tg.point - r), z(tg.point + r), r)
		local hits = tg.point <= r + eng:BossReach()
		local inRange = math.abs(eng.dist - tg.point) <= tg.range
		if not inRange then self.reticle:SetColorTexture(1, 0.2, 0.2, 0.45)
		elseif hits then self.reticle:SetColorTexture(0.3, 1, 0.3, 0.45)
		else self.reticle:SetColorTexture(1, 0.85, 0.2, 0.4) end
	else
		self.reticle:Hide()
	end
end

------------------------------------------------------------------------
-- ground targeting

function UI:CreateTargeting()
	-- A click catcher over the view, only shown while you're aiming a throw.
	local c = CreateFrame("Button", nil, self.view)
	self.catcher = c
	c:SetAllPoints()
	c:SetFrameLevel(self.view:GetFrameLevel() + 30)
	c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	c:SetScript("OnClick", function(_, b)
		if b == "RightButton" then UI:CancelTargeting() else UI:Throw() end
	end)
	c:Hide()
end

-- Where the mouse points on the lane, in yards from the boss (nil if not on the ground).
function UI:CursorPoint()
	local view = self.view
	if not view or not view.GetLeft or not view:GetLeft() then return nil end
	local x, y = GetCursorPosition()
	local sc = view:GetEffectiveScale()
	local vx, vy = x / sc - view:GetLeft(), y / sc - view:GetBottom()
	if vx < 0 or vx > VIEW_W or vy < 0 or vy >= HORIZON - 2 then return nil end
	local zz = CAM_H * FOCAL / (HORIZON - vy)
	return (self.eng.dist + CAM_BACK) - zz
end

function UI:BeginTargeting(id)
	local a = ns.Data.abilities[id]
	self.targeting = { id = id, radius = a.radius or 5, range = a.maxRange or 30 }
	self.catcher:Show()
	self:Feedback(("Click the ground to throw %s  (right-click / Esc cancels)"):format(a.name), 1, 0.85, 0.2)
end

function UI:CancelTargeting()
	self.targeting = nil
	if self.catcher then self.catcher:Hide() end
	if self.reticle then self.reticle:Hide() end
end

function UI:Throw()
	local tg = self.targeting
	if not tg then return end
	local point = self:CursorPoint()
	self:CancelTargeting()
	if not point then self.eng:Error("Invalid target"); return end
	self:Later(function() self.eng:Press(tg.id, { kind = "ground", dist = point }) end)
end

------------------------------------------------------------------------
-- HUD under the view

function UI:CreateHud(f)
	local top = -28 - VIEW_H - 8

	self.shotBar = makeBar(f, BAR_W, 15, 0.25, 0.55, 1.0)
	self.shotBar:SetPoint("TOPLEFT", 12, top)
	self.shotBar.label:SetText("Auto Shot")
	self.windupTex = tex(self.shotBar, "ARTWORK", 2, 0, 0, 0, 0.45)
	self.windupTex:SetPoint("TOPRIGHT"); self.windupTex:SetPoint("BOTTOMRIGHT")
	-- Auto Shot line: where you must be standing still.
	self.autoLine = tex(self.shotBar, "OVERLAY", 3, 1, 1, 1, 0.9)
	self.autoLine:SetWidth(2)
	self.autoLine2 = tex(self.shotBar, "OVERLAY", 3, 1, 1, 1, 0.9)
	self.autoLine2:SetWidth(2)
	-- "Two bands" style: two bands grow from the ends and meet when Auto Shot fires.
	self.bandL = tex(self.shotBar, "ARTWORK", 1, 0.25, 0.55, 1, 1)
	self.bandR = tex(self.shotBar, "ARTWORK", 1, 0.25, 0.55, 1, 1)
	self.bandL:SetPoint("TOPLEFT"); self.bandL:SetPoint("BOTTOMLEFT")
	self.bandR:SetPoint("TOPRIGHT"); self.bandR:SetPoint("BOTTOMRIGHT")
	self.resetFlash = tex(self.shotBar, "OVERLAY", 4, 1, 0.55, 0.15, 0)
	self.resetFlash:SetAllPoints()

	self.meleeBar = makeBar(f, BAR_W, 15, 1.0, 0.55, 0.15)
	self.meleeBar:SetPoint("TOPLEFT", self.shotBar, "BOTTOMLEFT", 0, -3)
	self.meleeBar.label:SetText("Melee swing")

	self.manaBar = makeBar(f, BAR_W, 12, 0.2, 0.4, 1.0)
	self.manaBar:SetPoint("TOPLEFT", self.meleeBar, "BOTTOMLEFT", 0, -3)
	self.manaBar.label:SetText("Mana")

	-- GCD bar (full rotation), with the spell queue window shaded.
	local gb = makeBar(f, BAR_W, 5, 1, 0.85, 0.3)
	self.gcdBar = gb
	gb:SetPoint("TOPLEFT", self.manaBar, "BOTTOMLEFT", 0, -2)
	gb.label:SetText("")
	gb.queue = tex(gb, "ARTWORK", 3, 1, 1, 1, 0.3)
	gb.queue:SetPoint("TOPLEFT"); gb.queue:SetPoint("BOTTOMLEFT")

	-- Position bar: you (white) and the perfect ghost (grey), seen from above.
	local pb = CreateFrame("Frame", nil, f)
	self.posBar = pb
	pb:SetSize(BAR_W, 14)
	pb:SetPoint("TOPLEFT", self.gcdBar, "BOTTOMLEFT", 0, -4)
	pb.zones = {
		melee = tex(pb, "BACKGROUND", 0, 0.2, 0.8, 0.2, 0.5),
		dead = tex(pb, "BACKGROUND", 0, 0.9, 0.15, 0.15, 0.5),
		spot = tex(pb, "BACKGROUND", 0, 1.0, 0.8, 0.1, 0.5),
		range = tex(pb, "BACKGROUND", 0, 0.3, 0.5, 0.9, 0.35),
	}
	pb.ghost = tex(pb, "OVERLAY", 0, 0.75, 0.75, 0.75, 0.8)
	pb.ghost:SetSize(4, 14)
	pb.you = tex(pb, "OVERLAY", 1, 1, 1, 1, 1)
	pb.you:SetSize(3, 18)
	pb.label = text(pb, "GameFontDisableSmall")
	pb.label:SetPoint("LEFT", pb, "RIGHT", 4, 0)

	local tl = CreateFrame("Frame", nil, f)
	self.timeline = tl
	tl:SetSize(BAR_W, 20)
	tl:SetPoint("TOPLEFT", pb, "BOTTOMLEFT", 0, -6)
	tex(tl, "BACKGROUND", 0, 0, 0, 0, 0.6):SetAllPoints()
	local now = tex(tl, "OVERLAY", 2, 1, 1, 1, 0.9)
	now:SetPoint("TOPLEFT"); now:SetPoint("BOTTOMLEFT"); now:SetWidth(2)
	for i = 1, TIMELINE_SECS - 1 do
		local tick = tex(tl, "BORDER", 0, 1, 1, 1, 0.12)
		tick:SetWidth(1)
		tick:SetPoint("TOP", tl, "TOPLEFT", BAR_W * i / TIMELINE_SECS, 0)
		tick:SetPoint("BOTTOM", tl, "BOTTOMLEFT", BAR_W * i / TIMELINE_SECS, 0)
	end
	self.tlShots, self.tlMelee, self.tlWind = {}, {}, {}
	for i = 1, 4 do
		local w = tex(tl, "ARTWORK", 0, 0.25, 0.5, 1.0, 0.3)
		w:SetHeight(20); w:Hide(); self.tlWind[i] = w
		local s = tex(tl, "ARTWORK", 2, 0.35, 0.65, 1.0, 1)
		s:SetSize(3, 20); s:Hide(); self.tlShots[i] = s
		local m = tex(tl, "ARTWORK", 3, 1.0, 0.55, 0.15, 1)
		m:SetSize(3, 10); m:Hide(); self.tlMelee[i] = m
	end
	local tlLabel = text(tl, "GameFontDisableSmall")
	tlLabel:SetPoint("TOPLEFT", tl, "BOTTOMLEFT", 0, -2)
	tlLabel:SetText("next " .. TIMELINE_SECS .. "s:  |cff5aa5ffAuto Shot|r  |cffff8c26swing|r  shaded = stand still")

	-- Ability grid.
	self.abilities = {}
	for r, row in ipairs(GRID) do
		for c, id in ipairs(row) do
			self:CreateAbility(f, id, r, c)
		end
	end

	self.stats = text(f, "GameFontHighlightSmall")
	self.stats:SetPoint("TOPLEFT", tl, "BOTTOMLEFT", 0, -18)
	self.stats:SetJustifyH("LEFT")
	self.stats:SetSpacing(2)
	self.stats:SetWidth(FRAME_W - 24)

	self.help = text(f, "GameFontDisableSmall")
	self.help:SetPoint("BOTTOMLEFT", 12, 66)
	self.help:SetWidth(FRAME_W - 24)
	self.help:SetJustifyH("LEFT")

	-- Two rows of buttons.
	local w1, w2 = 86, 78
	self.startBtn = button(f, "Start", 70, function() UI:StartOrPause() end)
	self.startBtn:SetPoint("BOTTOMLEFT", 12, 38)
	self.endBtn = button(f, "End", 46, function() UI:EndDrill() end)
	self.endBtn:SetPoint("LEFT", self.startBtn, "RIGHT", 4, 0)
	self.restartBtn = button(f, "Restart", 62, function() UI:RestartDrill() end)
	self.restartBtn:SetPoint("LEFT", self.endBtn, "RIGHT", 4, 0)
	self.durBtn = button(f, "", w1, function() UI:Cycle("duration", UI.DURATIONS) end)
	self.durBtn:SetPoint("LEFT", self.restartBtn, "RIGHT", 6, 0)
	self.modeBtn = button(f, "", w1, function() UI:Cycle("mode", MODES) end)
	self.modeBtn:SetPoint("LEFT", self.durBtn, "RIGHT", 6, 0)
	self.encBtn = button(f, "", w1, function() UI:Cycle("encounter", ENCOUNTERS) end)
	self.encBtn:SetPoint("LEFT", self.modeBtn, "RIGHT", 6, 0)
	self.coachBtn = button(f, "", w1, function() ns.db.coach = not ns.db.coach; UI:RefreshButtons() end)
	self.coachBtn:SetPoint("LEFT", self.encBtn, "RIGHT", 6, 0)

	local row2 = {
		{ "Keybinds", function() ns.Keybinds.Open() end },
		{ "Macros", function() ns.Macros.Open() end },
		{ "Settings", function() ns.Settings.Open() end },
		{ "Challenges", function() ns.Challenges.Open() end },
		{ "Tutorial", function() ns.Tutorial.Start() end },
		{ "History", function() ns.History.Open() end },
		{ "Replay", function() ns.Replay.Open() end },
	}
	local prev
	for i, b in ipairs(row2) do
		local btn = button(f, b[1], w2, b[2])
		if i == 1 then btn:SetPoint("BOTTOMLEFT", 12, 12) else btn:SetPoint("LEFT", prev, "RIGHT", 4, 0) end
		prev = btn
	end

	self:LayoutBars()
end

function UI:CreateAbility(f, id, r, c)
	local b = CreateFrame("Button", nil, f)
	b:SetSize(ICON, ICON)
	b:SetPoint("TOPLEFT", self.shotBar, "TOPRIGHT", 16 + (c - 1) * (ICON + 4), -(r - 1) * (ICON + 6))
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetAllPoints()
	local a = ns.Data.abilities[id]
	b.icon:SetTexture(id == "autoshot" and "Interface\\Icons\\Ability_Whirlwind" or (a and a.icon))
	b.cd = tex(b, "ARTWORK", 2, 0, 0, 0, 0.7)
	b.cd:SetPoint("BOTTOMLEFT"); b.cd:SetPoint("BOTTOMRIGHT")
	b.cdText = text(b, "GameFontHighlight", 13)
	b.cdText:SetPoint("CENTER")
	b.bind = text(b, "GameFontHighlightSmall", 9)
	b.bind:SetPoint("TOPRIGHT", -1, -1)
	b.glow = {}
	for j, e in ipairs({ { "TOPLEFT", -2, 2, "TOPRIGHT", 2, 2, "h" }, { "BOTTOMLEFT", -2, -2, "BOTTOMRIGHT", 2, -2, "h" },
		{ "TOPLEFT", -2, 2, "BOTTOMLEFT", -2, -2, "w" }, { "TOPRIGHT", 2, 2, "BOTTOMRIGHT", 2, -2, "w" } }) do
		local g = tex(b, "OVERLAY", 3, 1, 0.85, 0.1, 1)
		g:SetPoint(e[1], e[2], e[3]); g:SetPoint(e[4], e[5], e[6])
		if e[7] == "h" then g:SetHeight(2) else g:SetWidth(2) end
		g:Hide()
		b.glow[j] = g
	end
	b.on = tex(b, "OVERLAY", 2, 0.3, 1, 0.3, 1)
	b.on:SetSize(6, 6)
	b.on:SetPoint("TOPLEFT", 2, -2)
	b.on:Hide()
	b.id = id
	b:SetScript("OnClick", function() UI:DoAction(id) end)
	b:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(abilityName(id))
		local tip = id == "autoshot" and "Turns Auto Shot on (it toggles, like the spell). Your melee attack turns it off." or (a and a.tip)
		if tip then GameTooltip:AddLine(tip, 1, 1, 1, true) end
		local k = keyLabel(id)
		if k ~= "" then GameTooltip:AddLine("Key: " .. k, 0.7, 0.7, 0.7) end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	self.abilities[id] = b
end

-- Appel's dead-zone meter constants (Bands.lua).
local DZ_BOX_W, DZ_FEWEST, DZ_MOST = 9, 4, 40
local DZ_SLICE_W = 3
local DZ_UNLIT = { 0.27, 0.27, 0.27, 0.55 }
local DZ_LIT_K, DZ_LIT_B = 1.8, 0.07 -- the row's dead-zone end: Dead zone colour x 1.8 + 0.07
local DZ_HOT_K, DZ_HOT_B = 1.1, 0.08 -- right at the front: x 1.1 + 0.08
local DZ_SPAN = 3                    -- blocks the front's brightness eases back over
local DZ_INSET = 0.1                 -- of the height, above and below the blocks
local DZ_EASE, DZ_MAXV = 0.03, 6     -- how quickly the fill follows; most it moves per second

-- Appel's band colours: green melee, dark red dead zone, then orange/amber
-- out to teal and blue, violet past 35, grey out of range.
local BAND = {
	MELEE = { "Melee", 0.20, 0.85, 0.30 },
	DEAD  = { "Dead zone", 0.38, 0.03, 0.08 },
	Y15   = { "15 yd", 0.95, 0.45, 0.15 },
	Y20   = { "20 yd", 0.95, 0.75, 0.20 },
	Y25   = { "25 yd", 0.80, 0.85, 0.25 },
	Y30   = { "30 yd", 0.25, 0.75, 0.65 },
	Y35   = { "35 yd", 0.30, 0.60, 0.90 },
	MAX   = { "Max range", 0.55, 0.40, 0.85 },
	OOR   = { "Out of range", 0.45, 0.45, 0.45 },
}

function UI:LayoutMeter()
	local rbox = self.rangeBox
	local solid = ns.db.dzBoxes == false
	local boxW = solid and DZ_SLICE_W or DZ_BOX_W
	local gap = solid and 0 or 2
	local inner = RB_W - 4
	local n = math.max(DZ_FEWEST, math.min(DZ_MOST, floor((inner + gap) / (boxW + gap))))
	local w = (inner - (n - 1) * gap) / n
	local inset = RB_H * DZ_INSET
	rbox.n, rbox.w = n, w
	for i = 1, 40 do
		local b, l = rbox.blocks[i], rbox.lits[i]
		b:ClearAllPoints(); l:ClearAllPoints()
		if i <= n then
			local x = 2 + (i - 1) * (w + gap)
			b:SetPoint("TOPLEFT", rbox, "TOPLEFT", x, -inset)
			b:SetPoint("BOTTOMLEFT", rbox, "BOTTOMLEFT", x, inset)
			b:SetWidth(w)
			b:SetColorTexture(DZ_UNLIT[1], DZ_UNLIT[2], DZ_UNLIT[3], DZ_UNLIT[4])
			l:SetPoint("TOPLEFT", b, "TOPLEFT")
			l:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT")
		end
	end
end

-- The row of lights: one per yard, from just inside melee to just past the shooting spot.
function UI:LayoutLights()
	self:LayoutMeter()
end

function UI:LayoutBars()
	local eng = self.eng
	local frac = eng and (eng.windup / eng.shotSpeed) or (0.5 / 3)
	self.windupTex:SetWidth(max(1, BAR_W * frac))
	self.autoLine:ClearAllPoints(); self.autoLine2:ClearAllPoints()
	if (ns.db.swingStyle or "default") == "twobands" then
		self.autoLine:SetPoint("TOP", self.shotBar, "TOPLEFT", BAR_W / 2 * (1 - frac), 0)
		self.autoLine:SetPoint("BOTTOM", self.shotBar, "BOTTOMLEFT", BAR_W / 2 * (1 - frac), 0)
		self.autoLine2:SetPoint("TOP", self.shotBar, "TOPRIGHT", -BAR_W / 2 * (1 - frac), 0)
		self.autoLine2:SetPoint("BOTTOM", self.shotBar, "BOTTOMRIGHT", -BAR_W / 2 * (1 - frac), 0)
	else
		self.autoLine:SetPoint("TOP", self.shotBar, "TOPLEFT", BAR_W * (1 - frac), 0)
		self.autoLine:SetPoint("BOTTOM", self.shotBar, "BOTTOMLEFT", BAR_W * (1 - frac), 0)
	end
	if eng then self.gcdBar.queue:SetWidth(BAR_W * eng.s.queueWindow / eng.s.gcd) end
	if eng then self:LayoutLights() end
	-- Position bar zones.
	if not eng then return end
	local s, pb = eng.s, self.posBar
	local span = eng:Spot() + 5
	pb.span = span
	local function seg(t, a, b)
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", pb, "TOPLEFT", BAR_W * a / span, 0)
		t:SetPoint("BOTTOMRIGHT", pb, "BOTTOMLEFT", BAR_W * min(b, span) / span, 0)
	end
	seg(pb.zones.melee, 0, s.meleeRange)
	seg(pb.zones.dead, s.meleeRange, s.minRange)
	seg(pb.zones.spot, s.minRange, eng:Spot() + 0.5)
	seg(pb.zones.range, eng:Spot() + 0.5, span)
end

------------------------------------------------------------------------
-- results overlay

function UI:CreateResults()
	local r = CreateFrame("Frame", nil, self.view)
	self.results = r
	r:SetAllPoints()
	r:SetFrameLevel(self.view:GetFrameLevel() + 10)
	tex(r, "BACKGROUND", 0, 0, 0, 0, 0.86):SetAllPoints()
	r.grade = text(r, "GameFontNormalHuge", 44, "THICKOUTLINE")
	r.grade:SetPoint("TOPLEFT", 22, -12)
	r.title = text(r, "GameFontNormalLarge", 16)
	r.title:SetPoint("LEFT", r.grade, "RIGHT", 14, 6)
	r.challenge = text(r, "GameFontNormal", 12)
	r.challenge:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -4)
	r.body = text(r, "GameFontHighlight", 11)
	r.body:SetPoint("TOPLEFT", r.grade, "BOTTOMLEFT", 0, -6)
	r.body:SetJustifyH("LEFT")
	r.body:SetSpacing(2)
	r.tip = text(r, "GameFontNormal", 12)
	r.tip:SetPoint("BOTTOMLEFT", 22, 10)
	r.tip:SetWidth(VIEW_W - 150)
	r.tip:SetJustifyH("LEFT")
	local replay = button(r, "Replay", 90, function() ns.Replay.Open() end)
	replay:SetPoint("BOTTOMRIGHT", -12, 10)
	r:Hide()
end

local function tipFor(sm, spot)
	if sm.weaves == 0 then
		return "Walk in right after an Auto Shot, swing, and walk back out past the dead zone."
	end
	local parts = {
		{ sm.reactIn, "Start walking in the moment Auto Shot fires: the swing restarts the bow, so every late step is lost bow time." },
		{ sm.reactOut, "Walk out the moment your swing lands (after any melee GCD the coach asks for)." },
		{ sm.extra, ("Extra steps: stop at the shooting spot (about %.1f yd) and walk in only to melee range."):format(spot) },
		{ sm.meleeWait, "You stood in melee waiting: press your melee macro on the way in (Raptor Strike can be queued while walking)." },
		{ sm.clip, "Auto Shot was delayed: be back past the dead zone, facing the target, standing still, with Auto Shot on before the windup." },
	}
	local worst = parts[1]
	for _, p in ipairs(parts) do if p[1] > worst[1] then worst = p end end
	if sm.rotationScore and sm.rotationScore < 85 and worst[1] < 0.2 * sm.weaves then
		return "Your weaving is fine; keep the GCD busy at range: follow 'Next:' under the cue."
	end
	if (sm.mechHits or 0) > 0 then return "Watch the warnings: get out of melee before Flame Breath." end
	if worst[1] < 0.05 * sm.weaves then
		if sm.skipped > 0 then return "Clean! But you skipped " .. sm.skipped .. " weaves: go in after every Auto Shot." end
		return "Clean weaving. Try a longer drill, the boss encounter, or the full rotation."
	end
	return worst[2]
end

function UI:BestKey(toggle)
	local s = self.eng.s
	if toggle then s = setmetatable({ weaponToggle = toggle }, { __index = s }) end
	local dur = s.duration > 0 and (s.duration .. "s") or "free"
	local tog = s.weaponToggle ~= "manual" and (" " .. s.weaponToggle) or ""
	return ("%s %s%s%s"):format(s.mode, dur, s.encounter ~= "dummy" and (" " .. s.encounter) or "", tog)
end

-- Manual toggling vs auto-swap: what toggling cost you, and your best the other way.
function UI:ToggleLine(sm)
	local n = max(1, sm.weaves + sm.skipped)
	local other = sm.weaponToggle == "manual" and "auto" or "manual"
	local ob = ns.db.best[self:BestKey(other)]
	local vs = ob and ("   your best with %s: %d"):format(other == "auto" and "auto-swap" or "macros", ob.score) or ""
	if sm.weaponToggle == "manual" then
		return ("|cffaaaaaaToggling by macros/keys: %.2fs lost with melee or Auto Shot switched off (%.2fs per weave)%s|r"):format(
			sm.toggleWait or 0, (sm.toggleWait or 0) / n, vs)
	elseif sm.weaponToggle == "auto" then
		return ("|cffaaaaaaAuto-swap made %d switches for you (the guide says to keep it off in the real game)%s|r"):format(
			sm.autoSwaps or 0, vs)
	end
	return "|cffaaaaaaMelee and Auto Shot always on (simplified)|r"
end

function UI:ShowResults(sm)
	local r = self.results
	local colors = { S = "|cffff8000", A = "|cffa335ee", B = "|cff0070dd", C = "|cff1eff00", D = "|cff9d9d9d" }
	r.grade:SetText((colors[sm.grade] or "") .. sm.grade .. "|r")
	local key = self:BestKey()
	local best = not self.challenge and not ns.Tutorial.active and ns.db.best[key]
	local isBest = not ns.Tutorial.active and (not best or sm.score > best.score)
	if isBest then
		ns.db.best[key] = { score = sm.score, waste = sm.waste, grade = sm.grade }
		ns.Extras.ShareBest(key, ns.db.best[key])
	end
	r.title:SetText(("Score %d    wasted %.2fs%s"):format(sm.score, sm.waste,
		isBest and "   |cff40ff40new best!|r" or (best and ("   |cff999999best %d|r"):format(best.score) or "")))
	r.challenge:SetText(ns.Challenges.Finish(sm) or "")
	local lines = {
		("Weaves %d (|cff40ff40%d clean|r, best streak %d)  skipped %d   %.2fs wasted per weave   trip %.2fs (ideal %.2fs)"):format(
			sm.weaves, sm.clean, sm.bestStreak, sm.skipped, sm.wastePerWeave, sm.avgTrip, sm.idealTrip),
		("Walk-in delay %.2fs   walk-out delay %.2fs   extra steps %.2fs (%.1f yd)   melee wait %.2fs   Auto Shot delay %.2fs"):format(
			sm.reactIn, sm.reactOut, sm.extra, sm.extraYards, sm.meleeWait, sm.clip),
	}
	if sm.rotationScore then
		local used = {}
		for id, n in pairs(sm.used) do used[#used + 1] = abilityName(id) .. " " .. n end
		table.sort(used)
		lines[#lines + 1] = ("Rotation %d (GCD used %d%%)   idle GCD %.1fs   out of mana %.1fs   weaving %d"):format(
			sm.rotationScore, sm.rotationScore, sm.gcdIdle, sm.oom, sm.weaveScore)
		lines[#lines + 1] = "|cffaaaaaa" .. table.concat(used, ", ") .. "|r"
	end
	if (sm.mechHits or 0) > 0 then lines[#lines + 1] = ("|cffff6040Mechanic hits: %d|r"):format(sm.mechHits) end
	lines[#lines + 1] = self:ToggleLine(sm)
	r.body:SetText(table.concat(lines, "\n"))
	r.tip:SetText(tipFor(sm, self.eng:Spot()) .. "\n|cff999999" .. keyLabel("start") .. " to go again|r")
	r:Show()
	self.lastRec, self.lastGhost = self.eng.rec, self.ghost
	if not ns.Tutorial.active then
		ns.Extras.Record(sm, self.eng.s.mode, self.eng.s.duration, self.eng.s.encounter)
	end
end

------------------------------------------------------------------------
-- events & input

function UI:OnEngineEvent(ev, a, b, c, d, e)
	local dm = self.dummy
	local eng = self.eng
	if ev == "shot" then
		self:Arrow()
		self:PlayModel("fire", 0.45)
		self:NoteWeave(d)
		dm.flash, dm.shake = 0.5, 0.12
		self:Float(a, b, 1, 1, 1)
		local tol = eng.s.weaveTolerance
		if d then
			if d <= tol then self:Feedback(("Clean weave  %.2fs wasted%s"):format(d, e and e > 1 and ("   streak " .. e) or ""), 0.3, 1, 0.3)
			else self:Feedback(("Weave: %.2fs wasted"):format(d), 1, d > 0.5 and 0.3 or 0.6, 0.2) end
		elseif c > 0.1 then
			self:Feedback(("Auto Shot delayed %.2fs"):format(c), 1, 0.4, 0.2)
		end
	elseif ev == "melee" then
		if eng.s.meleeResetsRanged then self.resetFlashT = 0.35 end
		self:Slash()
		self:PlayModel("attack", 0.9)
		dm.flash, dm.shake = 1, b and 0.3 or 0.2
		if c then self:Float(a, b, 1, 0.82, 0.1, "Raptor ") else self:Float(a, b, 1, 0.6, 0.2) end
	elseif ev == "ability" then
		local ab = ns.Data.abilities[a]
		if ab.range == "melee" then self:PlayModel("attack", 0.9)
		elseif ab.range == "ranged" then self:PlayModel("fire", 0.45)
		elseif ab.ground or ab.range == "thrown" or a == "sapper" then self:PlayModel("castSpell", 0.6) end
		if ab.restore then
			self:Float("+" .. b .. " mana", false, 0.4, 0.6, 1)
		elseif b then
			if ab.item then self:Boom() else self:Slash() end
			dm.flash, dm.shake = 1, 0.25
			self:Float(b, c, ab.item and 1 or 0.6, ab.item and 0.5 or 0.9, ab.item and 0.1 or 1, abilityName(a):match("^%S+") .. " ")
		end
		if ab.selfDmg then self:Feedback(("%s hurt you for %d-%d"):format(ab.name, ab.selfDmg[1], ab.selfDmg[2]), 1, 0.4, 0.4) end
	elseif ev == "tick" then
		self:Float(b, false, 0.6, 1, 0.4)
	elseif ev == "miss" then
		self:Boom(a, b)
		self:Feedback(("%s missed the boss (landed %.1f yd from it)"):format(abilityName(a), b), 1, 0.4, 0.2)
	elseif ev == "cast" then
		self.castBar.label:SetText(abilityName(a))
		self.castBar.queue:SetWidth(220 * min(1, eng.s.queueWindow / max(0.01, b or 1)))
		self.castBar.flash = 0
		self.castBar:SetStatusBarColor(1, 0.75, 0.1)
		self.castBar:Show()
	elseif ev == "warn" then
		self.warnText:SetText(a)
		self.warnText.t = 0
		ns.Extras.Sound("MECH")
	elseif ev == "mech" then
		self.err:SetText(a)
		self.err.t = 0
	elseif ev == "error" then
		if a == "Interrupted" and self.castBar:IsShown() then
			self.castBar:SetStatusBarColor(1, 0.2, 0.2)
			self.castBar.right:SetText("Interrupted")
			self.castBar.flash = 0.6
		end
		self.err:SetText(a)
		self.err.t = 0
	elseif ev == "finish" then
		eng.input.fwd, eng.input.back = false, false
		self:CancelTargeting()
		self:ShowResults(a)
		self:RefreshButtons()
	end
end

-- Presses go through the latency delay (movement doesn't: it's client-side in WoW).
function UI:Later(fn)
	local eng = self.eng
	local lat = (eng.s.latency or 0) / 1000
	if lat > 0 and eng.running then eng:Later(lat, fn) else fn() end
end

function UI:DoAction(action)
	local eng = self.eng
	local macro = tonumber(action:match("^m(%d+)$"))
	if macro then
		self:Later(function() ns.Macros.Run(macro) end)
	elseif ns.Keybinds.HELD[action] then
		eng.input[action] = true
	elseif action == "start" then
		self:StartOrPause()
	elseif action == "enddrill" then
		self:EndDrill()
	elseif action == "restart" then
		self:RestartDrill()
	else
		self:Later(function()
			if eng:Press(action) == "needtarget" then self:BeginTargeting(action) end
		end)
	end
end

function UI:OnKey(key, down)
	local f, eng, KB = self.frame, self.eng, ns.Keybinds
	if KB.capturing then
		setProp(f, false)
		if down then KB.Capture(key) end
		return
	end
	if KB.IsModifier(key) then setProp(f, true); return end

	if not down then
		local held = self.heldByBase[key]
		if held then
			for action in pairs(held) do eng.input[action] = false end
		end
		setProp(f, not held)
		return
	end

	if key == "ESCAPE" then
		setProp(f, false)
		if self.targeting then self:CancelTargeting()
		elseif ns.Macros.panel and ns.Macros.panel:IsShown() then ns.Macros.Close()
		elseif KB.panel and KB.panel:IsShown() then KB.Close()
		elseif ns.Settings.panel and ns.Settings.panel:IsShown() then ns.Settings.Close()
		elseif ns.Overlay.AnyShown() then ns.Overlay.Close(ns.Overlay.AnyShown())
		else f:Hide() end
		return
	end

	local full = KB.KeyString(key)
	local action = self.keymap[full]
	if not action and full ~= key then
		local a = self.keymap[key]
		if a and KB.HELD[a] then action = a end
	end
	local live = eng.running and not eng.paused
	local always = action == "start" or action == "restart" or (action == "enddrill" and eng.running)
	if not action or (not live and not always) then
		setProp(f, true)
		return
	end
	setProp(f, false)
	self:DoAction(action)
end

function UI:OnWheel(delta)
	local KB = ns.Keybinds
	local key = delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN"
	if KB.capturing then KB.Capture(key); return end
	local action = self.keymap[KB.KeyString(key)]
	if action and not KB.HELD[action] then
		if action == "start" or action == "restart" or (action == "enddrill" and self.eng.running)
			or (self.eng.running and not self.eng.paused) then self:DoAction(action) end
	end
end

function UI:PanelOpen()
	for _, mod in ipairs({ ns.Keybinds, ns.Settings, ns.Macros }) do
		if mod.panel and mod.panel:IsShown() then return true end
	end
	return ns.Overlay.AnyShown() ~= nil
end

-- Rolling record of the last weaves (free mode shows it while you play).
local GRADE_COLOR = { S = "|cffff8000", A = "|cffa335ee", B = "|cff0070dd", C = "|cff1eff00", D = "|cff9d9d9d" }
local function perWeaveGrade(w)
	return w <= 0.125 and "S" or w <= 0.375 and "A" or w <= 0.75 and "B" or w <= 1.25 and "C" or "D"
end
UI.perWeaveGrade = perWeaveGrade

function UI:NoteWeave(d)
	local st = self.eng.st
	local r = self.recent
	if not r or r.eng ~= self.eng then r = { eng = self.eng, skipped = 0 }; self.recent = r end
	if d then r[#r + 1] = d
	elseif st.skipped > r.skipped then r[#r + 1] = false end -- a skipped weave
	r.skipped = st.skipped
	while #r > 20 do table.remove(r, 1) end
end

-- "avg 0.31 s (A), 7/10 clean, 1 skipped" over weaves i..j of the rolling record.
local function windowStats(r, i, j, tol)
	local sum, n, clean, skip = 0, 0, 0, 0
	for k = i, j do
		local w = r[k]
		if w == false then skip = skip + 1
		elseif w then sum, n = sum + w, n + 1; if w <= tol then clean = clean + 1 end end
	end
	if n + skip == 0 then return nil end
	-- A skipped weave counts like the score does: about 0.1 s per weave (4 points / 40).
	return (sum + 0.1 * skip) / (n + skip), clean, skip, n + skip
end

function UI:FreeLine()
	local eng, st = self.eng, self.eng.st
	local r = (self.recent and self.recent.eng == eng) and self.recent or {}
	local n = #r
	local tol = eng.s.weaveTolerance
	local parts = {}
	local avg, clean, skip, cnt = windowStats(r, max(1, n - 9), n, tol)
	if avg then
		local g = perWeaveGrade(avg)
		parts[#parts + 1] = ("|cffffd100Last %d weaves|r  %s%s|r  avg %.2fs  clean %d/%d%s"):format(
			cnt, GRADE_COLOR[g], g, avg, clean, cnt, skip > 0 and ("  |cffff6040skipped " .. skip .. "|r") or "")
		local prev = n >= 20 and windowStats(r, 1, 10, tol)
		if prev then
			local diff = prev - avg
			parts[#parts + 1] = math.abs(diff) < 0.03 and "|cffaaaaaasteady|r"
				or (diff > 0 and ("|cff40ff40better|r by %.2fs"):format(diff) or ("|cffff6040worse|r by %.2fs"):format(-diff))
		end
	else
		parts[#parts + 1] = "|cffffd100Free mode|r: weave as long as you like; End shows the report."
	end
	local all = st.weaves + st.skipped
	if all > 0 then
		local per = (eng:WasteTotal() + 0.1 * st.skipped) / all
		local g = perWeaveGrade(per)
		parts[#parts + 1] = ("\nWhole session  %s%s|r  %.2fs per weave  %d weaves  best streak %d"):format(
			GRADE_COLOR[g], g, per, all, st.bestStreak)
	end
	return table.concat(parts, "   ")
end

-- End the drill now and show the report for the time played.
function UI:EndDrill()
	local eng = self.eng
	if not eng or not eng.running or self:PanelOpen() then return end
	ns.Tutorial.Stop()
	if self.targeting then self:CancelTargeting() end
	eng.input.fwd, eng.input.back = false, false
	eng:SetPaused(false)
	eng:Finish()
	self:RefreshButtons()
end

-- Throw the current drill away (nothing is recorded) and start the same one again.
function UI:RestartDrill()
	if InCombatLockdown() then ns.msg("can't start in combat."); return end
	if self:PanelOpen() then return end
	if self.targeting then self:CancelTargeting() end
	if ns.Tutorial.active then ns.Tutorial.Start(); return end
	local c = self.challenge
	if c then ns.Challenges.Start(c); return end
	self.eng.running = false
	self:NewEngine()
	self:StartDrill()
	self:RefreshButtons()
end

function UI:StartOrPause()
	local eng = self.eng
	if InCombatLockdown() then
		ns.msg("can't start in combat.")
		return
	end
	if self:PanelOpen() then return end
	if eng.running then
		eng:SetPaused(not eng.paused)
	else
		ns.Tutorial.Stop()
		self.challenge = nil
		self:NewEngine()
		self:StartDrill()
	end
	self:RefreshButtons()
end

function UI:Cycle(key, list)
	local cur = ns.db.settings[key]
	if cur == nil then cur = Engine.DEFAULTS[key] end
	local nxt = list[1]
	for i, v in ipairs(list) do
		if v == cur then nxt = list[i % #list + 1] end
	end
	ns.db.settings[key] = nxt
	self:SettingsChanged()
	if ns.Settings.Refresh then ns.Settings.Refresh() end
end

function UI:SettingsChanged()
	if not self.frame then return end
	if not self.eng.running then self:NewEngine() end
	self:RefreshButtons()
end

function UI:RefreshButtons()
	if not self.frame then return end
	local s, eng = self.eng.s, self.eng
	self.startBtn:SetText(eng.running and (eng.paused and "Resume" or "Pause") or "Start")
	if eng.running then self.endBtn:Enable() else self.endBtn:Disable() end
	self.durBtn:SetText(s.duration > 0 and ("Drill: %ds"):format(s.duration) or "Drill: Free")
	self.modeBtn:SetText("Mode: " .. MODE_LABEL[s.mode])
	self.encBtn:SetText(ENC_LABEL[s.encounter] or s.encounter)
	self.coachBtn:SetText("Coach: " .. (ns.db.coach and "On" or "|cff999999Off|r"))
	local rot = s.mode == "rotation"
	for id, b in pairs(self.abilities) do
		local shown = rot or id == "raptor" or id == "autoshot" or (id == "kick" and s.useKick) or (id == "mongoose" and s.useMongoose)
			or (id == "mark" and not s.markAlways) or id == "wingclip"
		if id == "autoshot" and not s.needAutoShot then shown = false end
		if shown then b:Show() else b:Hide() end
		b.bind:SetText(keyLabel(id))
	end
	if rot then self.manaBar:Show(); self.gcdBar:Show() else self.manaBar:Hide(); self.gcdBar:Hide() end
	local KB, parts = ns.Keybinds, {}
	for _, a in ipairs(KB.AllActions()) do
		local k = KB.First(a.id)
		if k and (a.macro or a.id == "fwd" or a.id == "back" or a.id == "start") then
			local name = a.macro and (ns.db.macros[a.macro].name ~= "" and ns.db.macros[a.macro].name or "macro")
				or ({ fwd = "in", back = "out", start = "start" })[a.id]
			parts[#parts + 1] = KB.Pretty(k) .. " " .. name
		end
	end
	parts[#parts + 1] = "Esc close   (hover an icon for its key)"
	self.help:SetText(table.concat(parts, "   "))
end

function UI:OnShow()
	if InCombatLockdown() then self.frame:EnableKeyboard(false) else self.frame:EnableKeyboard(true) end
	if ns.db.readCharacter and not self.eng.running then
		if ns.Stats.Apply(true) then self:NewEngine() end
	end
	local m = self.model
	if m.SetUnit then
		m:SetUnit("player")
		if m.SetFacing then m:SetFacing(math.pi) end
	end
	self.modelAnim, self.modelFacing, self.modelHeld, self.modelSwapped, self.modelOneShot = nil, nil, nil, false, nil
	self:WeaponAnims()
	self:RefreshButtons()
end

function UI:OnHide()
	if self.eng then
		self.eng.input.fwd, self.eng.input.back = false, false
		self.eng:SetPaused(true)
	end
	self:CancelTargeting()
	ns.Keybinds.capturing = nil
	if ns.Macros.panel then ns.Macros.name:ClearFocus(); ns.Macros.body:ClearFocus() end
	self:RefreshButtons()
end

function UI:OnCombat(inCombat)
	if not self.frame then return end
	if inCombat then
		self.eng.input.fwd, self.eng.input.back = false, false
		self.eng:SetPaused(true)
		self.frame:EnableKeyboard(false)
		self:CancelTargeting()
		self.err:SetText("Paused: you entered combat")
		self.err.t = 0
	elseif self.frame:IsShown() then
		self.frame:EnableKeyboard(true)
	end
	self:RefreshButtons()
end

------------------------------------------------------------------------
-- effects

function UI:Float(amount, crit, r, g, b, prefix)
	self.floatIdx = self.floatIdx % #self.floats + 1
	local fs = self.floats[self.floatIdx]
	fs:SetText((prefix or "") .. tostring(amount) .. (crit and "!" or ""))
	fs:SetTextColor(r, g, b)
	fs:SetTextHeight(crit and 22 or 15)
	fs.t = 0
	fs.x = (self.dummyHeadX or VIEW_W / 2) + (self.floatIdx % 3 - 1) * 30
	fs.y = self.dummyHeadY or VIEW_H / 2
	fs:Show()
end

function UI:Feedback(msg, r, g, b)
	self.feedback:SetText(msg)
	self.feedback:SetTextColor(r, g, b)
	self.feedback.t = 0
end

function UI:Arrow()
	for _, a in ipairs(self.arrows) do
		if a.t < 0 then a.t = 0; a:Show(); return end
	end
end

function UI:Slash()
	for _, sl in ipairs(self.slashes) do
		if sl.t < 0 then sl.t = 0; sl:Show(); return end
	end
end

-- An explosion flash at the boss (or where a throw landed).
function UI:Boom(id, point)
	local b = self.boom
	b.t = 0
	self.boomPoint = point
	b:Show()
end

local ARROW_TIME, SLASH_TIME, FLOAT_TIME, BOOM_TIME = 0.22, 0.18, 1.0, 0.35

function UI:UpdateEffects(dt)
	local fx = self.fx
	local sx, sy = VIEW_W / 2 - 150, 105
	local ex, ey = self.dummyChestX, self.dummyChestY
	for _, a in ipairs(self.arrows) do
		if a.t >= 0 then
			a.t = a.t + dt
			local p = a.t / ARROW_TIME
			if p >= 1 then a.t = -1; a:Hide()
			else
				local q = max(0, p - 0.25)
				local hx, hy = sx + (ex - sx) * p, sy + (ey - sy) * p
				if a.SetStartPoint then
					a:SetStartPoint("BOTTOMLEFT", fx, sx + (ex - sx) * q, sy + (ey - sy) * q)
					a:SetEndPoint("BOTTOMLEFT", fx, hx, hy)
				else
					a:ClearAllPoints()
					a:SetPoint("CENTER", fx, "BOTTOMLEFT", hx, hy)
				end
			end
		end
	end
	for _, sl in ipairs(self.slashes) do
		if sl.t >= 0 then
			sl.t = sl.t + dt
			local p = sl.t / SLASH_TIME
			if p >= 1 then sl.t = -1; sl:Hide()
			else
				sl:ClearAllPoints()
				sl:SetSize(80 * (0.4 + p), 4)
				sl:SetPoint("CENTER", fx, "BOTTOMLEFT", ex, ey + 10 - p * 20)
				sl:SetAlpha(1 - p)
			end
		end
	end
	local bm = self.boom
	if bm.t >= 0 then
		bm.t = bm.t + dt
		local p = bm.t / BOOM_TIME
		if p >= 1 then bm.t = -1; bm:Hide()
		else
			local bx, by = ex, ey - 20
			if self.boomPoint then
				local zz = self.eng.dist + CAM_BACK - self.boomPoint
				if zz > Z_MIN then bx, by = project(zz, DUMMY_X, 0.3) end
			end
			bm:ClearAllPoints()
			bm:SetSize(30 + 90 * p, 30 + 60 * p)
			bm:SetPoint("CENTER", fx, "BOTTOMLEFT", bx, by)
			bm:SetAlpha(0.8 * (1 - p))
		end
	end
	for _, fs in ipairs(self.floats) do
		if fs.t >= 0 then
			fs.t = fs.t + dt
			if fs.t >= FLOAT_TIME then fs.t = -1; fs:Hide()
			else
				fs:ClearAllPoints()
				fs:SetPoint("BOTTOM", fx, "BOTTOMLEFT", fs.x, fs.y + fs.t * 50)
				fs:SetAlpha(1 - (fs.t / FLOAT_TIME) ^ 2)
			end
		end
	end
	for _, fs in ipairs({ self.feedback, self.err, self.warnText }) do
		if fs.t >= 0 then
			fs.t = fs.t + dt
			local life = fs == self.warnText and 2.5 or 1.8
			if fs.t >= life then fs.t = -1; fs:SetText("")
			else fs:SetAlpha(min(1, (life - fs.t) * 2)) end
		end
	end
	local dm = self.dummy
	if dm.flash > 0 then dm.flash = max(0, dm.flash - dt * 5) end
	if dm.shake > 0 then dm.shake = max(0, dm.shake - dt) end
end

-- Character animations (the client's AnimationData ids, the same since 1.x).
local ANIM = {
	stand = 0, walk = 4, run = 5, backpedal = 13,
	attack2H = 18, attack2HL = 19, ready2H = 27, ready2HL = 28,
	readyBow = 29, attackBow = 46, fireBow = 47, readyRifle = 48, attackRifle = 49,
	readySpell = 51, castSpell = 53,
}
UI.ANIM = ANIM

-- Which swing / shot animations fit your weapons (two-hander or polearm/staff;
-- bow/crossbow or gun). Falls back to two-hander + bow.
function UI:WeaponAnims()
	local melee, ranged = "2H", "bow"
	local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	local function sub(slot)
		local id = GetInventoryItemID and GetInventoryItemID("player", slot)
		if not id or not info then return nil end
		local ok, _, _, _, _, classID, subID = pcall(info, id)
		if ok and classID == 2 then return subID end
	end
	local m = sub(16)
	if m == 6 or m == 10 then melee = "2HL" end -- polearm, staff
	local r = sub(18)
	if r == 3 or r == 18 then ranged = "gun" end -- guns and crossbows are held at the shoulder
	self.animSet = {
		attack = melee == "2HL" and ANIM.attack2HL or ANIM.attack2H,
		ready = melee == "2HL" and ANIM.ready2HL or ANIM.ready2H,
		aim = ranged == "gun" and ANIM.attackRifle or ANIM.attackBow,
		fire = ranged == "gun" and ANIM.attackRifle or ANIM.fireBow,
		readyRanged = ranged == "gun" and ANIM.readyRifle or ANIM.readyBow,
	}
	return self.animSet
end

-- Put the right weapon in the model's hands: "melee" (your two-hander out),
-- "ranged" (your bow / crossbow / gun swapped into the hand) or "none" (as you
-- are). A model frame shows weapons sheathed on your back unless told otherwise,
-- and only the in-world character moves the bow to the hand by itself.
function UI:ModelWeapons(hold)
	local m = self.model
	self.modelHeld = hold
	local function call(name, ...)
		local f = m[name]
		if type(f) ~= "function" then return false end
		return pcall(f, m, ...)
	end
	if hold == "ranged" then
		local link = GetInventoryItemLink and GetInventoryItemLink("player", 18)
		if link then
			call("UndressSlot", 16); call("UndressSlot", 17)
			-- The main-hand slot holds it in the hand; without a slot argument
			-- some clients put it on the back.
			if not call("TryOn", link, "MAINHANDSLOT") then call("TryOn", link) end
			self.modelSwapped = true
		end
		call("SetSheathed", false)
	elseif hold == "melee" then
		if self.modelSwapped then
			self.modelSwapped = false
			if not call("Dress") then call("SetUnit", "player") end
		end
		call("SetSheathed", false)
	else
		if self.modelSwapped then
			self.modelSwapped = false
			if not call("Dress") then call("SetUnit", "player") end
		end
		call("SetSheathed", true)
	end
end

-- /weave model: what this client's model frame can do (for when weapons don't show).
function UI:ModelReport()
	local m = self.model
	local has = {}
	for _, n in ipairs({ "SetSheathed", "TryOn", "UndressSlot", "Dress", "SetAnimation", "SetUnit" }) do
		has[#has + 1] = n .. (type(m and m[n]) == "function" and " |cff40ff40yes|r" or " |cffff6040no|r")
	end
	local set = self:WeaponAnims()
	ns.msg(("model frame: %s"):format(m and m.GetObjectType and m:GetObjectType() or "?"))
	ns.msg(table.concat(has, ", "))
	ns.msg(("weapons: %s / %s"):format(tostring(GetInventoryItemLink and GetInventoryItemLink("player", 16)),
		tostring(GetInventoryItemLink and GetInventoryItemLink("player", 18))))
	ns.msg(("animations: swing %d, ready %d, aim %d, fire %d, ranged ready %d; holding now: %s"):format(
		set.attack, set.ready, set.aim, set.fire, set.readyRanged, tostring(self.modelHeld)))
end

-- A one-off animation (a swing, a shot, a throw) shown for `dur` seconds.
function UI:PlayModel(kind, dur)
	if ns.db.combatAnims == false then return end
	local set = self.animSet or self:WeaponAnims()
	local anim = set[kind] or ANIM[kind]
	if anim then self.modelOneShot = { anim = anim, eng = self.eng, untilT = self.eng.t + dur } end
end

function UI:UpdateModel()
	local m, eng, s = self.model, self.eng, self.eng.s
	local set = self.animSet or self:WeaponAnims()
	local combat = ns.db.combatAnims ~= false
	local anim, d = ANIM.stand, eng.dist
	local one = self.modelOneShot
	if one and (one.eng ~= eng or eng.t >= one.untilT or eng.t < one.untilT - 5) then one, self.modelOneShot = nil, nil end
	if eng.dir < 0 then anim = ANIM.run
	elseif eng.dir > 0 then anim = s.backpedal and ANIM.backpedal or ANIM.run
	elseif combat and one then anim = one.anim
	elseif combat and eng.casting then
		local a = ns.Data.abilities[eng.casting.id]
		anim = (a and (a.range == "ranged")) and set.aim or ANIM.readySpell
	elseif combat and eng.running and eng.windingUp then anim = set.aim
	elseif combat and eng.running and d <= s.meleeRange and eng.meleeOn then anim = set.ready
	elseif combat and eng.running and eng.autoShotOn and d >= s.minRange and d <= s.maxRange then anim = set.readyRanged
	elseif combat and eng.running and eng.meleeOn then anim = set.ready
	end
	-- Weapons in hand while fighting: the bow/gun for ranged animations, the
	-- two-hander otherwise.
	local hold = "none"
	if combat and eng.running then
		if anim == set.aim or anim == set.fire or anim == set.readyRanged then hold = "ranged"
		elseif anim == set.attack or anim == set.ready then hold = "melee"
		else hold = self.modelHeld ~= "none" and self.modelHeld or "melee" end
	end
	if hold ~= self.modelHeld then
		self:ModelWeapons(hold)
		self.modelAnim = nil -- swapping items restarts the model's animation
	end
	if anim ~= self.modelAnim then
		self.modelAnim = anim
		if m.SetAnimation then pcall(m.SetAnimation, m, anim) end
	end
	-- Face away from the camera (toward the dummy); turning around shows you turning.
	local facing = math.pi * (1 - eng.face)
	if facing ~= self.modelFacing and m.SetFacing then
		self.modelFacing = facing
		m:SetFacing(facing)
	end
end

-- The range readout and its dead-zone meter (Appel Swings Forever).
function UI:UpdateRange(dt)
	local eng, s = self.eng, self.eng.s
	local d = eng.dist
	local rbox = self.rangeBox
	if ns.db.rangeLights == false then
		rbox:Hide(); self.lightText:SetText("")
		return
	end
	rbox:Show()
	local key
	if d <= s.meleeRange then key = "MELEE"
	elseif d < s.minRange then key = "DEAD"
	elseif d <= 15 then key = "Y15"
	elseif d <= 20 then key = "Y20"
	elseif d <= 25 then key = "Y25"
	elseif d <= 30 then key = "Y30"
	elseif d <= s.maxRange then key = "Y35"
	elseif d <= 41 then key = "MAX"
	else key = "OOR" end
	local band = BAND[key]

	-- Dead-zone meter: 0 where Auto Shot stops reaching, 1 at melee.
	local meter = key == "DEAD" and ns.db.dzMeter ~= false
	local target = meter and max(0, min(1, (s.minRange - d) / max(0.01, s.minRange - s.meleeRange))) or 0
	dt = dt or 0
	local step = (target - rbox.p) * min(1, dt / DZ_EASE)
	local cap = DZ_MAXV * dt
	if step > cap then step = cap elseif step < -cap then step = -cap end
	rbox.p = meter and (rbox.p + step) or 0

	if meter then
		rbox.bg:SetColorTexture(0.05, 0.05, 0.05, 0.85)
		rbox.text:SetText(ns.db.rangeYards and ("%.1f yd"):format(d) or "")
		local n, w = rbox.n or 12, rbox.w or 7
		local amount = rbox.p * n
		local grad = ns.db.dzGradient ~= false
		local m = BAND.MELEE
		local c = BAND.DEAD
		local r1, g1, b1 = min(1, c[2] * DZ_LIT_K + DZ_LIT_B), min(1, c[3] * DZ_LIT_K + DZ_LIT_B), min(1, c[4] * DZ_LIT_K + DZ_LIT_B)
		for i = 1, n do
			local b, l = rbox.blocks[i], rbox.lits[i]
			b:Show()
			local frac = max(0, min(1, amount - (i - 1)))
			if frac > 0 then
				l:SetWidth(max(0.01, w * frac))
				-- Along the row: Dead zone colour (lit) at the left to Melee at the
				-- right; a little brighter near the front, by distance alone.
				local f = grad and (n > 1 and (i - 1) / (n - 1) or 1) or 0
				local near = max(0, 1 - (amount - (i - 1 + frac / 2)) / DZ_SPAN)
				local e = grad and near * near * (3 - 2 * near) or 0
				local k = 1 + (DZ_HOT_K - 1) * e
				local add = DZ_HOT_B * e
				local cr, cg, cb = r1 + (m[2] - r1) * f, g1 + (m[3] - g1) * f, b1 + (m[4] - b1) * f
				l:SetColorTexture(min(1, cr * k + add), min(1, cg * k + add), min(1, cb * k + add), 1)
				l:Show()
			else
				l:Hide()
			end
		end
		for i = n + 1, 40 do rbox.blocks[i]:Hide(); rbox.lits[i]:Hide() end
	else
		for i = 1, 40 do rbox.blocks[i]:Hide(); rbox.lits[i]:Hide() end
		rbox.bg:SetColorTexture(band[2], band[3], band[4], 0.9)
		rbox.text:SetText(ns.db.rangeYards and ("%.1f yd"):format(d) or band[1])
	end

	local txt
	if d <= s.meleeRange then
		txt = ("in melee: %.1f yd to spare"):format(s.meleeRange - d)
	elseif d < s.minRange then
		txt = ("|cffffd100%.1f yd to Auto Shot|r  ·  %.1f yd to melee"):format(s.minRange - d, d - s.meleeRange)
	else
		txt = ("%.1f yd past the dead zone"):format(d - s.minRange)
	end
	self.lightText:SetText(ns.db.distText ~= false and txt or "")
end

-- Where the ghost was at drill time t.
function UI:GhostDist(t)
	local g = self.ghost
	if not g then return nil end
	local smp = g.samples
	local i = self.ghostIdx or 1
	while smp[i + 1] and smp[i + 1][1] <= t do i = i + 1 end
	self.ghostIdx = i
	if smp[#smp] and t > smp[#smp][1] + 0.1 then return nil end -- free mode: past the ghost's 10 minutes
	return smp[i] and smp[i][2]
end

------------------------------------------------------------------------
-- per-frame update

function UI:OnUpdate(dt)
	local eng = self.eng
	eng:Step(dt)
	local s = eng.s

	self:DrawScene()
	self:UpdateEffects(dt)
	self:UpdateModel()

	-- Aiming a throw: follow the mouse.
	if self.targeting then self.targeting.point = self:CursorPoint() end

	-- Cue.
	local tut = ns.Tutorial.Update(eng)
	if not eng.running then
		self.cue:SetText(eng.finished and "" or ("Press " .. keyLabel("start") .. " to start"))
		self.cue:SetTextColor(1, 0.82, 0)
		self.cueSub:SetText(eng.finished and "" or "Walk in when Auto Shot fires, out when your swing lands. Waste no time.")
	elseif eng.paused then
		self.cue:SetText("PAUSED")
		self.cue:SetTextColor(0.8, 0.8, 0.8)
		self.cueSub:SetText(keyLabel("start") .. " to resume")
	else
		local cue = ns.db.coach and eng:GetCue()
		ns.Extras.Cue(cue)
		local c = cue and CUES[cue]
		if c then
			local k = c[5] and keyLabel(c[5])
			self.cue:SetText((k and k ~= "") and ("%s  |cffcccccc(%s)|r"):format(c[1], k) or c[1])
			self.cue:SetTextColor(c[2], c[3], c[4])
		else
			self.cue:SetText("")
		end
		local sub = {}
		if tut then sub[#sub + 1] = tut end
		if ns.db.coach then
			local adv = eng:Advice()
			if adv then
				sub[#sub + 1] = ("|cffffd100Next: %s (%s)|r"):format(abilityName(adv), keyLabel(adv))
			elseif not eng:Rotation() then
				if eng:Ready("kick") then sub[#sub + 1] = "|cffffd100Strider Kick (" .. keyLabel("kick") .. ")|r" end
				if eng:Ready("mongoose") then sub[#sub + 1] = "|cffffd100Mongoose Bite (" .. keyLabel("mongoose") .. ")|r" end
			end
		end
		self.cueSub:SetText(table.concat(sub, "    "))
	end

	local zi = ZONE_INFO[eng:Zone()]
	self.distText:SetText(ns.db.distText ~= false and ("%.1f yd  %s"):format(eng.dist, zi[1]) or "")
	self.distText:SetTextColor(zi[2], zi[3], zi[4])
	local state = {}
	state[#state + 1] = eng.autoShotOn and "|cff5aa5ffAuto Shot on|r" or "|cff777777Auto Shot off|r"
	state[#state + 1] = eng.meleeOn and "|cffff8c26Attack on|r" or "|cff777777Attack off|r"
	if eng.face > 0 then state[#state + 1] = "|cffff8040facing away|r" end
	if eng.speedBuff > 0 then state[#state + 1] = "|cff40ff40+30% speed|r" end
	if (eng.buffs.rapidfire or 0) > 0 then state[#state + 1] = ("|cffffd100Rapid Fire %ds|r"):format(eng.buffs.rapidfire + 0.99) end
	if eng.mongooseLit > 0 then state[#state + 1] = "|cffffd100Expose Prey|r" end
	self.stateText:SetText(table.concat(state, "   "))
	if not eng.running then self.timeText:SetText("")
	elseif s.duration > 0 then self.timeText:SetText(("%ds"):format(floor(max(0, s.duration - eng.t) + 0.99)))
	else self.timeText:SetText(("Free %d:%02d"):format(floor(eng.t / 60), floor(eng.t % 60))) end
	local streak = eng.st.streak
	self.streakText:SetText(streak > 1 and ("|cff40ff40streak %d|r"):format(streak) or "")

	-- Cast bar.
	local cb = self.castBar
	if eng.casting then
		local c = eng.casting
		cb:SetValue(min(1, (eng.t - c.start) / c.dur))
		cb.right:SetText(("%.1fs"):format(max(0, c.endAt - eng.t)))
		cb:Show()
	elseif cb.flash > 0 then
		cb.flash = cb.flash - dt
		if cb.flash <= 0 then cb:Hide() end
	else
		cb:Hide()
	end

	-- Auto Shot bar (style from Settings > Display, like Appel Swings Forever).
	local sb = self.shotBar
	local style = ns.db.swingStyle or "default"
	local p = 1 - eng.rr / eng.shotSpeed
	local winding = eng.rr <= eng.windup
	local r, g, b = 0.25, 0.55, 1.0
	if eng.running and eng.blocked then r, g, b = 1, 0.2, 0.2 end
	if style == "twophase" then
		-- Reload: a white bar drains (you may move). Windup: the fill grows (stand still).
		self.windupTex:Hide(); self.autoLine:Hide(); self.autoLine2:Hide(); self.bandL:Hide(); self.bandR:Hide()
		if winding then
			sb:SetValue(1 - eng.rr / eng.windup)
		else
			sb:SetValue((eng.rr - eng.windup) / max(0.01, eng.shotSpeed - eng.windup))
			if not (eng.running and eng.blocked) then r, g, b = 0.85, 0.85, 0.85 end
		end
	elseif style == "twobands" then
		self.windupTex:Hide(); self.autoLine:Show(); self.autoLine2:Show()
		sb:SetValue(0)
		self.bandL:SetWidth(max(1, BAR_W / 2 * p)); self.bandR:SetWidth(max(1, BAR_W / 2 * p))
		self.bandL:SetColorTexture(r, g, b, 1); self.bandR:SetColorTexture(r, g, b, 1)
		self.bandL:Show(); self.bandR:Show()
	else
		self.windupTex:Show(); self.autoLine:Show(); self.autoLine2:Hide(); self.bandL:Hide(); self.bandR:Hide()
		sb:SetValue(p)
	end
	if self.resetFlashT and self.resetFlashT > 0 then
		self.resetFlashT = self.resetFlashT - dt
		self.resetFlash:SetColorTexture(1, 0.55, 0.15, 0.6 * self.resetFlashT / 0.35)
	else
		self.resetFlash:SetColorTexture(1, 0.55, 0.15, 0)
	end
	sb.label:SetText(ns.db.swingText ~= false and "Auto Shot" or "")
	if eng.running and eng.blocked then
		sb:SetStatusBarColor(1, 0.2, 0.2)
		local why
		if not eng.autoShotOn then why = "Auto Shot is off!"
		elseif eng.face > 0 then why = "turn around!"
		elseif eng.moving then why = "stop moving!"
		elseif eng.dist < s.minRange then why = "too close!"
		elseif eng.dist > s.maxRange then why = "out of range!"
		else why = "retrying..." end
		sb.right:SetText(why)
	else
		sb:SetStatusBarColor(r, g, b)
		sb.right:SetText(ns.db.swingText == false and "" or (winding and "winding up: stand still" or ("%.1fs"):format(eng.rr)))
	end
	if self.resetFlashT and self.resetFlashT > 0 then sb.right:SetText("restarted by your swing") end

	local mb = self.meleeBar
	local ms = s.meleeSpeed / (eng.meleeHaste or 1)
	mb:SetValue(1 - eng.mr / ms)
	if eng.mr <= 0 then
		local inRange = eng.dist <= s.meleeRange
		mb.right:SetText(not inRange and "ready: get in melee" or (eng.meleeOn and "swing!" or "attack is off!"))
		mb:SetStatusBarColor(1, 0.8, 0.2)
	else
		mb.right:SetText(("%.1fs"):format(eng.mr))
		mb:SetStatusBarColor(1, 0.55, 0.15)
	end

	if eng:Rotation() then
		self.gcdBar:SetValue(eng.gcdLeft / s.gcd)
		self.manaBar:SetValue(eng.mana / s.manaMax)
		self.manaBar.right:SetText(("%d / %d"):format(eng.mana, s.manaMax))
	end

	self:UpdateRange(dt)

	-- Position bar.
	local pb = self.posBar
	local span = pb.span or 20
	pb.you:ClearAllPoints()
	pb.you:SetPoint("CENTER", pb, "LEFT", BAR_W * min(eng.dist, span) / span, 0)
	local gd = ns.db.ghostMarker and eng.running and self:GhostDist(eng.t)
	if gd then
		pb.ghost:ClearAllPoints()
		pb.ghost:SetPoint("CENTER", pb, "LEFT", BAR_W * min(gd, span) / span, 0)
		pb.ghost:Show()
		pb.label:SetText("|cffffffffyou|r |cffaaaaaaghost|r")
	else
		pb.ghost:Hide()
		pb.label:SetText("|cffffffffyou|r")
	end

	-- Timeline.
	local shots, melee = eng:Upcoming(TIMELINE_SECS)
	local pxs = BAR_W / TIMELINE_SECS
	for i = 1, 4 do
		local st, w, m = self.tlShots[i], self.tlWind[i], self.tlMelee[i]
		local ts = shots[i]
		if ts then
			st:ClearAllPoints(); st:SetPoint("LEFT", self.timeline, "LEFT", ts * pxs - 1, 0); st:Show()
			local w0 = max(0, ts - eng.windup)
			w:ClearAllPoints()
			w:SetPoint("LEFT", self.timeline, "LEFT", w0 * pxs, 0)
			w:SetWidth(max(1, (ts - w0) * pxs)); w:Show()
		else st:Hide(); w:Hide() end
		local tm = melee[i]
		if tm then
			m:ClearAllPoints(); m:SetPoint("BOTTOMLEFT", self.timeline, "BOTTOMLEFT", tm * pxs - 1, 0); m:Show()
		else m:Hide() end
	end

	-- Ability grid.
	local pulse = 0.5 + 0.5 * sin(GetTime() * 10)
	local adv = ns.db.coach and eng:Advice()
	for id, b in pairs(self.abilities) do
		if b:IsShown() then
			local a = ns.Data.abilities[id]
			local left, total = 0, 1
			if id == "raptor" then
				left, total = eng.raptorCD, s.raptorCD
			elseif a then
				left = eng:CooldownLeft(id)
				total = a.groupCd and left <= a.groupCd and a.groupCd or (a.cd or 1)
				if a.gcd and eng.gcdLeft > left then left, total = eng.gcdLeft, s.gcd end
			end
			self:SetCooldown(b, left, total)
			if id == "mongoose" and eng.mongooseLit <= 0 then b.icon:SetDesaturated(true) end
			if id == "raptor" then
				if eng.meleeOn then b.on:Show() else b.on:Hide() end
			elseif id == "autoshot" then
				if eng.autoShotOn then b.on:Show() else b.on:Hide() end
			elseif a and a.aura and eng.auras[a.aura.key] then b.on:Show()
			elseif a and a.buff and (eng.buffs[a.buff] or 0) > 0 then b.on:Show()
			else b.on:Hide() end
			local queued = (id == "raptor" and eng.raptorQueued) or eng.queued == id or (self.targeting and self.targeting.id == id)
			local hint = ns.db.coach and (adv == id or (not eng:Rotation() and id ~= "autoshot" and eng:Ready(id)
				and (id ~= "raptor" or eng.dist <= s.meleeRange) and (id ~= "wingclip" or not eng:MeleeSoon())) or (id == "autoshot" and eng:Ready("autoshot")))
			for _, g in ipairs(b.glow) do
				if queued then g:Show(); g:SetAlpha(1)
				elseif hint then g:Show(); g:SetAlpha(pulse)
				else g:Hide() end
			end
		end
	end

	-- Live wasted time: only in the end report unless asked for (Settings > Display).
	if eng.running and not ns.db.liveWaste then
		if s.duration == 0 then self.stats:SetText(self:FreeLine())
		else self.stats:SetText(eng.paused and "|cff999999Paused|r" or "") end
		return
	end
	local st = eng.st
	local best = ns.db.best[self:BestKey()]
	local rot = ""
	if eng:Rotation() then
		local busy, idle = st.gcdBusy, st.gcdIdle
		rot = ("   |cffffd100GCD used %d%%|r  idle %.1fs  OOM %.1fs"):format(100 * busy / max(0.001, busy + idle), idle, st.oom)
	end
	self.stats:SetText(("|cffffd100Wasted %.2fs|r   walk-in %.2f   walk-out %.2f   extra steps %.2f (%.1f yd)   melee wait %.2f   Auto Shot delay %.2f\nweaves %d (clean %d)  skipped %d%s%s%s"):format(
		eng:WasteTotal(), st.reactIn, st.reactOut, st.extra, st.extraYards, st.meleeWait, st.clip,
		st.weaves, st.clean, st.skipped, st.mechHits > 0 and ("  |cffff6040mechanic hits " .. st.mechHits .. "|r") or "",
		rot, best and ("   |cff999999best %d|r"):format(best.score) or ""))
end

function UI:SetCooldown(b, left, total)
	if left > 0 then
		b.cd:SetHeight(max(1, ICON * min(1, left / max(total, 0.01))))
		b.cd:Show()
		b.cdText:SetText(left >= 60 and ("%dm"):format(math.ceil(left / 60)) or (left >= 1 and floor(left + 0.5) or ("%.1f"):format(left)))
		b.icon:SetDesaturated(true)
	else
		b.cd:Hide()
		b.cdText:SetText("")
		b.icon:SetDesaturated(false)
	end
end

function UI:Toggle_Window()
	self:Create()
	if self.frame:IsShown() then self.frame:Hide() else self.frame:Show() end
end
