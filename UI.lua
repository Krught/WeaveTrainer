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
local VIEW_W, VIEW_H = 576, 300
local BAR_W, TIMELINE_SECS = 340, 6
local ICON = 34

-- Camera: CAM_BACK yards behind you, CAM_H yards up. Depth z is measured from the camera.
-- CAM_H and HORIZON change with the camera view (see UI:UpdateCamera).
local CAM_BACK, CAM_H, FOCAL = 6, 1.6, 600
local HORIZON = VIEW_H - 65
local Z_MIN = CAM_H * FOCAL / HORIZON + 0.05 -- the depth where the ground meets the bottom edge
local LANE = 2.6
local RB_W, RB_H = 110, 25 -- Appel's readout size
local DUMMY_X = 0.7

local function project(z, x, h)
	local s = FOCAL / z
	return VIEW_W / 2 + x * s, HORIZON - (CAM_H - h) * s, s
end

-- World: y = yards from the boss along the lane (you stand at y = distance),
-- x = sideways (+ is to your right when you face the boss). The camera sits
-- at (cx, cy), CAM_H up, looking along (fx, fy); (rx, ry) is its right.
-- Views: 0 = behind you, 90 = from your left, 180 = from the boss's side,
-- 270 = from your right, "custom" = orbit around you with the mouse
-- (yaw in degrees like the angles above, pitch, distance in yards).
local CAM = { cx = 0, cy = CAM_BACK, fx = 0, fy = -1, rx = 1, ry = 0, angle = 0 }
UI.CAM = CAM
UI.VIEW_ANGLES = { 0, 90, 180, 270, "custom" }
UI.VIEW_NAMES = { [0] = "Behind you", [90] = "Left side", [180] = "Boss side", [270] = "Right side", custom = "Custom" }
local CUSTOM_DEFAULT = { yaw = 30, pitch = 20, dist = 9 }
local PITCH_MIN, PITCH_MAX, DIST_MIN, DIST_MAX = 2, 70, 3, 45
local PLAYER_X = -1.7 -- where you stand sideways (keeps you off the dummy in the default view)

-- Depth and sideways offset of world point (x, y) from the camera.
local function toCam(x, y)
	local dx, dy = x - CAM.cx, y - CAM.cy
	return dx * CAM.fx + dy * CAM.fy, dx * CAM.rx + dy * CAM.ry
end

-- World point -> screen x, y, pixels per yard, depth.
local function projectW(x, y, h)
	local z, lat = toCam(x, y)
	if z < 0.3 then z = 0.3 end
	local sx, sy, sc = project(z, lat, h)
	return sx, sy, sc, z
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
	t.rgba = { r or 1, g or 1, b or 1, a or 1 }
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
	if id == "attack" then return "Attack" end
	local mi = type(id) == "string" and tonumber(id:match("^m(%d+)$"))
	if mi then
		local m = ns.db.macros and ns.db.macros[mi]
		return m and ("Macro: " .. (m.name ~= "" and m.name or mi)) or "Macro"
	end
	return a and a.name or id
end
UI.ActionName = abilityName

-- The icon for an action or a macro ("m<i>": the icon of the first thing it casts).
function UI.ActionIcon(id)
	if id == "autoshot" then return "Interface\\Icons\\Ability_Whirlwind" end
	if id == "attack" then
		return (GetInventoryItemTexture and GetInventoryItemTexture("player", 16)) or "Interface\\Icons\\INV_Sword_04"
	end
	local mi = type(id) == "string" and tonumber(id:match("^m(%d+)$"))
	if mi then
		local first = ns.Macros.FirstAction(mi)
		return first and first ~= ("m" .. mi) and UI.ActionIcon(first) or "Interface\\Icons\\INV_Misc_QuestionMark"
	end
	local a = ns.Data.abilities[id]
	return a and a.icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Is the action part of this drill? (Macros always are.)
function UI:ActionAvailable(id)
	local s = self.eng.s
	if type(id) == "string" and id:match("^m%d+$") then return true end
	if id == "autoshot" then return s.needAutoShot ~= false end
	if id == "raptor" or id == "attack" or id == "wingclip" then return true end
	if id == "kick" then return s.useKick end
	if id == "mongoose" then return s.useMongoose end
	if id == "mark" then return not s.markAlways end
	return s.mode == "rotation"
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
	-- Weapons, haste, run speed: your equipped gear, or the Rules values.
	if ns.db.gearSource ~= "custom" then
		local g = ns.Stats.Gear()
		if g then for k, v in pairs(g) do s[k] = v end end
	end
	-- Mana: your real character, or Settings > Character.
	local m = ns.Stats.Mana()
	if m then
		if m.manaMax then s.manaMax = m.manaMax end
		if m.mp5 then s.mp5 = m.mp5 end
		if m.spiritRegen then s.spiritRegen = m.spiritRegen end
	end
	for k, v in pairs(overrides or {}) do s[k] = v end
	if ns.db.usePing and GetNetStats then
		local _, _, home, world = GetNetStats()
		local ms = max(home or 0, world or 0)
		if ms > 0 then s.latency = ms end
	end
	return s
end

function UI:NewEngine(overrides)
	if ns.Player.active then ns.Player.Exit(true) end
	local settings = self:DrillSettings(overrides)
	local seed = floor((GetTime and GetTime() or 1) * 1000) % 100000 + 1
	local eng = Engine.New(settings, seed)
	eng.onEvent = function(ev, ...) UI:OnEngineEvent(ev, ...) end
	self.eng = eng
	self.drillSettings, self.seed = settings, seed
	self.ghost, self.ghostEng, self.simGhost = nil, nil, nil
	self:CancelTargeting()
	if self.windupTex then self:LayoutBars() end
	if self.results then self.results:Hide() end
	if self.frame then self:RefreshButtons() end
end

-- Start the drill, and the perfect ghost on the same drill (same seed): it
-- plays alongside you, a step behind (UI:StepGhost), for the position bar and the replay.
-- Training against an imported WoWSims run, that run is the ghost instead.
function UI:StartDrill()
	if ns.Player.active then ns.Player.Exit(true) end
	local eng = self.eng
	local simRec = ns.Sim.GhostRec()
	local okSim, simPB = false, nil
	if simRec then okSim, simPB = pcall(ns.Playback.New, simRec) end
	if okSim and simPB then
		self.simGhost, self.ghostEng, self.ghost = simPB, nil, simRec
	else
		self.simGhost = nil
		local ok, g = pcall(function()
			local e = Engine.New(self.drillSettings, self.seed)
			e:Start()
			return e
		end)
		if ok then self.ghostEng, self.ghost = g, g.rec else self.ghostEng, self.ghost = nil, nil end
	end
	eng:Start()
	ns.Extras.Cue(nil)
end

