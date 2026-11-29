-- WeaveTrainer: action bars.
--  * On your real action bars: while the trainer is open, each of your real
--    action buttons that holds a trainer spell, consumable or macro gets an
--    overlay showing the drill's state (cooldown, not enough mana, out of
--    range, coach glow). Clicking it does the drill action, not the real one.
--  * Extra bars in the trainer window: up to 4 bars of 6 slots. Drag actions
--    and macros onto them from the Action bars panel, drag them between slots
--    or off a bar to clear; drag a bar by its handle to move it; show or hide
--    each bar.

local ADDON, ns = ...

local Bars = {}
ns.Bars = Bars

local NUM_BARS, SLOTS = 4, 6
local ICON, GAP = 34, 4

-- Default extra bars (macros are stored by name: "macro:<name>").
local DEFAULT_BARS = {
	{ shown = true, slots = { "macro:Melee", "macro:Shoot", "kick", "mongoose", "wingclip", "mark" } },
	{ shown = true, slots = { "serpent", "arcane", "multi", "aimed", "rapidfire", "immolation" } },
	{ shown = true, slots = { "manapot", "rune", "frenzy", "sapper", "ezthro", "dynamite" } },
	{ shown = false, slots = { "attack", "raptor", "autoshot", "grenade", "healpot" } },
}

