-- WeaveTrainer: keybindings. Every action has two slots, set from an
-- in-game panel. Modifier combos (SHIFT-1, CTRL-Q...) and the mouse wheel
-- work, and you can import your real WoW movement / action bar keys.

local ADDON, ns = ...

local KB = {}
ns.Keybinds = KB

-- The list of bindable actions. Adding one here adds it everywhere.
ns.ACTIONS = {
	{ id = "fwd",        label = "Move forward (in)",   default = { "W", "UP" } },
	{ id = "back",       label = "Move backward (out)", default = { "S", "DOWN" } },
	{ id = "turnleft",   label = "Turn left (sideways)", default = { "A", "LEFT" } },
	{ id = "turnright",  label = "Turn right (sideways)", default = { "D", "RIGHT" } },
	{ id = "strafeleft", label = "Strafe left (sideways)", default = {} },
	{ id = "straferight", label = "Strafe right (sideways)", default = {} },
	{ id = "sideswap",   label = "Swap sideways: left in / out", default = {} },
	{ id = "start",      label = "Start / pause drill", default = { "SPACE" } },
	{ id = "enddrill",   label = "End drill (report now)", default = {} },
	{ id = "restart",    label = "Restart drill",       default = { "BACKSPACE" } },
	{ id = "camera",     label = "Change camera view",  default = { "V" } },
	{ id = "raptor",     label = "Raptor Strike",       default = {} }, -- the default macros use 1 / 2
	{ id = "autoshot",   label = "Auto Shot",           default = {} },
	{ id = "attack",     label = "Attack (auto melee on/off)", default = {} },
	{ id = "kick",       label = "Strider Kick",        default = { "3" } },
	{ id = "mongoose",   label = "Mongoose Bite",       default = { "4" } },
	{ id = "wingclip",   label = "Wing Clip",           default = { "F" } },
	{ id = "immolation", label = "Immolation Trap",     default = { "Q" } },
	{ id = "serpent",    label = "Serpent Sting",       default = { "5" } },
	{ id = "arcane",     label = "Arcane Shot",         default = { "6" } },
	{ id = "multi",      label = "Multi-Shot",          default = { "7" } },
	{ id = "aimed",      label = "Aimed Shot",          default = { "8" } },
	{ id = "rapidfire",  label = "Rapid Fire",          default = { "9" } },
	{ id = "mark",       label = "Hunter's Mark",       default = { "0" } },
	{ id = "manapot",    label = "Major Mana Potion",   default = { "SHIFT-1" } },
	{ id = "rune",       label = "Demonic Rune",        default = { "SHIFT-2" } },
	{ id = "sapper",     label = "Goblin Sapper Charge", default = { "SHIFT-3" } },
	{ id = "ezthro",     label = "Ez-Thro Dynamite II", default = { "SHIFT-4" } },
	{ id = "dynamite",   label = "Dense Dynamite",      default = {} },
	{ id = "grenade",    label = "Thorium Grenade",     default = { "SHIFT-5" } },
	{ id = "frenzy",     label = "Major Frenzy Potion", default = { "SHIFT-6" } },
	{ id = "healpot",    label = "Major Healing Potion", default = {} },
}

KB.PER_PAGE = 8

-- Actions that are held down rather than pressed.
KB.HELD = { fwd = true, back = true, turnleft = true, turnright = true, strafeleft = true, straferight = true }