-- Keep the ghost up with the drill (fixed 0.02 s steps, so it plays the same at any frame rate).
function UI:StepGhost()
	local sg = self.simGhost
	if sg then
		if not pcall(sg.Seek, sg, self.eng.t) then self.simGhost = nil end
		return
	end
	local g = self.ghostEng
	if not g or not g.running then return end
	local ok = pcall(g.BotAdvance, g, self.eng.t, 2000)
	if not ok then self.ghostEng = nil end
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
	self.groundTex = { sky = sky, ground = ground, line = horizon }

	self.bands = {
		melee = tex(view, "ARTWORK", 0, 0.2, 0.8, 0.2, 0.30),
		dead  = tex(view, "ARTWORK", 0, 0.9, 0.15, 0.15, 0.35),
		spot  = tex(view, "ARTWORK", 0, 1.0, 0.8, 0.1, 0.35),
		range = tex(view, "ARTWORK", 0, 0.3, 0.5, 0.9, 0.16),
	}
	self.marks = {}
	for _, yd in ipairs({ "melee", "min", 15, 20, 25, 30, 35 }) do
		local line
		if view.CreateLine then
			line = view:CreateLine(nil, "ARTWORK", nil, 1)
			line:SetThickness(1)
			line:SetColorTexture(1, 1, 1, 0.25)
		else
			line = tex(view, "ARTWORK", 1, 1, 1, 1, 0.25)
			line:SetHeight(1)
		end
		self.marks[#self.marks + 1] = { yd = yd, line = line, label = text(view, "GameFontDisableSmall") }
	end

	local d = {}
	self.dummy = d
	-- Its own layer, so it can draw in front of or behind your model.
	local df = CreateFrame("Frame", nil, view)
	self.dummyFrame = df
	df:SetAllPoints()
	df:SetFrameLevel(view:GetFrameLevel() + 1)
	d.shadow = tex(df, "ARTWORK", 2, 0, 0, 0, 0.45)
	d.base = tex(df, "ARTWORK", 3, 0.25, 0.17, 0.08, 1)
	d.post = tex(df, "ARTWORK", 3, 0.42, 0.28, 0.13, 1)
	d.arms = tex(df, "ARTWORK", 4, 0.42, 0.28, 0.13, 1)
	d.body = tex(df, "ARTWORK", 5, 0.78, 0.66, 0.38, 1)
	d.belt = tex(df, "ARTWORK", 6, 0.35, 0.22, 0.1, 1)
	d.head = tex(df, "ARTWORK", 5, 0.82, 0.71, 0.42, 1)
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

	-- Camera view button (top right of the view).
	self.viewBtn = button(view, "", 104, function() UI:SetView() end)
	self.viewBtn:SetSize(104, 18)
	self.viewBtn:SetPoint("TOPRIGHT", -6, -6)
	self.viewBtn:SetFrameLevel(view:GetFrameLevel() + 8)
	self.viewBtn:SetScript("OnEnter", function(b)
		GameTooltip:SetOwner(b, "ANCHOR_LEFT")
		GameTooltip:SetText("Camera view")
		GameTooltip:AddLine("Click: next view (behind, left, boss side, right, custom).", 1, 1, 1, true)
		GameTooltip:AddLine("Right-drag the view to orbit the camera (switches to Custom). In Custom, left-drag orbits too and the mouse wheel zooms.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	self.viewBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	self:SetView(ns.db.viewAngle or 0)

	-- Mouse on the view: orbit / zoom the custom camera; elsewhere a left-drag
	-- still moves the window, as it does on the rest of it.
	view:EnableMouse(true)
	view:EnableMouseWheel(true)
	view:SetScript("OnMouseDown", function(_, btn) UI:ViewMouseDown(btn) end)
	view:SetScript("OnMouseUp", function(_, btn) UI:ViewMouseUp(btn) end)
	view:SetScript("OnMouseWheel", function(_, delta) UI:ViewWheel(delta) end)

	-- Sideways toggle: which way the turn / strafe keys take you.
	self.sideBtn = button(view, "", 104, function() UI:SetSideIn() end)
	self.sideBtn:SetSize(104, 18)
	self.sideBtn:SetPoint("TOPRIGHT", self.viewBtn, "BOTTOMRIGHT", 0, -2)
	self.sideBtn:SetFrameLevel(view:GetFrameLevel() + 8)
	self.sideBtn:SetScript("OnEnter", function(b)
		GameTooltip:SetOwner(b, "ANCHOR_LEFT")
		GameTooltip:AddLine("Standing sideways")
		GameTooltip:AddLine("Which way your turn and strafe keys take you: left goes in (toward the target) or left goes out. "
			.. "Turn keys turn you a quarter (turn back to face the target to shoot or swing). Strafe keys don't turn you: you move in or out at full speed with the target still in front.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	self.sideBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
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

-- Put texture t on screen as the quad p1..p4 (in order around it: they
-- become its top-left, top-right, bottom-right and bottom-left corners).
local function setQuad(view, t, p1, p2, p3, p4)
	local minX, maxX = min(p1[1], p2[1], p3[1], p4[1]), max(p1[1], p2[1], p3[1], p4[1])
	local minY, maxY = min(p1[2], p2[2], p3[2], p4[2]), max(p1[2], p2[2], p3[2], p4[2])
	if maxY - minY < 1 then maxY = minY + 1 end
	if maxX - minX < 1 then maxX = minX + 1 end
	t:ClearAllPoints()
	t:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", minX, minY)
	t:SetPoint("TOPRIGHT", view, "BOTTOMLEFT", maxX, maxY)
	if t.SetVertexOffset then
		t:SetVertexOffset(1, p1[1] - minX, p1[2] - maxY)
		t:SetVertexOffset(2, p4[1] - minX, p4[2] - minY)
		t:SetVertexOffset(3, p2[1] - maxX, p2[2] - maxY)
		t:SetVertexOffset(4, p3[1] - maxX, p3[2] - minY)
	end
	t:Show()
end

-- A second texture for a band, for when clipping leaves five corners (seen
-- at an angle in the custom view). It follows the band's Hide and colour.
local function bandExtra(t)
	if t.extra then return t.extra end
	local layer, sub = t:GetDrawLayer()
	local e = t:GetParent():CreateTexture(nil, layer, nil, sub)
	e:SetColorTexture(unpack(t.rgba or { 1, 1, 1, 1 }))
	e:Hide()
	local hide, setColor = e.Hide, e.SetColorTexture
	t.Hide = function(self) hide(self); hide(e) end
	t.SetColorTexture = function(self, ...) setColor(self, ...); setColor(e, ...) end
	t.extra = e
	return e
end

-- A patch of ground: lane yards y1..y2 (from the boss), sideways -halfW..halfW
-- (centred on cx). Clipped where it runs under the bottom of the view, then
-- drawn as a quad (two when the clipping leaves five corners).
local function placeBand(view, t, y1, y2, halfW, cx)
	cx = cx or 0
	local x1, x2 = cx - halfW, cx + halfW
	if y2 <= y1 then t:Hide(); return end
	local zmin = max(Z_MIN, 0.3)
	local poly = { { x1, y1 }, { x2, y1 }, { x2, y2 }, { x1, y2 } }
	local pts = {}
	for i = 1, 4 do
		local a, b = poly[i], poly[i % 4 + 1]
		local za, zb = toCam(a[1], a[2]), toCam(b[1], b[2])
		if za >= zmin then pts[#pts + 1] = a end
		if (za >= zmin) ~= (zb >= zmin) then
			local k = (zmin - za) / (zb - za)
			pts[#pts + 1] = { a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k }
		end
	end
	if #pts < 3 then t:Hide(); return end
	for i, c in ipairs(pts) do
		local px, py = projectW(c[1], c[2], 0)
		pts[i] = { px, py }
	end
	if #pts == 3 then
		setQuad(view, t, pts[1], pts[2], pts[3], pts[3])
	else
		setQuad(view, t, pts[1], pts[2], pts[3], pts[4])
	end
	if #pts == 5 then
		setQuad(view, bandExtra(t), pts[1], pts[4], pts[5], pts[5])
	elseif t.extra then
		t.extra:Hide()
	end
end

-- An upright billboard standing at world (wx, wy): sideways x1..x2 yards from
-- its centre, heights h1..h2.
local function placeRect(view, t, wx, wy, x1, x2, h1, h2, dx)
	local px, _, sc, z = projectW(wx, wy, 0)
	dx = dx or 0
	local ax, bx = px + x1 * sc, px + x2 * sc
	local ay, by = HORIZON - (CAM_H - h1) * sc, HORIZON - (CAM_H - h2) * sc
	t:ClearAllPoints()
	t:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", ax + dx, ay)
	t:SetPoint("TOPRIGHT", view, "BOTTOMLEFT", max(bx, ax + 1) + dx, max(by, ay + 1))
end

-- Your model: where you stand, sized by distance (the default view keeps the
-- original 190 x 240 frame just left of centre).
function UI:PlaceModel()
	local m = self.model
	if not m then return end
	local px, gy, sc = projectW(PLAYER_X, self.eng.dist, 0)
	local k = sc / 100
	local w, h = floor(190 * k + 0.5), floor(240 * k + 0.5)
	local key = floor(px) .. ":" .. floor(gy) .. ":" .. w
	if key == self.modelPlace then return end
	self.modelPlace = key
	m:ClearAllPoints()
	m:SetSize(max(20, w), max(24, h))
	m:SetPoint("BOTTOM", self.view, "BOTTOMLEFT", px, gy - 43 * k)
end

-- Where the camera is this frame (smoothly following you in the side views).
function UI:UpdateCamera(dt)
	local eng = self.eng
	local a = ns.db.viewAngle or 0
	local d = eng.dist
	CAM.angle = a
	local camH, hor
	if a == "custom" then
		-- Orbit around you (chest high): yaw like the fixed views, pitch up from level.
		local c = self:CustomCam()
		local yaw, pitch = math.rad(c.yaw), math.rad(c.pitch)
		local horiz = max(0.5, c.dist * math.cos(pitch))
		camH = 1 + c.dist * math.sin(pitch)
		CAM.fx, CAM.fy = math.sin(yaw), -math.cos(yaw)
		CAM.cx, CAM.cy = PLAYER_X - CAM.fx * horiz, d - CAM.fy * horiz
		CAM.angle = c.yaw
		-- Keep you a little below the middle of the view: the horizon moves up as the camera does.
		hor = floor(max(20, VIEW_H * 0.4 + (camH - 1) * FOCAL / horiz))
	elseif a == 0 then
		camH, hor = 1.6, VIEW_H - 65
		CAM.cx, CAM.cy, CAM.fx, CAM.fy = 0, d + CAM_BACK, 0, -1
	elseif a == 180 then
		-- Behind and a little to the side of the boss, so it doesn't hide you.
		camH, hor = 2.2, VIEW_H - 65
		CAM.cx, CAM.cy, CAM.fx, CAM.fy = -1.0, -8, 0, 1
	else
		-- Higher up, so the lane (seen side on) isn't a thin strip.
		camH, hor = 3.5, floor(VIEW_H * 0.75)
		-- Side views: frame the boss and you (and the shooting spot), a few
		-- yards spare at each end; only moves once you're past the spot.
		local far = max(d, eng:Spot() + 1.5)
		local half = far / 2 + 2.5
		local want = half * FOCAL / (VIEW_W / 2) -- distance that fits `half` yards each side
		local cy = far / 2
		local k = min(1, (dt or 1) * 4)
		self.camL = self.camL and (self.camL + (want - self.camL) * k) or want
		self.camY = self.camY and (self.camY + (cy - self.camY) * k) or cy
		if a == 90 then CAM.cx, CAM.fx = -self.camL, 1 else CAM.cx, CAM.fx = self.camL, -1 end
		CAM.cy, CAM.fy = self.camY, 0
	end
	if a ~= 90 and a ~= 270 then self.camL, self.camY = nil, nil end
	CAM.rx, CAM.ry = -CAM.fy, CAM.fx
	if camH ~= CAM_H or hor ~= HORIZON then
		CAM_H, HORIZON = camH, hor
		Z_MIN = CAM_H * FOCAL / HORIZON + 0.05
		self:LayoutGround()
	end
end

-- Sky, ground and horizon line follow the camera's horizon.
function UI:LayoutGround()
	local g = self.groundTex
	if not g then return end
	g.sky:ClearAllPoints()
	g.sky:SetPoint("TOPLEFT"); g.sky:SetPoint("BOTTOMRIGHT", self.view, "TOPRIGHT", 0, -(VIEW_H - HORIZON))
	g.ground:ClearAllPoints()
	g.ground:SetPoint("BOTTOMLEFT"); g.ground:SetPoint("TOPRIGHT", self.view, "BOTTOMRIGHT", 0, HORIZON)
	g.line:ClearAllPoints()
	g.line:SetPoint("LEFT", self.view, "BOTTOMLEFT", 0, HORIZON)
	g.line:SetPoint("RIGHT", self.view, "BOTTOMRIGHT", 0, HORIZON)
	-- Looking down steeply (custom view) the horizon can be above the view.
	local skyShown = HORIZON < VIEW_H
	g.sky:SetShown(skyShown); g.line:SetShown(skyShown)
	g.ground:ClearAllPoints()
	g.ground:SetPoint("BOTTOMLEFT")
	g.ground:SetPoint("TOPRIGHT", self.view, "BOTTOMRIGHT", 0, min(HORIZON, VIEW_H))
end

-- Left = in / left = out (nil: swap).
function UI:SetSideIn(v)
	local cur = ns.db.settings.sideIn or "left"
	v = v or (cur == "left" and "right" or "left")
	ns.db.settings.sideIn = v
	if self.eng then self.eng.s.sideIn = v end
	self:RefreshSide()
end

function UI:RefreshSide()
	if not self.sideBtn then return end
	local leftIn = (ns.db.settings.sideIn or "left") ~= "right"
	self.sideBtn:SetText(leftIn and "Left = in" or "Left = out")
end

-- The custom camera's saved yaw / pitch / distance.
function UI:CustomCam()
	local c = ns.db.customCam
	if type(c) ~= "table" then
		c = { yaw = CUSTOM_DEFAULT.yaw, pitch = CUSTOM_DEFAULT.pitch, dist = CUSTOM_DEFAULT.dist }
		ns.db.customCam = c
	end
	c.yaw = tonumber(c.yaw) or CUSTOM_DEFAULT.yaw
	c.pitch = min(PITCH_MAX, max(PITCH_MIN, tonumber(c.pitch) or CUSTOM_DEFAULT.pitch))
	c.dist = min(DIST_MAX, max(DIST_MIN, tonumber(c.dist) or CUSTOM_DEFAULT.dist))
	return c
end

function UI:ViewMouseDown(btn)
	local custom = ns.db.viewAngle == "custom"
	if btn == "LeftButton" and not custom then
		if self.frame:IsMovable() then self.frame:StartMoving(); self.viewMovingFrame = true end
		return
	end
	if btn ~= "LeftButton" and btn ~= "RightButton" then return end
	if not custom then
		-- Start orbiting from the view you were in.
		local c = self:CustomCam()
		c.yaw = tonumber(ns.db.viewAngle) or 0
		self:SetView("custom")
	end
	local x, y = GetCursorPosition()
	self.camDrag = { btn = btn, x = x, y = y }
	self.view:SetScript("OnUpdate", function() UI:ViewDragUpdate() end)
end

function UI:ViewDragUpdate()
	local dr = self.camDrag
	if not dr or not IsMouseButtonDown(dr.btn) then self:ViewMouseUp(dr and dr.btn); return end
	local x, y = GetCursorPosition()
	local sc = self.view:GetEffectiveScale()
	local dx, dy = (x - dr.x) / sc, (y - dr.y) / sc
	dr.x, dr.y = x, y
	if dx == 0 and dy == 0 then return end
	local c = self:CustomCam()
	c.yaw = (c.yaw + dx * 0.4) % 360
	c.pitch = min(PITCH_MAX, max(PITCH_MIN, c.pitch - dy * 0.3))
	self.modelFacing = nil
end

function UI:ViewMouseUp()
	if self.viewMovingFrame then
		self.viewMovingFrame = nil
		self.frame:StopMovingOrSizing()
		self:SavePosition()
	end
	if self.camDrag then
		self.camDrag = nil
		self.view:SetScript("OnUpdate", nil)
	end
end

-- Mouse wheel over the view: zoom the custom camera, unless that wheel key
-- (with its modifiers) is bound to something.
function UI:ViewWheel(delta)
	local KB = ns.Keybinds
	local key = delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN"
	if ns.db.viewAngle ~= "custom" or KB.capturing or (self.keymap and self.keymap[KB.KeyString(key)]) then
		return self:OnWheel(delta)
	end
	local c = self:CustomCam()
	c.dist = min(DIST_MAX, max(DIST_MIN, c.dist * (delta > 0 and 0.88 or 1 / 0.88)))
end

function UI:SetView(angle)
	if angle == nil then
		local cur = ns.db.viewAngle or 0
		local list = UI.VIEW_ANGLES
		angle = list[1]
		for i, v in ipairs(list) do
			if v == cur then angle = list[i % #list + 1] end
		end
	end
	ns.db.viewAngle = angle
	self.camL, self.camY, self.modelFacing = nil, nil, nil
	if self.viewBtn then self.viewBtn:SetText("View: " .. (UI.VIEW_NAMES[angle] or angle)) end
end

function UI:DrawScene()
	local eng, s, view = self.eng, self.eng.s, self.view
	self:UpdateCamera(self.lastDt)
	local spot = eng:Spot()
	local sideK = math.abs(CAM.fx) -- 0 looking along the lane, 1 looking across it
	local side = sideK > 0.7

	local colors = ns.db.worldColors
	if colors then
		placeBand(view, self.bands.melee, 0, s.meleeRange, LANE)
		placeBand(view, self.bands.dead, s.meleeRange, s.minRange, LANE)
		placeBand(view, self.bands.spot, s.minRange, spot + 0.5, LANE)
		placeBand(view, self.bands.range, spot + 0.5, s.maxRange, LANE)
	else
		for _, b in pairs(self.bands) do b:Hide() end
	end

	for _, m in ipairs(self.marks) do
		local yd = (m.yd == "min" and s.minRange) or (m.yd == "melee" and s.meleeRange) or m.yd
		-- The line across the lane, clipped where it runs under the bottom of the view.
		local x1, x2 = -LANE, LANE
		local za, zb = toCam(x1, yd), toCam(x2, yd)
		local zmin = max(Z_MIN, 0.3)
		local visible = colors and (za > zmin or zb > zmin)
		local ax, ay, bx, by
		if visible then
			if za < zmin then x1 = x1 + (x2 - x1) * (zmin - za) / (zb - za)
			elseif zb < zmin then x2 = x1 + (x2 - x1) * (zmin - za) / (zb - za) end
			ax, ay = projectW(x1, yd, 0)
			bx, by = projectW(x2, yd, 0)
			visible = max(ax, bx) >= -20 and min(ax, bx) <= VIEW_W + 20 and min(ay, by) <= VIEW_H
		end
		if visible then
			m.line:ClearAllPoints()
			if m.line.SetStartPoint then
				m.line:SetStartPoint("BOTTOMLEFT", view, ax, ay)
				m.line:SetEndPoint("BOTTOMLEFT", view, bx, by)
			else
				m.line:SetPoint("LEFT", view, "BOTTOMLEFT", min(ax, bx), ay)
				m.line:SetPoint("RIGHT", view, "BOTTOMLEFT", max(ax, bx), ay)
			end
			m.line:Show()
			m.label:SetText(("%gyd"):format(floor(yd * 100 + 0.5) / 100))
			m.label:ClearAllPoints()
			if side then
				-- Under the near end of the line.
				local nx, ny = ax, ay
				if by < ay then nx, ny = bx, by end
				m.label:SetPoint("TOP", view, "BOTTOMLEFT", nx, ny - 2)
			else
				m.label:SetPoint("RIGHT", view, "BOTTOMLEFT", min(ax, bx) - 4, ay)
			end
			m.label:Show()
		else
			m.line:Hide(); m.label:Hide()
		end
	end

	local d = self.dummy
	local dx = 0
	if d.shake > 0 then dx = sin(d.shake * 60) * d.shake * 14 end
	local X, Y = DUMMY_X, 0
	local big = s.targetSize == "large" and 1.35 or 1
	-- Seen from the side the dummy is thinner (its arms point along your view).
	local w = 1 - 0.45 * sideK
	local armW = 1 - 0.75 * sideK
	placeRect(view, d.shadow, X, Y, -0.7 * big, 0.7 * big, -0.05, 0.03)
	placeRect(view, d.base, X, Y, -0.45 * big, 0.45 * big, 0, 0.12)
	placeRect(view, d.post, X, Y, -0.09 * big, 0.09 * big, 0.1, 1.0 * big, dx * 0.4)
	placeRect(view, d.body, X, Y, -0.38 * big * w, 0.38 * big * w, 0.85 * big, 1.7 * big, dx)
	placeRect(view, d.belt, X, Y, -0.39 * big * w, 0.39 * big * w, 1.05 * big, 1.13 * big, dx)
	placeRect(view, d.arms, X, Y, -0.85 * big * armW, 0.85 * big * armW, 1.42 * big, 1.54 * big, dx)
	placeRect(view, d.head, X, Y, -0.22 * big, 0.22 * big, 1.74 * big, 2.15 * big, dx)
	-- The dummy draws in front of you when it's the nearer one (boss-side view).
	local zd = toCam(X, Y)
	local zp = toCam(PLAYER_X, eng.dist)
	local front = zd < zp
	-- Behind the camera (custom view, orbiting past it): don't draw it.
	self.dummyFrame:SetShown(zd > 0.6)
	if front ~= self.dummyFront then
		self.dummyFront = front
		self.dummyFrame:SetFrameLevel(view:GetFrameLevel() + (front and 4 or 1))
	end
	local fl = d.flash
	for _, k in ipairs(d.parts) do
		if fl > 0 then d[k]:SetVertexColor(1, 1 - fl * 0.5, 1 - fl * 0.7) else d[k]:SetVertexColor(1, 1, 1) end
	end
	self.dummyChestX, self.dummyChestY = projectW(X, Y, 1.3)
	self.dummyHeadX, self.dummyHeadY = projectW(X, Y, 2.3 * big)
	self.playerBowX, self.playerBowY = projectW(PLAYER_X + 0.2, eng.dist, 1.0)
	self:PlaceModel()

	-- Targeting circle: a patch of ground `radius` yards around the aimed point.
	local tg = self.targeting
	if tg and tg.point then
		local r = tg.radius
		placeBand(view, self.reticle, tg.point - r, tg.point + r, r, DUMMY_X)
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
	local lat = (vx - VIEW_W / 2) * zz / FOCAL
	-- The ground point under the mouse, back in world coordinates: its lane yards.
	return CAM.cy + CAM.fy * zz + CAM.ry * lat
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
	-- Pre-move zone (after Appel Swings Forever): the end of the windup where
	-- you can already start moving, because the server sees it `latency` later.
	self.preMoveTex = tex(self.shotBar, "ARTWORK", 3, 0.3, 1, 0.4, 0.55)
	self.preMoveTex:Hide()
	self.preMoveTex2 = tex(self.shotBar, "ARTWORK", 3, 0.3, 1, 0.4, 0.55)
	self.preMoveTex2:Hide()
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

	-- Extra action bars (Bars.lua); where the ability grid used to be.
	ns.Bars.CreateExtra(self, f)

	-- Free-mode averages (or the wasted-time line if asked for) sit in the
	-- view's bottom-left corner, only while a drill runs.
	self.stats = text(self.fx, "GameFontHighlightSmall")
	self:CreateAuras()
	-- The buttons pressed last, a fading row above the target's debuffs (Recent.lua).
	local recent = ns.Recent.Create(self, self.fx)
	recent:SetPoint("BOTTOMLEFT", self.view, "BOTTOMLEFT", 8, 48)
	self.stats:SetPoint("BOTTOMLEFT", self.view, "BOTTOMLEFT", 8, 48 + ns.Recent.HEIGHT + 6) -- above that row
	self.stats:SetJustifyH("LEFT")
	self.stats:SetSpacing(2)
	self.stats:SetWidth(VIEW_W - 170)

	self.help = text(f, "GameFontDisableSmall")
	self.help:SetPoint("BOTTOMLEFT", 12, 66)
	self.help:SetWidth(FRAME_W - 24)
	self.help:SetJustifyH("LEFT")

	-- Two rows of buttons (playback controls take their place, Player.lua).
	local w1, w2 = 76, 66
	self.startBtn = button(f, "Start", 64, function() UI:StartOrPause() end)
	self.startBtn:SetPoint("BOTTOMLEFT", 12, 38)
	self.endBtn = button(f, "End", 44, function() UI:EndDrill() end)
	self.endBtn:SetPoint("LEFT", self.startBtn, "RIGHT", 4, 0)
	self.restartBtn = button(f, "Restart", 60, function() UI:RestartDrill() end)
	self.restartBtn:SetPoint("LEFT", self.endBtn, "RIGHT", 4, 0)
	self.watchBtn = button(f, "Watch", 56, function() ns.Player.StartBot() end)
	self.watchBtn:SetPoint("LEFT", self.restartBtn, "RIGHT", 4, 0)
	self.watchBtn:SetScript("OnEnter", function(b)
		GameTooltip:SetOwner(b, "ANCHOR_TOP")
		GameTooltip:SetText("Watch the bot")
		GameTooltip:AddLine("The perfect player plays this drill (your mode, encounter, target and length), looping until you stop it, with what it does and why. The first time it stops at every step.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	self.watchBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	self.durBtn = button(f, "", w1, function() UI:Cycle("duration", UI.DURATIONS) end)
	self.durBtn:SetPoint("LEFT", self.watchBtn, "RIGHT", 6, 0)
	self.modeBtn = button(f, "", w1, function() UI:Cycle("mode", MODES) end)
	self.modeBtn:SetPoint("LEFT", self.durBtn, "RIGHT", 6, 0)
	self.encBtn = button(f, "", w1, function() UI:Cycle("encounter", ENCOUNTERS) end)
	self.encBtn:SetPoint("LEFT", self.modeBtn, "RIGHT", 6, 0)
	self.coachBtn = button(f, "", w1, function() ns.db.coach = not ns.db.coach; UI:RefreshButtons() end)
	self.coachBtn:SetPoint("LEFT", self.encBtn, "RIGHT", 6, 0)

	local row2 = {
		{ "Keybinds", function() ns.Keybinds.Open() end },
		{ "Macros", function() ns.Macros.Open() end },
		{ "Bars", function() ns.Bars.Open() end },
		{ "Settings", function() ns.Settings.Open() end },
		{ "Challenges", function() ns.Challenges.Open() end },
		{ "WoWSims", function() ns.Sim.Open() end },
		{ "Replay", function() ns.Replay.Open() end }, -- History is inside it
	}
	local prev
	self.rowButtons = { self.startBtn, self.endBtn, self.restartBtn, self.watchBtn, self.durBtn, self.modeBtn, self.encBtn, self.coachBtn }
	for i, b in ipairs(row2) do
		local btn = button(f, b[1], w2, b[2])
		if i == 1 then btn:SetPoint("BOTTOMLEFT", 12, 12) else btn:SetPoint("LEFT", prev, "RIGHT", 4, 0) end
		prev = btn
		self.rowButtons[#self.rowButtons + 1] = btn
	end

	self:LayoutBars()
end

-- An action button: icon, cooldown, key, glow, "on" light. Used for the extra
-- bars and for the overlays on your real action bars. b.id is its action.
function UI:CreateSlot(parent, size)
	local b = CreateFrame("Button", nil, parent)
	size = size or ICON
	b:SetSize(size, size)
	b.size = size
	b.bg = tex(b, "BACKGROUND", 0, 0, 0, 0, 0.5)
	b.bg:SetAllPoints()
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetAllPoints()
	b.tint = tex(b, "ARTWORK", 1, 0.1, 0.3, 1, 0.45) -- not enough mana (blue), out of range (red)
	b.tint:SetAllPoints()
	b.tint:Hide()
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
	b:SetScript("OnClick", function(self)
		if not self.id then return end
		-- A real-bar macro with "/cast !Auto Shot" only turns Auto Shot on.
		UI:DoAction((self.bang and self.id == "autoshot") and "autoshot!" or self.id)
	end)
	b:SetScript("OnEnter", function(self)
		if not GameTooltip or not self.id then return end
		local id = self.id
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(abilityName(id))
		local a = ns.Data.abilities[id]
		local tip = (id == "autoshot" and "Turns Auto Shot on (it toggles, like the spell). Your melee attack turns it off.")
			or (id == "attack" and "Turns your melee auto attack on or off, like the game's Attack. Starting Auto Shot turns it off.")
			or (a and a.tip)
		local mi = tonumber(id:match("^m(%d+)$"))
		if mi and ns.db.macros[mi] then tip = ns.db.macros[mi].body end
		if tip then GameTooltip:AddLine(tip, 1, 1, 1, true) end
		local k = keyLabel(id)
		if k ~= "" then GameTooltip:AddLine("Key: " .. k, 0.7, 0.7, 0.7) end
		if self.hint then GameTooltip:AddLine(self.hint, 0.6, 0.6, 0.6, true) end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	return b
end

-- Put action `id` (or nothing) on slot button b.
function UI:SetSlotAction(b, id)
	b.id = id
	if id then
		b.icon:SetTexture(UI.ActionIcon(id))
		b.icon:Show()
		b.bind:SetText(keyLabel(id))
	else
		b.icon:Hide()
		b.bind:SetText("")
		b.cd:Hide(); b.cdText:SetText(""); b.tint:Hide(); b.on:Hide()
		for _, g in ipairs(b.glow) do g:Hide() end
	end
end

-- Cooldown, mana / range tint, "on" light and coach glow for one slot.
function UI:UpdateSlot(b, adv, pulse)
	local id = b.id
	if type(id) ~= "string" then return end
	local eng, s = self.eng, self.eng.s
	if not self:ActionAvailable(id) then
		b.icon:SetDesaturated(true); b:SetAlpha(0.35)
		b.cd:Hide(); b.cdText:SetText(""); b.tint:Hide(); b.on:Hide()
		for _, g in ipairs(b.glow) do g:Hide() end
		return
	end
	b:SetAlpha(1)
	-- A macro shows the state of the first thing it casts.
	local mi = tonumber(id:match("^m(%d+)$"))
	local sid = mi and ns.Macros.FirstAction(mi) or id
	local a = ns.Data.abilities[sid]
	local left, total = 0, 1
	if sid == "raptor" then
		left, total = eng.raptorCD, s.raptorCD
	elseif a then
		left = eng:CooldownLeft(sid)
		total = a.groupCd and left <= a.groupCd and a.groupCd or (a.cd or 1)
		if a.gcd and eng.gcdLeft > left then left, total = eng.gcdLeft, s.gcd end
	end
	self:SetCooldown(b, left, total)
	if sid == "mongoose" and eng.mongooseLit <= 0 then b.icon:SetDesaturated(true) end
	-- Blue: not enough mana. Red: out of range / too close (like the game).
	local why = a and eng.running and eng:Blocker(sid, true, false)
	if why == "Not enough mana" then
		b.tint:SetColorTexture(0.1, 0.3, 1, 0.5); b.tint:Show()
	elseif why == "Out of range" or why == "Target too close" then
		b.tint:SetColorTexture(1, 0.1, 0.1, 0.45); b.tint:Show()
	else
		b.tint:Hide()
	end
	if sid == "raptor" or sid == "attack" then
		if eng.meleeOn then b.on:Show() else b.on:Hide() end
	elseif sid == "autoshot" then
		if eng.autoShotOn then b.on:Show() else b.on:Hide() end
	elseif a and a.aura and eng.auras[a.aura.key] then b.on:Show()
	elseif a and a.buff and (eng.buffs[a.buff] or 0) > 0 then b.on:Show()
	else b.on:Hide() end
	local queued = (sid == "raptor" and eng.raptorQueued) or eng.queued == sid or (self.targeting and self.targeting.id == sid)
	local hint = ns.db.coach and eng.running and (adv == sid or (not eng:Rotation() and sid ~= "autoshot" and eng:Ready(sid)
		and (sid ~= "raptor" or eng.dist <= s.meleeRange) and (sid ~= "wingclip" or not eng:MeleeSoon())) or (sid == "autoshot" and eng:Ready("autoshot")))
	for _, g in ipairs(b.glow) do
		if queued then g:Show(); g:SetAlpha(1)
		elseif hint then g:Show(); g:SetAlpha(pulse)
		else g:Hide() end
	end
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

-- The pre-move zone on the Auto Shot bar, for the bar style in use.
function UI:LayoutPreMove()
	local eng, a, b = self.eng, self.preMoveTex, self.preMoveTex2
	local key = eng and table.concat({ ns.db.swingStyle or "default", eng:PreMoveWindow(), eng.windup or 0, eng.shotSpeed or 0 }, ":")
	if key and key == self.preMoveKey then return end
	self.preMoveKey = key
	a:Hide(); b:Hide()
	a:ClearAllPoints(); b:ClearAllPoints()
	local win = eng and eng:PreMoveWindow() or 0
	if win <= 0 then return end
	local sb, style = self.shotBar, ns.db.swingStyle or "default"
	if style == "twophase" then
		-- The windup fills the whole bar: the zone is its last `win` of it.
		local w = max(2, BAR_W * min(1, win / eng.windup))
		a:SetPoint("TOPRIGHT"); a:SetPoint("BOTTOMRIGHT"); a:SetWidth(w)
		a.phase = "windup"
	elseif style == "twobands" then
		-- The bands meet in the middle: the zone is either side of it.
		local w = max(1, BAR_W / 2 * min(1, win / eng.shotSpeed))
		a:SetPoint("TOPRIGHT", sb, "TOP"); a:SetPoint("BOTTOMRIGHT", sb, "BOTTOM"); a:SetWidth(w)
		b:SetPoint("TOPLEFT", sb, "TOP"); b:SetPoint("BOTTOMLEFT", sb, "BOTTOM"); b:SetWidth(w)
		b:Show()
	else
		local w = max(2, BAR_W * min(1, win / eng.shotSpeed))
		a:SetPoint("TOPRIGHT"); a:SetPoint("BOTTOMRIGHT"); a:SetWidth(w)
	end
	a:Show()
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
	self:LayoutPreMove()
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
-- debuffs on the target (bottom left of the view)

local TARGET_AURAS = { "mark", "serpent", "immolation" } -- aura keys; the ability with the same id gives the icon
local AURA_SIZE = 26

function UI:CreateAuras()
	local row = CreateFrame("Frame", nil, self.fx)
	self.auraRow = row
	row:SetSize(3 * (AURA_SIZE + 4), AURA_SIZE + 14)
	row:SetPoint("BOTTOMLEFT", self.view, "BOTTOMLEFT", 8, 4)
	row.label = text(row, "GameFontDisableSmall")
	row.label:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, AURA_SIZE + 2)
	row.label:SetText("On the target")
	row.icons = {}
	for i, key in ipairs(TARGET_AURAS) do
		local b = CreateFrame("Frame", nil, row)
		b.key = key
		b:SetSize(AURA_SIZE, AURA_SIZE)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetAllPoints()
		local a = ns.Data.abilities[key]
		b.icon:SetTexture(a and a.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
		-- Dark sweep: the part of the debuff that has run out.
		b.sweep = tex(b, "ARTWORK", 2, 0, 0, 0, 0.6)
		b.sweep:SetPoint("TOPLEFT"); b.sweep:SetPoint("TOPRIGHT")
		b.edge = {}
		for j, e in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
			{ "TOPLEFT", "BOTTOMLEFT", "w" }, { "TOPRIGHT", "BOTTOMRIGHT", "w" } }) do
			local l = tex(b, "OVERLAY", 3, 1, 0.2, 0.2, 1)
			l:SetPoint(e[1]); l:SetPoint(e[2])
			if e[3] == "h" then l:SetHeight(1) else l:SetWidth(1) end
			b.edge[j] = l
		end
		b.time = text(b, "GameFontHighlight", 11, "OUTLINE")
		b.time:SetPoint("CENTER", 0, 0)
		b:EnableMouse(true)
		b:SetScript("OnEnter", function(self)
			local ab = ns.Data.abilities[self.key]
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(ab and ab.name or self.key)
			GameTooltip:AddLine(self.tipText or "", 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		b:Hide()
		row.icons[i] = b
	end
end

local function auraTime(left)
	if left >= 60 then return ("%dm"):format(math.ceil(left / 60)) end
	if left >= 10 then return tostring(floor(left)) end
	return ("%.1f"):format(left)
end

-- Hunter's Mark (and Serpent Sting / Immolation Trap when they're up), with
-- the time left. Mark goes red in its last 10 s (refresh it) and shows greyed
-- out when it's missing.
function UI:UpdateAuras()
	local row = self.auraRow
	if not row then return end
	local eng = self.eng
	if not eng.running then row:Hide(); return end
	row:Show()
	local s, x, n = eng.s, 0, 0
	local pulse = 0.55 + 0.45 * sin(GetTime() * 8)
	for _, b in ipairs(row.icons) do
		local key = b.key
		local au = eng.auras[key]
		local a = ns.Data.abilities[key]
		local total = (a and a.aura and a.aura.dur) or 1
		local missingMark = key == "mark" and not au and not s.markAlways
		if au or missingMark then
			n = n + 1
			b:ClearAllPoints()
			b:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", x, 0)
			x = x + AURA_SIZE + 4
			b:Show()
			local low = false
			if missingMark then
				b.icon:SetDesaturated(true)
				b.sweep:Hide()
				b.time:SetText("none")
				b.time:SetTextColor(1, 0.3, 0.3)
				low = true
				b.tipText = "Not on the target: Expose Prey can't proc, so Mongoose Bite won't light. Press Hunter's Mark (" .. keyLabel("mark") .. ")."
			elseif au.always then
				b.icon:SetDesaturated(false)
				b.sweep:Hide()
				b.time:SetText("")
				b.tipText = "Kept up for you (Settings > Drill > Hunter's Mark on the boss)."
			else
				local left = max(0, au.left)
				b.icon:SetDesaturated(false)
				b.sweep:SetHeight(max(0.01, AURA_SIZE * min(1, 1 - left / total)))
				b.sweep:SetShown(left < total)
				b.time:SetText(auraTime(left))
				low = (key == "mark" and left <= 10) or (key ~= "mark" and left <= 3)
				if low then b.time:SetTextColor(1, 0.3, 0.3) else b.time:SetTextColor(1, 1, 1) end
				b.tipText = ("%.1f s left of %d s."):format(left, total) .. (key == "mark" and " Refresh it in its last 10 s." or "")
			end
			for _, l in ipairs(b.edge) do
				if low then l:SetColorTexture(1, 0.2, 0.2, pulse) else l:SetColorTexture(0, 0, 0, 0.8) end
			end
		else
			b:Hide()
		end
	end
	row.label:SetShown(n > 0)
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
	local replay = button(r, "Replay", 90, function() UI:ReplayLast() end)
	replay:SetPoint("BOTTOMRIGHT", -12, 10)
	-- Your worst weaves, to watch in the replay.
	r.watch = {}
	for i = 1, 3 do
		local b = button(r, "", 150, nil)
		b:SetSize(150, 18)
		b:SetPoint("BOTTOMRIGHT", replay, "TOPRIGHT", 0, 4 + (i - 1) * 21)
		b:SetScript("OnEnter", function(self)
			if not self.info then return end
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:SetText("Watch this weave")
			GameTooltip:AddLine(self.info, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		b:Hide()
		r.watch[i] = b
	end
	r.watchHead = text(r, "GameFontNormalSmall")
	r.watchHead:SetPoint("BOTTOMRIGHT", replay, "TOPRIGHT", 0, 70)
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
	self.challengeName = self.challenge and self.challenge.name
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
	local okSim, simLine = pcall(ns.Sim.ResultLine, self.eng.rec)
	if okSim and simLine then lines[#lines + 1] = simLine end
	r.body:SetText(table.concat(lines, "\n"))
	r.tip:SetText(tipFor(sm, self.eng:Spot()) .. "\n|cff999999" .. keyLabel("start") .. " to go again|r")
	r:Show()
	-- The ghost finishes where you did.
	local g = self.ghostEng
	if g and g.running then
		pcall(g.BotAdvance, g, self.eng.t, 100000)
		if g.running then g:Finish() end
	end
	self.lastRec, self.lastGhost = self.eng.rec, (self.simGhost and self.simGhost.rec) or (g and g.rec)
	self.lastLabel = self:ReplayLabel(self.eng.s, sm)
	if not ns.Tutorial.active then
		ns.Extras.Record(sm, self.eng.s.mode, self.eng.s.duration, self.eng.s.encounter)
		self:SaveReplay(self.eng.rec, sm, isBest)
	end
	self:ShowWorstWeaves(self.eng.rec)
end

-- "Weaving 60s Boss · 92 A" for the replay's info line and the replay list.
function UI:ReplayLabel(s, sm)
	local dur = (s.duration or 0) > 0 and (s.duration .. "s") or "Free"
	local mode = s.mode == "rotation" and ((s.rotationStyle == "normal" and "Normal" or "Max") .. " weave") or "Weaving"
	return ("%s %s %s · %s %s"):format(mode, dur, ENC_LABEL[s.encounter] or s.encounter or "", sm and sm.score or "?", sm and sm.grade or "")
end

-- Keep this run (and your best per mode) for replays after a /reload.
function UI:SaveReplay(rec, sm, isBest)
	local ok, packed = pcall(ns.Playback.Pack, rec, {
		date = date and date("%Y-%m-%d %H:%M") or "", label = self:ReplayLabel(rec.s, sm),
		mode = rec.s.mode, score = sm.score, grade = sm.grade, challenge = self.challengeName,
	})
	if not ok then return end
	local R = ns.db.replays
	R.last = packed
	self.lastSaved = packed
	if not self.challengeName then
		local b = R.best[rec.s.mode]
		if not b or not b.meta or (b.meta.score or 0) < sm.score then R.best[rec.s.mode] = packed end
	end
end

-- The three weaves that wasted the most, as buttons that open the replay there.
function UI:ShowWorstWeaves(rec)
	local r = self.results
	local list = {}
	local tol = rec.s and rec.s.weaveTolerance or 0.15
	for _, e in ipairs(rec.events or {}) do
		if e[2] == "weave" and ((e[3] or 0) > tol or (e[5] and e[5].kind ~= "weave")) then list[#list + 1] = e end
	end
	table.sort(list, function(a, b) return (a[3] or 0) > (b[3] or 0) end)
	for i = 1, 3 do
		local b, e = r.watch[i], list[i]
		if e then
			local at = e[4] or (e[1] - 2)
			local p = e[5] or {}
			b:SetText(("%d:%02d  %s"):format(floor(at / 60), floor(at % 60),
				p.kind == "skip" and "skipped" or ("%.2fs wasted"):format(e[3] or 0)))
			b.info = p.kind == "skip" and "No swing between two Auto Shots." or ns.Narrate.PartsText(p)
			b:SetScript("OnClick", function() UI:ReplayLast(at - 1) end)
			b:Show()
		else
			b:Hide()
		end
	end
	r.watchHead:SetText(list[1] and "Your worst weaves:" or "")
end

-- Replay the drill you just finished (from `seek` seconds).
function UI:ReplayLast(seek)
	if not self.lastRec then ns.Replay.Open(); return end
	ns.Player.StartReplay(self.lastRec, self.lastGhost, { seek = seek, label = self.lastLabel })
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
		if (ab.cast or 0) <= 0 then ns.Recent.Press(a, eng.t) end -- casts show when they start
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
	elseif ev == "queue" then
		ns.Recent.Press("raptor", eng.t)
	elseif ev == "cast" then
		self.lastCast = a
		ns.Recent.Press(a, eng.t)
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
		if a == "Interrupted" and self.lastCast then ns.Recent.Interrupted(self.lastCast) end
		if a == "Interrupted" and self.castBar:IsShown() then
			self.castBar:SetStatusBarColor(1, 0.2, 0.2)
			self.castBar.right:SetText("Interrupted")
			self.castBar.flash = 0.6
		end
		self.err:SetText(a)
		self.err.t = 0
	elseif ev == "finish" then
		for k in pairs(eng.input) do eng.input[k] = false end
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
	elseif action == "camera" then
		self:SetView()
	elseif action == "sideswap" then
		self:SetSideIn()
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
		elseif ns.Player.active then ns.Player.Exit()
		else f:Hide() end
		return
	end

	local full = KB.KeyString(key)
	local action = self.keymap[full]
	if not action and full ~= key then
		local a = self.keymap[key]
		if a and KB.HELD[a] then action = a end
	end
	-- Playing back: Start plays / pauses, Restart goes back to the start, End stops.
	if ns.Player.active then
		local P = ns.Player
		if action == "start" then P.TogglePlay()
		elseif action == "restart" then P.Restart()
		elseif action == "enddrill" then P.Exit()
		elseif action == "camera" or action == "sideswap" then self:DoAction(action)
		else setProp(f, true); return end
		setProp(f, false)
		return
	end
	local live = eng.running and not eng.paused
	local always = action == "start" or action == "restart" or action == "camera" or action == "sideswap" or (action == "enddrill" and eng.running)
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
	if ns.Player.active then
		if action == "start" then ns.Player.TogglePlay() elseif action == "camera" then self:SetView() end
		return
	end
	if action and not KB.HELD[action] then
		if action == "start" or action == "restart" or action == "camera" or (action == "enddrill" and self.eng.running)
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
	if ns.Player.active then ns.Player.Exit(); return end
	local eng = self.eng
	if not eng or not eng.running or self:PanelOpen() then return end
	ns.Tutorial.Stop()
	if self.targeting then self:CancelTargeting() end
	for k in pairs(eng.input) do eng.input[k] = false end
	eng:SetPaused(false)
	eng:Finish()
	self:RefreshButtons()
end

-- Throw the current drill away (nothing is recorded) and start the same one again.
function UI:RestartDrill()
	if InCombatLockdown() then ns.msg("can't start in combat."); return end
	if self:PanelOpen() then return end
	if ns.Player.active then ns.Player.Restart(); return end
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
	if ns.Player.active then ns.Player.TogglePlay(); return end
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
	if ns.Player.active then ns.Player.Exit(true); self:NewEngine() end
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
	self.modeBtn:SetText(MODE_LABEL[s.mode])
	self.encBtn:SetText(ENC_LABEL[s.encounter] or s.encounter)
	self.coachBtn:SetText("Coach: " .. (ns.db.coach and "On" or "|cff999999Off|r"))
	local rot = s.mode == "rotation"
	ns.Bars.Refresh()
	self:RefreshSide()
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
	-- Playing back: the playback controls stand where these buttons are.
	local playing = ns.Player.active ~= nil
	for _, b in ipairs(self.rowButtons or {}) do b:SetShown(not playing) end
	self.help:SetShown(not playing)
	ns.Player.RefreshControls()
end

function UI:OnShow()
	if InCombatLockdown() then self.frame:EnableKeyboard(false) else self.frame:EnableKeyboard(true) end
	-- Your WoW keybinds, then a fresh engine with your gear and mana as they are now.
	if not self.eng.running then
		if ns.db.autoKeys ~= false and not InCombatLockdown() then ns.Keybinds.FindGameKeys(false) end
		self:NewEngine()
	end
	ns.Bars.ScanReal()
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
	ns.Bars.HideReal()
	if self.eng then
		for k in pairs(self.eng.input) do self.eng.input[k] = false end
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
		ns.Player.SetPlaying(false)
		for k in pairs(self.eng.input) do self.eng.input[k] = false end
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
	local sx, sy = self.playerBowX or (VIEW_W / 2 - 150), self.playerBowY or 105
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
				local zz = toCam(DUMMY_X, self.boomPoint)
				if zz > Z_MIN then bx, by = projectW(DUMMY_X, self.boomPoint, 0.3) end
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
	stand = 0, walk = 4, run = 5, backpedal = 13, strafeLeft = 11, strafeRight = 12,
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
	if eng.strafe then
		-- Strafing: sidestep while still facing the target.
		local left = (eng.strafe < 0) == (s.sideIn ~= "right")
		anim = left and ANIM.strafeLeft or ANIM.strafeRight
	elseif eng.dir < 0 then anim = ANIM.run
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
	local facing = (math.pi * (1 - eng.face) + math.rad(CAM.angle or 0)) % (2 * math.pi)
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

-- Where the ghost is now (it plays alongside the drill).
function UI:GhostDist()
	if self.simGhost then return self.simGhost.dist end
	local g = self.ghostEng
	return g and g.dist
end

-- A second model on the lane (the ghost in a replay), at `dist` yards, a little
-- to your right. Returns false when it's behind the camera.
function UI:PlaceExtraModel(m, dist, face)
	local x = PLAYER_X + 0.9
	if toCam(x, dist) < 1 then return false end
	local px, gy, sc = projectW(x, dist, 0)
	local k = sc / 100
	m:ClearAllPoints()
	m:SetSize(max(20, floor(190 * k + 0.5)), max(24, floor(240 * k + 0.5)))
	m:SetPoint("BOTTOM", self.view, "BOTTOMLEFT", px, gy - 43 * k)
	local facing = (math.pi * (1 - (face or 0)) + math.rad(CAM.angle or 0)) % (2 * math.pi)
	if facing ~= m.facing and m.SetFacing then
		m.facing = facing
		m:SetFacing(facing)
	end
	return true
end

------------------------------------------------------------------------
-- per-frame update

function UI:OnUpdate(dt)
	self.lastDt = dt
	local playback = ns.Player.active
	if playback then
		ns.Player.Update(dt) -- moves the playback (self.eng is its stand-in engine)
	else
		self.eng:Step(dt)
		self:StepGhost()
	end
	local eng = self.eng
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
		local cue = (ns.db.coach or playback) and eng:GetCue()
		if not playback or ns.Player.IsPlaying() then ns.Extras.Cue(cue) end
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
		if ns.db.coach or playback then
			local adv = eng:Advice()
			if adv then
				sub[#sub + 1] = ("|cffffd100Next: %s (%s)|r"):format(abilityName(adv), keyLabel(adv))
			elseif not eng:Rotation() then
				if eng:Ready("kick") then sub[#sub + 1] = "|cffffd100Strider Kick (" .. keyLabel("kick") .. ")|r" end
				if eng:Ready("mongoose") then sub[#sub + 1] = "|cffffd100Mongoose Bite (" .. keyLabel("mongoose") .. ")|r" end
			end
		end
		-- Training against a WoWSims run: what it pressed at this point of the fight.
		local sg = not playback and self.simGhost
		local sa = sg and sg:Advice()
		if sa then sub[#sub + 1] = ("|cff88ccffSim: %s|r"):format(abilityName(sa)) end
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
		cb.label:SetText(abilityName(c.id))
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
	self:LayoutPreMove() -- follows haste, latency and the bar style
	local p = 1 - eng.rr / eng.shotSpeed
	local winding = eng.rr <= eng.windup
	local r, g, b = 0.25, 0.55, 1.0
	if eng.running and eng.blocked then r, g, b = 1, 0.2, 0.2 end
	if style == "twophase" then
		-- Reload: a white bar drains (you may move). Windup: the fill grows (stand still).
		self.windupTex:Hide(); self.autoLine:Hide(); self.autoLine2:Hide(); self.bandL:Hide(); self.bandR:Hide()
		self.preMoveTex:SetShown(winding and eng:PreMoveWindow() > 0)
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
		local win = eng:PreMoveWindow()
		local txt
		if winding and win > 0 and eng.rr <= win and eng.autoShotOn then
			txt = "|cff50ff60move now (pre-move)|r"
		elseif winding then
			txt = "winding up: stand still"
		else
			txt = ("%.1fs"):format(eng.rr)
		end
		sb.right:SetText(ns.db.swingText == false and "" or txt)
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
	self:UpdateAuras()
	ns.Recent.Update(eng, dt)

	-- Position bar.
	local pb = self.posBar
	local span = pb.span or 20
	pb.you:ClearAllPoints()
	pb.you:SetPoint("CENTER", pb, "LEFT", BAR_W * min(eng.dist, span) / span, 0)
	local gd
	if playback then
		local other = ns.Player.Other()
		gd = other and other.dist
	else
		gd = ns.db.ghostMarker and eng.running and self:GhostDist()
	end
	if gd then
		pb.ghost:ClearAllPoints()
		pb.ghost:SetPoint("CENTER", pb, "LEFT", BAR_W * min(gd, span) / span, 0)
		pb.ghost:Show()
		pb.label:SetText(playback and ns.Player.PosLabel() or (self.simGhost and "|cffffffffyou|r |cffaaaaaasim|r" or "|cffffffffyou|r |cffaaaaaaghost|r"))
	else
		pb.ghost:Hide()
		pb.label:SetText(playback and ns.Player.PosLabel() or "|cffffffffyou|r")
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
	local adv = (ns.db.coach or playback) and eng:Advice()
	for _, b in ipairs(ns.Bars.AllSlots()) do self:UpdateSlot(b, adv, pulse) end

	-- Live wasted time: only in the end report unless asked for (Settings > Display).
	if not eng.running or playback then self.stats:SetText(""); return end
	if not ns.db.liveWaste then
		self.stats:SetText(s.duration == 0 and self:FreeLine() or "")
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
		local h = (b.GetHeight and b:GetHeight()) or b.size or ICON
		if type(h) ~= "number" or h <= 0 then h = b.size or ICON end
		b.cd:SetHeight(max(1, h * min(1, left / max(total, 0.01))))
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