-- Everything you can put on a bar (the panel's palette), macros added after.
local PALETTE = { "attack", "raptor", "autoshot", "kick", "mongoose", "wingclip", "mark", "immolation",
	"serpent", "arcane", "multi", "aimed", "rapidfire", "manapot", "rune", "frenzy", "healpot",
	"sapper", "ezthro", "dynamite", "grenade" }

------------------------------------------------------------------------
-- saved layout

local function copyDefaults()
	local out = {}
	for i, d in ipairs(DEFAULT_BARS) do
		local slots = {}
		for k, v in ipairs(d.slots) do slots[k] = v end
		out[i] = { shown = d.shown, slots = slots }
	end
	return out
end

function Bars.DB()
	local db = ns.db
	if type(db.bars) ~= "table" or #db.bars < NUM_BARS then
		local fresh = copyDefaults()
		if type(db.bars) == "table" then
			for i, b in ipairs(db.bars) do fresh[i] = b end
		end
		db.bars = fresh
	end
	for _, b in ipairs(db.bars) do b.slots = b.slots or {} end
	return db.bars
end

-- Stored slot value -> action id ("m<i>" for a macro, found by name).
local function resolve(v)
	if not v then return nil end
	local name = v:match("^macro:(.*)$")
	if name then
		for i, m in ipairs(ns.db.macros or {}) do
			if m.name == name then return "m" .. i end
		end
		return nil
	end
	return v
end

-- Action id -> stored slot value.
local function store(id)
	local i = id and tonumber(id:match("^m(%d+)$"))
	if i then
		local m = ns.db.macros[i]
		return m and ("macro:" .. m.name) or nil
	end
	return id
end

------------------------------------------------------------------------
-- extra bars

Bars.extra = {}  -- bar frames
Bars.slots = {}  -- every extra slot button

local function savePos(bar)
	local f = ns.UI.frame
	local l, t = bar:GetLeft(), bar:GetTop()
	local fl, ft = f:GetLeft(), f:GetTop()
	if not (l and t and fl and ft) then return end
	local d = Bars.DB()[bar.index]
	d.x, d.y = l - fl, t - ft
	bar:ClearAllPoints()
	bar:SetPoint("TOPLEFT", f, "TOPLEFT", d.x, d.y)
end

function Bars.Place(bar)
	local UI, d = ns.UI, Bars.DB()[bar.index]
	bar:ClearAllPoints()
	if d.x and d.y then
		bar:SetPoint("TOPLEFT", UI.frame, "TOPLEFT", d.x, d.y)
	else
		-- Where the old ability grid was: right of the swing bars, one under another.
		bar:SetPoint("TOPLEFT", UI.shotBar, "TOPRIGHT", 16 - 10, -(bar.index - 1) * (ICON + 6))
	end
end

function Bars.CreateExtra(UI, f)
	Bars.DB()
	for i = 1, NUM_BARS do
		local bar = CreateFrame("Frame", nil, f)
		bar.index = i
		bar:SetSize(10 + SLOTS * (ICON + GAP), ICON)
		bar:SetMovable(true)
		if bar.SetClampedToScreen then bar:SetClampedToScreen(true) end
		-- Handle: drag to move (when the bars are unlocked).
		local h = CreateFrame("Button", nil, bar)
		h:SetSize(8, ICON)
		h:SetPoint("LEFT")
		h.tex = UI.tex(h, "ARTWORK", 0, 0.8, 0.7, 0.3, 0.6)
		h.tex:SetAllPoints()
		h:RegisterForDrag("LeftButton")
		h:SetScript("OnDragStart", function() if not ns.db.barsLocked then bar:StartMoving() end end)
		h:SetScript("OnDragStop", function() bar:StopMovingOrSizing(); savePos(bar) end)
		h:SetScript("OnEnter", function(self)
			if not GameTooltip then return end
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:SetText("Extra bar " .. i)
			GameTooltip:AddLine("Drag to move. Bars panel: show/hide, lock, reset.", 1, 1, 1, true)
			GameTooltip:Show()
		end)
		h:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		bar.handle = h
		bar.slots = {}
		for k = 1, SLOTS do
			local b = UI:CreateSlot(bar, ICON)
			b:SetPoint("LEFT", bar, "LEFT", 10 + (k - 1) * (ICON + GAP), 0)
			b.bar, b.slot = i, k
			b.hint = "Drag to move it, or off the bar to clear it."
			b:RegisterForDrag("LeftButton")
			b:SetScript("OnDragStart", function(self)
				if self.id and (not ns.db.barsLocked or IsShiftKeyDown()) then
					Bars.BeginDrag(self.id, self)
				end
			end)
			b:SetScript("OnDragStop", function() Bars.EndDrag() end)
			b:SetScript("OnReceiveDrag", function() Bars.EndDrag() end)
			bar.slots[k] = b
			Bars.slots[#Bars.slots + 1] = b
		end
		Bars.extra[i] = bar
		Bars.Place(bar)
	end
	Bars.Refresh()
end

-- Fill the extra bars from the saved layout; show / hide them.
function Bars.Refresh()
	local UI = ns.UI
	if not UI.frame then return end
	local db = Bars.DB()
	for i, bar in ipairs(Bars.extra) do
		local d = db[i]
		if d.shown then bar:Show() else bar:Hide() end
		if ns.db.barsLocked then bar.handle.tex:SetAlpha(0.15) else bar.handle.tex:SetAlpha(0.6) end
		for k, b in ipairs(bar.slots) do
			UI:SetSlotAction(b, resolve(d.slots[k]))
		end
	end
	Bars.ScanReal()
	if Bars.panel and Bars.panel:IsShown() then Bars.RefreshPanel() end
end

-- Every slot the per-frame update draws: shown extra slots and real-bar overlays.
function Bars.AllSlots()
	local list = {}
	for _, b in ipairs(Bars.slots) do
		if type(b.id) == "string" and Bars.extra[b.bar]:IsShown() then list[#list + 1] = b end
	end
	for _, ov in ipairs(Bars.overlays) do
		if type(ov.id) == "string" and ov:IsShown() then list[#list + 1] = ov end
	end
	return list
end

------------------------------------------------------------------------
-- drag and drop (our own: these aren't real spells, so WoW's cursor can't hold them)

local cursor
local function cursorIcon()
	if cursor then return cursor end
	cursor = CreateFrame("Frame", nil, UIParent)
	cursor:SetSize(30, 30)
	cursor:SetFrameStrata("TOOLTIP")
	cursor.icon = cursor:CreateTexture(nil, "OVERLAY")
	cursor.icon:SetAllPoints()
	cursor:Hide()
	cursor:SetScript("OnUpdate", function(self)
		local x, y = GetCursorPosition()
		local sc = UIParent:GetEffectiveScale()
		self:ClearAllPoints()
		self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / sc, y / sc)
	end)
	return cursor
end

-- Start dragging action `id` (from slot button `from`, or from the palette).
function Bars.BeginDrag(id, from)
	Bars.drag = { id = id, from = from }
	local c = cursorIcon()
	c.icon:SetTexture(ns.UI.ActionIcon(id))
	c:Show()
end

local function slotUnderMouse()
	for _, b in ipairs(Bars.slots) do
		if Bars.extra[b.bar]:IsShown() and b:IsMouseOver() then return b end
	end
end

-- Drop: on a slot (swap with where it came from), or off the bars (clear the source slot).
function Bars.EndDrag(target)
	local drag = Bars.drag
	if not drag then return end
	Bars.drag = nil
	if cursor then cursor:Hide() end
	target = target or slotUnderMouse()
	local db = Bars.DB()
	local from = drag.from
	if target then
		if from and from.bar then
			db[from.bar].slots[from.slot] = db[target.bar].slots[target.slot]
		end
		db[target.bar].slots[target.slot] = store(drag.id)
	elseif from and from.bar then
		db[from.bar].slots[from.slot] = nil
	end
	Bars.Refresh()
end

------------------------------------------------------------------------
-- your real action bars

Bars.overlays = {}

-- Action button names: the default bars and the common bar addons.
local function realButtons()
	local list = {}
	local function add(fmt, n)
		for i = 1, n do
			local b = _G[fmt:format(i)]
			if b then list[#list + 1] = b end
		end
	end
	add("ActionButton%d", 12)
	add("MultiBarBottomLeftButton%d", 12)
	add("MultiBarBottomRightButton%d", 12)
	add("MultiBarRightButton%d", 12)
	add("MultiBarLeftButton%d", 12)
	add("BT4Button%d", 120)            -- Bartender4
	add("DominosActionButton%d", 120)  -- Dominos
	for bar = 1, 10 do add("ElvUI_Bar" .. bar .. "Button%d", 12) end -- ElvUI
	return list
end

local function slotOf(btn)
	local slot = btn.action
	if type(slot) ~= "number" and btn.GetAttribute then
		local ok, v = pcall(btn.GetAttribute, btn, "action")
		if ok then slot = tonumber(v) end
	end
	if type(slot) ~= "number" and btn.CalculateAction then
		local ok, v = pcall(btn.CalculateAction, btn)
		if ok then slot = v end
	end
	return type(slot) == "number" and slot or nil
end

Bars.RealButtons, Bars.SlotOf = realButtons, slotOf

-- Find your real buttons that hold trainer actions and lay overlays on them.
-- Only while the trainer window is open and the option is on.
function Bars.ScanReal()
	local UI = ns.UI
	local want = ns.db.realBars ~= false and UI.frame and UI.frame:IsShown()
		and not (InCombatLockdown and InCombatLockdown())
	local used = 0
	if want then
		for _, btn in ipairs(realButtons()) do
			local visible = btn.IsVisible and btn:IsVisible()
			local action, bang
			if visible then action, bang = ns.Keybinds.ActionForSlot(slotOf(btn)) end
			if action then
				used = used + 1
				local ov = Bars.overlays[used]
				if not ov then
					ov = UI:CreateSlot(UIParent, ICON)
					ov.hint = "Your real button, showing the drill. Clicking it does the drill action."
					ov.bg:SetColorTexture(0, 0, 0, 0)
					Bars.overlays[used] = ov
				end
				ov:SetParent(btn)
				ov:ClearAllPoints()
				ov:SetAllPoints(btn)
				ov:SetFrameLevel((btn.GetFrameLevel and btn:GetFrameLevel() or 1) + 5)
				ov.size = (btn.GetHeight and btn:GetHeight()) or ICON
				UI:SetSlotAction(ov, action)
				ov.bang = bang
				ov:Show()
			end
		end
	end
	for i = used + 1, #Bars.overlays do
		local ov = Bars.overlays[i]
		ov:Hide()
		ov.id, ov.bang = nil, nil
	end
	Bars.realCount = used
end

function Bars.HideReal()
	for _, ov in ipairs(Bars.overlays) do ov:Hide(); ov.id = nil end
end

-- Rescan when your bars change (only matters while the window is open).
local ev = CreateFrame("Frame")
for _, e in ipairs({ "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
	"UPDATE_MACROS", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
	pcall(ev.RegisterEvent, ev, e)
end
local pending = false
ev:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_DISABLED" then Bars.HideReal(); return end
	if not (ns.UI and ns.UI.frame and ns.UI.frame:IsShown()) or pending then return end
	pending = true
	local function run() pending = false; Bars.ScanReal() end
	if C_Timer and C_Timer.After then C_Timer.After(0.2, run) else run() end
end)

------------------------------------------------------------------------
-- the Action bars panel

local PAL_ICON = 30

function Bars.Open()
	local UI = ns.UI
	if not Bars.panel then Bars.CreatePanel(UI) end
	ns.Overlay.HideAll(Bars)
	if UI.eng.running then UI.eng:SetPaused(true) end
	Bars.panel:Show()
	Bars.RefreshPanel()
	UI:RefreshButtons()
end

function Bars.Close()
	if Bars.panel then Bars.panel:Hide() end
	Bars.CancelDrag()
end

-- Drop nothing, change nothing.
function Bars.CancelDrag()
	Bars.drag = nil
	if cursor then cursor:Hide() end
end

function Bars.CreatePanel(UI)
	local p = ns.Overlay.New(Bars, "Action bars")
	-- Toggles.
	local function toggle(label, x, y, w, get, set)
		local b = UI.button(p, "", w, function() set(not get()); Bars.Refresh() end)
		b:SetSize(w, 18)
		b:SetPoint("TOPLEFT", x, y)
		b.label, b.get = label, get
		return b
	end
	p.toggles = {
		toggle("On my real bars", 16, -36, 170, function() return ns.db.realBars ~= false end,
			function(v) ns.db.realBars = v end),
		toggle("Lock bars", 192, -36, 120, function() return ns.db.barsLocked end,
			function(v) ns.db.barsLocked = v end),
	}
	for i = 1, NUM_BARS do
		p.toggles[#p.toggles + 1] = toggle("Bar " .. i, 16 + (i - 1) * 104, -58, 100,
			function() return Bars.DB()[i].shown end, function(v) Bars.DB()[i].shown = v end)
	end
	local reset = UI.button(p, "Reset bars", 90, function()
		ns.db.bars = copyDefaults()
		for _, bar in ipairs(Bars.extra) do Bars.Place(bar) end
		Bars.Refresh()
	end)
	reset:SetSize(90, 18)
	reset:SetPoint("TOPLEFT", 318, -36)
	-- Palette: every action and macro, drag onto a bar.
	p.pal = {}
	p.note = UI.text(p, "GameFontDisableSmall")
	p.note:SetPoint("BOTTOMLEFT", 16, 8)
	p.note:SetWidth(540)
	p.note:SetJustifyH("LEFT")
	p:Hide()
end

function Bars.RefreshPanel()
	local p, UI = Bars.panel, ns.UI
	if not p then return end
	for _, b in ipairs(p.toggles) do
		local on = b.get()
		b:SetText(b.label .. ": " .. (on and "|cff40ff40On|r" or "Off"))
	end
	local ids = {}
	for _, id in ipairs(PALETTE) do ids[#ids + 1] = id end
	for i in ipairs(ns.db.macros or {}) do ids[#ids + 1] = "m" .. i end
	local perRow = 14
	for i, id in ipairs(ids) do
		local b = p.pal[i]
		if not b then
			b = UI:CreateSlot(p, PAL_ICON)
			b:SetPoint("TOPLEFT", 16 + ((i - 1) % perRow) * (PAL_ICON + 8), -86 - math.floor((i - 1) / perRow) * (PAL_ICON + 8))
			b.hint = "Drag it onto an extra bar."
			b:RegisterForDrag("LeftButton")
			b:SetScript("OnDragStart", function(self) if self.id then Bars.BeginDrag(self.id) end end)
			b:SetScript("OnDragStop", function() Bars.EndDrag() end)
			b:SetScript("OnClick", nil) -- the palette doesn't cast
			p.pal[i] = b
		end
		UI:SetSlotAction(b, id)
		b:Show()
	end
	for i = #ids + 1, #p.pal do p.pal[i]:Hide() end
	local real = Bars.realCount or 0
	p.note:SetText(("Drag an icon onto an extra bar (when locked, hold Shift). Drag slots between bars, or off to clear. Drag a bar's handle to move it. "
		.. "Macros you make in Macros show up here.  |cffffd100On your real bars:|r %d button%s show the drill.")
		:format(real, real == 1 and "" or "s"))
end