-- English names used if the spell can't be looked up by id.
local SPELLS = {
	raptor = { ids = { 2973, 14260, 14261, 14262, 14263, 14264, 14265, 14266 }, names = { "Raptor Strike" } },
	kick   = { ids = { 1317257 }, names = { "Strider Kick" } },
	autoshot = { ids = { 75 }, names = { "Auto Shot" } },
	attack = { ids = { 6603 }, names = { "Attack" } },
	mongoose = { ids = { 1495, 14269, 14270, 14271 }, names = { "Mongoose Bite" } },
	wingclip = { ids = { 2974, 14267, 14268 }, names = { "Wing Clip" } },
	immolation = { ids = { 13795, 14302, 14303, 14304, 14305 }, names = { "Immolation Trap" } },
	serpent = { ids = { 1978, 13549, 13550, 13551, 13552, 13553, 13554, 13555, 25295 }, names = { "Serpent Sting" } },
	arcane = { ids = { 3044, 14281, 14282, 14283, 14284, 14285, 14286, 14287 }, names = { "Arcane Shot" } },
	multi = { ids = { 2643, 14288, 14289, 14290, 25294 }, names = { "Multi-Shot" } },
	aimed = { ids = { 19434, 20900, 20901, 20902, 20903, 20904 }, names = { "Aimed Shot" } },
	rapidfire = { ids = { 3045 }, names = { "Rapid Fire" } },
	mark = { ids = { 1130, 14323, 14324, 14325 }, names = { "Hunter's Mark" } },
}

local MOD_KEYS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
	LMETA = true, RMETA = true, SHIFT = true, CTRL = true, ALT = true }

function KB.IsModifier(key) return MOD_KEYS[key] or false end

