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
	{ id = "start",      label = "Start / pause drill", default = { "SPACE" } },
	{ id = "enddrill",   label = "End drill (report now)", default = {} },
	{ id = "restart",    label = "Restart drill",       default = { "BACKSPACE" } },
	{ id = "raptor",     label = "Raptor Strike",       default = {} }, -- the default macros use 1 / 2
	{ id = "autoshot",   label = "Auto Shot",           default = {} },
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
KB.HELD = { fwd = true, back = true }

-- English names used if the spell can't be looked up by id.
local SPELLS = {
	raptor = { ids = { 2973, 14260, 14261, 14262, 14263, 14264, 14265, 14266 }, names = { "Raptor Strike" } },
	kick   = { ids = { 1317257 }, names = { "Strider Kick" } },
	autoshot = { ids = { 75 }, names = { "Auto Shot" } },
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

local function findSpellKeys(spec)
	local wanted = {}
	for _, n in ipairs(spec.names) do wanted[n] = true end
	for _, id in ipairs(spec.ids) do
		local n = spellName(id)
		if n then wanted[n] = true end
	end
	if not GetActionInfo then return end
	for slot = 1, 72 do
		local kind, id = GetActionInfo(slot)
		if (kind == "spell" or kind == "macro") and id then
			local macroIndex
			if kind == "macro" then
				macroIndex = id
				id = GetMacroSpell and GetMacroSpell(id)
			end
			local n = id and spellName(id)
			local cmd = n and wanted[n] and actionSlotBinding(slot)
			if cmd then
				local k1, k2 = GetBindingKey(cmd)
				if k1 then return k1, k2, macroIndex end
			end
		end
	end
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

local function findItemKeys()
	local found = {}
	if not GetActionInfo then return found end
	for slot = 1, 72 do
		local kind, id = GetActionInfo(slot)
		local action = kind == "item" and ITEMS[id]
		local cmd = action and not found[action] and actionSlotBinding(slot)
		if cmd then
			local k1, k2 = GetBindingKey(cmd)
			if k1 then found[action] = { k1, k2 } end
		end
	end
	return found
end

function KB.ImportGame()
	local keys, found = ns.db.keys, {}
	local f1, f2 = GetBindingKey("MOVEFORWARD")
	if f1 then keys.fwd = { f1, f2 }; found[#found + 1] = "move forward" end
	local b1, b2 = GetBindingKey("MOVEBACKWARD")
	if b1 then keys.back = { b1, b2 }; found[#found + 1] = "move backward" end
	for action, spec in pairs(SPELLS) do
		local k1, k2, macroIndex = findSpellKeys(spec)
		local name, body
		if macroIndex and GetMacroInfo then
			name, _, body = GetMacroInfo(macroIndex)
		end
		if k1 and body then
			-- It's one of your macros: copy the macro itself into the trainer.
			ns.Macros.Import(name or spec.names[1], body, { k1, k2 })
			found[#found + 1] = ("macro '%s'"):format(name or "?")
		elseif k1 then
			-- Don't leave a default macro on the same key as the imported spell.
			for _, m in ipairs(ns.db.macros or {}) do
				for slot = 1, 2 do
					if m.keys and (m.keys[slot] == k1 or m.keys[slot] == k2) then m.keys[slot] = nil end
				end
			end
			keys[action] = { k1, k2 }
			found[#found + 1] = spec.names[1]
		end
	end
	for action, k in pairs(findItemKeys()) do
		keys[action] = k
		found[#found + 1] = action
	end
	KB.RemoveDuplicates()
	ns.UI:BuildKeymap()
	if #found > 0 then
		ns.msg("imported keys for " .. table.concat(found, ", ") .. ".")
	else
		ns.msg("couldn't find any of your keybinds to import.")
	end
	ns.msg("Spells and macros are only found on the default action bars.")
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
		local row = { slots = {}, label = label, page = math.floor((i - 1) / KB.PER_PAGE) + 1 }
		for slot = 1, 2 do
			local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
			b:SetSize(130, 20)
			b:SetPoint("TOPLEFT", 200 + (slot - 1) * 140, y)
			b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			b:SetScript("OnClick", function(_, button)
				if button == "RightButton" then
					KB.Keys(a.id)[slot] = nil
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
	import:SetSize(190, 22)
	import:SetPoint("TOPLEFT", 24, y)
	import:SetText("Import my WoW keybinds")
	import:SetScript("OnClick", function() KB.ImportGame(); KB.Refresh() end)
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

	p:SetScript("OnMouseWheel", function(_, delta)
		if KB.capturing then KB.Capture(delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN") end
	end)
	p:Hide()
end

function KB.Refresh()
	ns.Macros.Refresh()
	if not KB.panel then return end
	if KB.pageText then KB.pageText:SetText(("page %d/%d"):format(KB.page, KB.pages)) end
	for id, row in pairs(KB.rows) do
		local shown = row.page == KB.page
		if shown then row.label:Show() else row.label:Hide() end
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
	KB.capturing = nil
	ns.UI:BuildKeymap()
	KB.Refresh()
	local note = stolen and ("|cffff8040%s was unbound from %s|r"):format(KB.Pretty(full), stolen) or ""
	if KB.status then KB.status:SetText(note) end
	ns.Macros.Refresh(note)
end