-- "1" with Shift held -> "SHIFT-1" (WoW's ALT-CTRL-SHIFT- order).
function KB.KeyString(key)
	return (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
		.. (IsShiftKeyDown() and "SHIFT-" or "") .. key
end

function KB.BaseKey(k)
	return (k:gsub("^ALT%-", ""):gsub("^CTRL%-", ""):gsub("^SHIFT%-", ""))
end

function KB.Pretty(k)
	if not k then return "" end
	local short = { MOUSEWHEELUP = "Wheel Up", MOUSEWHEELDOWN = "Wheel Down", SPACE = "Space",
		BUTTON3 = "Mouse 3", BUTTON4 = "Mouse 4", BUTTON5 = "Mouse 5" }
	local base = KB.BaseKey(k)
	local mods = k:sub(1, #k - #base):gsub("ALT%-", "a-"):gsub("CTRL%-", "c-"):gsub("SHIFT%-", "s-")
	return mods .. (short[base] or base)
end

-- Built-in actions plus one per macro ("m1", "m2", ...). Macro keys live in
-- the macro itself, so deleting a macro takes its keys with it.
function KB.AllActions()
	local list = {}
	for _, a in ipairs(ns.ACTIONS) do list[#list + 1] = a end
	for i, m in ipairs(ns.db.macros or {}) do
		list[#list + 1] = { id = "m" .. i, label = "macro " .. (m.name ~= "" and m.name or i), macro = i }
	end
	return list
end

function KB.Keys(action)
	local i = type(action) == "string" and tonumber(action:match("^m(%d+)$"))
	if i then
		local m = ns.db.macros and ns.db.macros[i]
		if not m then return {} end
		m.keys = m.keys or {}
		return m.keys
	end
	ns.db.keys[action] = ns.db.keys[action] or {}
	return ns.db.keys[action]
end

function KB.First(action)
	local keys = KB.Keys(action)
	return keys[1] or keys[2]
end

-- Copy the default binds into a saved-variables table, keeping any already set.
function KB.FillDefaults(keys)
	for _, a in ipairs(ns.ACTIONS) do
		if type(keys[a.id]) ~= "table" then
			keys[a.id] = { a.default[1], a.default[2] }
		end
	end
end

------------------------------------------------------------------------
-- import from the player's own WoW bindings

local function spellName(id)
	if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
	if GetSpellInfo then return (GetSpellInfo(id)) end
end

local function actionSlotBinding(slot)
	if slot >= 1 and slot <= 12 then return "ACTIONBUTTON" .. slot end
	if slot >= 25 and slot <= 36 then return "MULTIACTIONBAR3BUTTON" .. (slot - 24) end
	if slot >= 37 and slot <= 48 then return "MULTIACTIONBAR4BUTTON" .. (slot - 36) end
	if slot >= 49 and slot <= 60 then return "MULTIACTIONBAR2BUTTON" .. (slot - 48) end
	if slot >= 61 and slot <= 72 then return "MULTIACTIONBAR1BUTTON" .. (slot - 60) end
end

KB.ActionSlotBinding = actionSlotBinding

-- Spell name -> trainer action, from SPELLS (built on first use).
local byName
local function actionForSpell(spellID)
	if not byName then
		byName = {}
		for action, spec in pairs(SPELLS) do
			for _, n in ipairs(spec.names) do byName[n] = action end
			for _, id in ipairs(spec.ids) do
				local n = spellName(id)
				if n then byName[n] = action end
			end
		end
	end
	local n = spellID and spellName(spellID)
	return n and byName[n]
end

-- Which trainer action the game's action slot `slot` holds: a spell, a
-- consumable, or a macro (the trainer macro with the same name, else the spell
-- the macro casts). nil if none.
function KB.ActionForSlot(slot)
	if not slot or not GetActionInfo then return nil end
	local kind, id = GetActionInfo(slot)
	if kind == "spell" then return actionForSpell(id) end
	if kind == "item" then return KB.ITEMS[id] end
	if kind == "macro" and id then
		local name = GetMacroInfo and GetMacroInfo(id)
		if name then
			for i, m in ipairs(ns.db.macros or {}) do
				if m.name == name then return "m" .. i end
			end
		end
		local sid = GetMacroSpell and GetMacroSpell(id)
		if sid then
			local action = actionForSpell(sid)
			-- "/cast !Auto Shot" only turns it on; second value: keep the "!".
			if action == "autoshot" then
				local _, _, body = GetMacroInfo(id)
				if body and body:lower():find("!%s*auto shot") then return action, true end
			end
			return action
		end
		local _, link = GetMacroItem and GetMacroItem(id)
		local itemID = link and tonumber(link:match("item:(%d+)"))
		if itemID then return KB.ITEMS[itemID] end
	end
	return nil
end

-- Consumables / explosives on the action bars, by item id.
local ITEMS = {
	[13444] = "manapot", [13443] = "manapot", -- Major / Superior Mana Potion
	[12662] = "rune",                         -- Demonic Rune
	[10646] = "sapper",                       -- Goblin Sapper Charge
	[18641] = "dynamite",                     -- Dense Dynamite
	[18588] = "ezthro",                       -- Ez-Thro Dynamite II
	[15993] = "grenade",                      -- Thorium Grenade
	[250943] = "frenzy",                      -- Major Frenzy Potion
	[13446] = "healpot",                      -- Major Healing Potion
}

KB.ITEMS = ITEMS


------------------------------------------------------------------------
-- finding your keybinds

-- Where a key for the action button holding `slot` can be bound: the default
-- bars' commands, and the commands bar addons use for their buttons.
local function buttonCommands(btn, slot)
	local cmds = {}
	local def = slot and actionSlotBinding(slot)
	local name = btn and btn.GetName and btn:GetName()
	if def and (not name or name:match("^ActionButton") or name:match("^MultiBar")) then cmds[#cmds + 1] = def end
	if btn then
		if type(btn.commandName) == "string" then cmds[#cmds + 1] = btn.commandName end
		if type(btn.bindingAction) == "string" then cmds[#cmds + 1] = btn.bindingAction end
		if btn.GetAttribute then
			local ok, v = pcall(btn.GetAttribute, btn, "binding")
			if ok and type(v) == "string" then cmds[#cmds + 1] = v end
		end
		if name then
			cmds[#cmds + 1] = "CLICK " .. name .. ":LeftButton"
			cmds[#cmds + 1] = "CLICK " .. name .. ":Keybind"   -- Bartender4
			cmds[#cmds + 1] = "CLICK " .. name .. ":HOTKEY"    -- Dominos
			local bar, i = name:match("^ElvUI_Bar(%d+)Button(%d+)$")
			if bar then cmds[#cmds + 1] = ("ELVUIBAR%dBUTTON%d"):format(bar, i) end
		end
	end
	return cmds
end

local function keysFor(cmds)
	if not GetBindingKey then return nil end
	for _, cmd in ipairs(cmds) do
		local k1, k2 = GetBindingKey(cmd)
		if k1 then return k1, k2 end
	end
end

-- Every action button we know of: { btn, slot } (default bars by slot even if hidden).
local function allButtons()
	local list, seen = {}, {}
	local function add(btn, slot)
		if slot and not seen[(btn and btn.GetName and btn:GetName() or "") .. ":" .. slot] then
			seen[(btn and btn.GetName and btn:GetName() or "") .. ":" .. slot] = true
			list[#list + 1] = { btn = btn, slot = slot }
		end
	end
	for slot = 1, 72 do if actionSlotBinding(slot) then add(nil, slot) end end
	if ns.Bars and ns.Bars.RealButtons then
		for _, btn in ipairs(ns.Bars.RealButtons()) do add(btn, ns.Bars.SlotOf(btn)) end
	end
	return list
end

-- What the finder looks for (everything with a key in Keybinds except the
-- trainer's own controls), with the names you'd see in the game.
local CONTROLS = { start = true, enddrill = true, restart = true, camera = true, sideswap = true }
KB.CONTROLS = CONTROLS

-- Find a key for every trainer action from your WoW keybinds:
--  1. keys bound straight to the spell / item ("SPELL Arcane Shot"),
--  2. the key of the action button it sits on (default bars, Bartender4,
--     Dominos, ElvUI), including a macro there that casts it (that macro is
--     copied into the trainer and gets the key),
--  3. your movement keys.
-- Keys you set yourself in Keybinds are kept unless force is true. Returns
-- { found = { {action, key, how} }, missing = { action labels } }.
function KB.FindGameKeys(force)
	local keys, manual = ns.db.keys, ns.db.manualKeys or {}
	ns.db.manualKeys = manual
	local report = { found = {}, missing = {} }
	local got = {}   -- action -> { k1, k2, how }
	local function want(action) return force or not manual[action] end

	-- Movement: forward / back, turning and strafing.
	for action, cmd in pairs({ fwd = "MOVEFORWARD", back = "MOVEBACKWARD", turnleft = "TURNLEFT",
		turnright = "TURNRIGHT", strafeleft = "STRAFELEFT", straferight = "STRAFERIGHT" }) do
		local k1, k2 = GetBindingKey and GetBindingKey(cmd)
		if k1 and want(action) then got[action] = { k1, k2, "movement" } end
	end

	-- 1. direct spell bindings
	for action, spec in pairs(SPELLS) do
		if want(action) then
			local names = {}
			for _, id in ipairs(spec.ids) do local n = spellName(id); if n then names[n] = true end end
			for _, n in ipairs(spec.names) do names[n] = true end
			for n in pairs(names) do
				local k1, k2 = keysFor({ "SPELL " .. n })
				if k1 and not got[action] then got[action] = { k1, k2, "bound to the spell" } end
			end
		end
	end
	-- 2. action buttons (spells, items, macros)
	local macros = {}
	for _, e in ipairs(allButtons()) do
		local slot = e.slot
		local kind, id = GetActionInfo and GetActionInfo(slot)
		local action = KB.ActionForSlot(slot)
		if action then
			local k1, k2 = keysFor(buttonCommands(e.btn, slot))
			if k1 then
				if kind == "macro" and not action:match("^m%d+$") then
					-- A game macro that casts a trainer spell: copy the macro in.
					local name, _, body = GetMacroInfo(id)
					if name and body and not macros[name] then macros[name] = { body = body, keys = { k1, k2 }, casts = action } end
				elseif not got[action] and want(action) then
					got[action] = { k1, k2, "action bar" }
				end
			end
		end
	end
	-- Apply: every key found leaves whatever trainer action had it (unless you set that one yourself).
	local function steal(k, except)
		for _, a in ipairs(KB.AllActions()) do
			if a.id ~= except and not (manual[a.id] and not force) then
				local ks = KB.Keys(a.id)
				for slot = 1, 2 do if ks[slot] == k then ks[slot] = nil end end
			end
		end
	end
	local macroCasts = {}
	for action, g in pairs(got) do
		steal(g[1], action); if g[2] then steal(g[2], action) end
		local t = KB.Keys(action) -- a macro's own key list, or the action's
		t[1], t[2] = g[1], g[2]
		if force then manual[action] = nil end
		local label = action
		for _, a in ipairs(ns.ACTIONS) do if a.id == action then label = a.label end end
		local mi = tonumber(action:match("^m(%d+)$"))
		if mi then
			local m = ns.db.macros[mi]
			label = "macro " .. (m and m.name or mi)
			local first = ns.Macros.FirstAction(mi)
			if first then macroCasts[first] = true end
		end
		report.found[#report.found + 1] = { action = action, label = label, key = g[1], how = g[3] }
	end
	for a in pairs(macroCasts) do got["macro:" .. a] = true end
	for name, m in pairs(macros) do
		steal(m.keys[1]); if m.keys[2] then steal(m.keys[2]) end
		ns.Macros.Import(name, m.body, m.keys)
		report.found[#report.found + 1] = { action = "macro", label = "macro " .. name, key = m.keys[1], how = "your macro" }
		got["macro:" .. m.casts] = true
	end
	-- Not found in your WoW keybinds (and not set by you, nor in a macro of
	-- yours that was found): set these yourself. They keep any trainer key.
	for _, a in ipairs(ns.ACTIONS) do
		if not CONTROLS[a.id] and not KB.HELD[a.id] and not got[a.id] and not manual[a.id]
			and not got["macro:" .. a.id] then
			local k = KB.Keys(a.id)[1] or KB.Keys(a.id)[2]
			report.missing[#report.missing + 1] = { action = a.id, label = a.label, key = k }
		end
	end
	table.sort(report.found, function(x, y) return x.label < y.label end)
	KB.RemoveDuplicates()
	ns.UI:BuildKeymap()
	KB.report = report
	ns.db.keysFoundAt = time and time() or 0
	if KB.panel and KB.panel:IsShown() then KB.Refresh() end
	return report
end

-- One line for chat / the panel.
function KB.ReportText(r)
	r = r or KB.report
	if not r then return "" end
	local parts = {}
	for _, f in ipairs(r.found) do parts[#parts + 1] = f.label .. " " .. KB.Pretty(f.key) end
	local found = #parts > 0 and ("|cff40ff40Found:|r " .. table.concat(parts, ", ")) or "|cffff8040Found none of your keybinds.|r"
	local miss = {}
	for _, m in ipairs(r.missing) do
		-- Grey with the trainer key it keeps, orange if it has none.
		miss[#miss + 1] = m.key and ("|cffbbbbbb" .. m.label .. " " .. KB.Pretty(m.key) .. "|r") or ("|cffff8040" .. m.label .. "|r")
	end
	local missing = #miss > 0 and ("\n|cffffd100Not in your WoW keybinds (set them here):|r " .. table.concat(miss, ", "))
		or "\n|cff40ff40Found a key for every ability.|r"
	return found .. missing
end

-- The "Import" button / /weave findkeys: everything, including keys you set.
function KB.ImportGame(force)
	local r = KB.FindGameKeys(force ~= false)
	ns.msg(KB.ReportText(r):gsub("\n", "  "))
	ns.msg("Spells, consumables and macros are found on the default bars, Bartender4, Dominos, ElvUI, and keys bound straight to a spell.")
	return r
end

-- A key can only do one thing: later actions lose a key an earlier one has.
function KB.RemoveDuplicates()
	local seen = {}
	for _, a in ipairs(KB.AllActions()) do
		local keys = KB.Keys(a.id)
		for slot = 1, 2 do
			local k = keys[slot]
			if k then
				if seen[k] then keys[slot] = nil else seen[k] = true end
			end
		end
	end
end

------------------------------------------------------------------------
-- the panel

function KB.SlotText(action, slot)
	local k = KB.Keys(action)[slot]
	return k and KB.Pretty(k) or "|cff777777not bound|r"
end
local slotText = KB.SlotText

function KB.Open()
	local UI = ns.UI
	if not KB.panel then KB.Create(UI) end
	ns.Overlay.HideAll(KB)
	if UI.eng.running then UI.eng:SetPaused(true) end
	KB.Refresh()
	KB.panel:Show()
	UI:RefreshButtons()
end

function KB.Close()
	KB.capturing = nil
	if KB.panel then KB.panel:Hide() end
	ns.UI:RefreshButtons()
end

function KB.Create(UI)
	local p = CreateFrame("Frame", nil, UI.view)
	KB.panel = p
	p:SetAllPoints()
	p:SetFrameLevel(UI.view:GetFrameLevel() + 20)
	p:EnableMouse(true)
	p:EnableMouseWheel(true)
	local bg = p:CreateTexture(nil, "BACKGROUND")
	bg:SetColorTexture(0, 0, 0, 0.92)
	bg:SetAllPoints()

	local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -12)
	title:SetText("Keybinds")
	local hint = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("LEFT", title, "RIGHT", 12, 0)
	hint:SetText("Click a slot, press a key (modifiers, mouse wheel ok). Right-click clears. Macros are bound in Macros.")

	KB.rows = {}
	KB.page = 1
	for i, a in ipairs(ns.ACTIONS) do
		local y = -36 - ((i - 1) % KB.PER_PAGE) * 22
		local label = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		label:SetPoint("TOPLEFT", 24, y - 4)
		label:SetText(a.label)
		local row = { slots = {}, label = label, text = a.label, page = math.floor((i - 1) / KB.PER_PAGE) + 1 }
		for slot = 1, 2 do
			local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
			b:SetSize(130, 20)
			b:SetPoint("TOPLEFT", 200 + (slot - 1) * 140, y)
			b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			b:SetScript("OnClick", function(_, button)
				if button == "RightButton" then
					KB.Keys(a.id)[slot] = nil
					ns.db.manualKeys = ns.db.manualKeys or {}
					ns.db.manualKeys[a.id] = true -- you chose this: finding keys won't touch it
					KB.capturing = nil
					ns.UI:BuildKeymap()
				else
					KB.capturing = { action = a.id, slot = slot }
				end
				KB.Refresh()
			end)
			row.slots[slot] = b
		end
		KB.rows[a.id] = row
	end

	local y = -36 - KB.PER_PAGE * 22 - 4
	KB.pages = math.ceil(#ns.ACTIONS / KB.PER_PAGE)
	local prev = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	prev:SetSize(26, 20)
	prev:SetPoint("TOPLEFT", 480, -36)
	prev:SetText("<")
	prev:SetScript("OnClick", function() KB.page = math.max(1, KB.page - 1); KB.Refresh() end)
	KB.pageText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	KB.pageText:SetPoint("TOP", prev, "BOTTOM", 16, -4)
	local nxt = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	nxt:SetSize(26, 20)
	nxt:SetPoint("LEFT", prev, "RIGHT", 6, 0)
	nxt:SetText(">")
	nxt:SetScript("OnClick", function() KB.page = math.min(KB.pages, KB.page + 1); KB.Refresh() end)
	local import = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	import:SetSize(150, 22)
	import:SetPoint("TOPLEFT", 24, y)
	import:SetText("Find my keybinds")
	import:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Find my keybinds")
		GameTooltip:AddLine("Looks up the key for every ability in your WoW keybinds and action bars. Keys you set here yourself are kept; Shift-click replaces those too.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	import:SetScript("OnLeave", function() GameTooltip:Hide() end)
	import:SetScript("OnClick", function() KB.FindGameKeys(IsShiftKeyDown() and true or false); KB.Refresh() end)
	local reset = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	reset:SetSize(110, 22)
	reset:SetPoint("LEFT", import, "RIGHT", 8, 0)
	reset:SetText("Defaults")
	reset:SetScript("OnClick", function()
		ns.db.keys = {}
		KB.FillDefaults(ns.db.keys)
		ns.Macros.BindDefaults()
		ns.UI:BuildKeymap()
		KB.Refresh()
	end)
	local done = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	done:SetSize(90, 22)
	done:SetPoint("LEFT", reset, "RIGHT", 8, 0)
	done:SetText("Done")
	done:SetScript("OnClick", KB.Close)

	KB.status = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	KB.status:SetPoint("LEFT", done, "RIGHT", 12, 0)

	-- What finding your keybinds found, and what's left to set by hand.
	KB.reportText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	KB.reportText:SetPoint("TOPLEFT", import, "BOTTOMLEFT", 0, -8)
	KB.reportText:SetWidth(540)
	KB.reportText:SetJustifyH("LEFT")
	KB.reportText:SetJustifyV("TOP")
	KB.reportText:SetMaxLines(5)

	p:SetScript("OnMouseWheel", function(_, delta)
		if KB.capturing then KB.Capture(delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN") end
	end)
	p:Hide()
end

function KB.Refresh()
	ns.Macros.Refresh()
	if not KB.panel then return end
	if KB.pageText then KB.pageText:SetText(("page %d/%d"):format(KB.page, KB.pages)) end
	local missing, found = {}, {}
	if KB.report then
		for _, m in ipairs(KB.report.missing) do missing[m.action] = true end
		for _, f in ipairs(KB.report.found) do found[f.action] = true end
	end
	local manual = ns.db.manualKeys or {}
	for id, row in pairs(KB.rows) do
		local shown = row.page == KB.page
		if shown then row.label:Show() else row.label:Hide() end
		local label = row.text
		if missing[id] then label = "|cffff8040" .. label .. "  (not found)|r"
		elseif manual[id] then label = label .. "  |cff999999(yours)|r"
		elseif found[id] then label = label .. "  |cff40ff40(from WoW)|r" end
		row.label:SetText(label)
		for slot = 1, 2 do
			if shown then row.slots[slot]:Show() else row.slots[slot]:Hide() end
			local c = KB.capturing
			if c and c.action == id and c.slot == slot then
				row.slots[slot]:SetText("|cffffd100press a key...|r")
			else
				row.slots[slot]:SetText(slotText(id, slot))
			end
		end
	end
	if not KB.capturing then KB.status:SetText("") end
	KB.reportText:SetText(KB.report and KB.ReportText(KB.report)
		or "|cff999999Find my keybinds looks up your WoW keys for every ability (Settings > Addon can do it each time the window opens).|r")
end

-- Called by the UI's key handler while a slot is waiting for a key.
function KB.Capture(key)
	local c = KB.capturing
	if not c or KB.IsModifier(key) then return end
	if key == "ESCAPE" then
		KB.capturing = nil
		KB.Refresh()
		return
	end
	local full = KB.KeyString(key)
	-- Take the key away from whatever had it.
	local stolen
	for _, a in ipairs(KB.AllActions()) do
		local keys = KB.Keys(a.id)
		for slot = 1, 2 do
			if keys[slot] == full and not (a.id == c.action and slot == c.slot) then
				keys[slot] = nil
				stolen = a.label
			end
		end
	end
	KB.Keys(c.action)[c.slot] = full
	if not c.action:match("^m%d+$") then
		ns.db.manualKeys = ns.db.manualKeys or {}
		ns.db.manualKeys[c.action] = true
	end
	KB.capturing = nil
	ns.UI:BuildKeymap()
	KB.Refresh()
	local note = stolen and ("|cffff8040%s was unbound from %s|r"):format(KB.Pretty(full), stolen) or ""
	if KB.status then KB.status:SetText(note) end
	ns.Macros.Refresh(note)
end

-- Find keys again when your bindings or bars change (window open, option on).
local ev = CreateFrame("Frame")
for _, e in ipairs({ "UPDATE_BINDINGS", "ACTIONBAR_SLOT_CHANGED", "UPDATE_MACROS" }) do pcall(ev.RegisterEvent, ev, e) end
local pending = false
ev:SetScript("OnEvent", function()
	if not ns.db or ns.db.autoKeys == false or pending then return end
	local UI = ns.UI
	if not (UI and UI.frame and UI.frame:IsShown()) or (UI.eng and UI.eng.running) then return end
	if InCombatLockdown and InCombatLockdown() then return end
	pending = true
	local function run() pending = false; KB.FindGameKeys(false) end
	if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end)
